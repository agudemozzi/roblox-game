--!strict
-- Mar de niebla de ESTE jugador (solo visual, se crea en el cliente).
--
-- * Queda CloudDepth studs debajo de la torre actual del jugador y lo sigue suave al subir.
-- * NUNCA tapa las próximas torres: nada de la niebla sube más de CloudTop studs por encima de su
--   altura, y esa altura baja si hace falta para quedar CloudClearance studs por debajo de las
--   próximas CloudLookAhead tapas (ver seaLevel).
-- * Son un fondo y dos capas translúcidas con una textura de niebla, bocanadas sueltas de partículas que
--   dan volumen, y más bocanadas alrededor de cada pilar para que se pierda de a poco. Bordes suaves.
-- * Color y visibilidad los fija EnvironmentController según la zona (en el espacio casi desaparecen).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ActiveCourse = require(script.Parent.ActiveCourse)

type Layer = {
	part: BasePart,
	texture: Texture,
	height: number, -- respecto del nivel de la niebla
	tile: number, -- studs que ocupa la textura antes de repetirse
	rotation: CFrame,
	drift: Vector3, -- studs/s, en el espacio de la capa
	transparency: number,
	shade: Color3, -- se multiplica por el color de la zona
	solid: boolean, -- el fondo: sin huecos
}

type Cell = {
	part: BasePart,
	emitter: ParticleEmitter,
	offset: Vector3, -- posición horizontal (el Y lo pone el controlador)
	height: number, -- respecto del nivel de la niebla
	transparency: number,
	fixed: boolean, -- pegada a una torre: no da la vuelta con el campo
}

local CloudController = {}

-- Texturas hechas en Blender (los PNG están en assets/textures/clouds). La de las capas está en
-- FogLayer.model.json, porque su máscara de brillo no se puede poner desde un script.
local PUFF_TEXTURE = "rbxassetid://86081412832130"

local LAYER_SIZE = 2048
-- Cuánto brillo propio da cada punto de cloudGlow: de noche, sin esto, la niebla queda negra
local LAYER_GLOW = 3.5
local PUFF_GLOW = 4
-- Tamaños y giros distintos para que no se note que la textura se repite.
-- El fondo es una parte opaca a propósito: si fuera translúcido, Roblox lo dibujaría encima de las
-- partículas (ordena las partes translúcidas por la distancia a su centro, que está bajo el jugador).
-- Los colores son más oscuros que blanco porque de día la luz los quema, y más azules hacia el fondo.
local LAYERS = {
	{
		height = 2,
		tile = 420,
		yaw = 20,
		drift = Vector3.new(2.2, 0, 0.8),
		transparency = 0.6,
		shade = Color3.new(0.79, 0.8, 0.82),
		solid = false,
	},
	{
		height = -11,
		tile = 560,
		yaw = 75,
		drift = Vector3.new(-1.2, 0, 1.4),
		transparency = 0.4,
		shade = Color3.new(0.72, 0.75, 0.79),
		solid = false,
	},
	{
		height = -32,
		tile = 700,
		yaw = 140,
		drift = Vector3.new(0.8, 0, -0.6),
		transparency = 0,
		shade = Color3.new(0.64, 0.69, 0.76),
		solid = true,
	},
}
local FIELD_HALF = 360 -- las bocanadas se reparten en un cuadrado alrededor del jugador
local CELLS_PER_SIDE = 4
local PUFF_SIZE_MIN = 26
local PUFF_SIZE_MAX = 42
local PUFF_VISIBLE_RADIUS = 0.42 -- lo dibujado llega hasta esta fracción del tamaño de la partícula
local PUFF_THICKNESS = 6 -- variación de altura entre bocanadas
local PUFF_LIFETIME = NumberRange.new(14, 20)
local PUFF_TRANSPARENCY = 0.4
local PUFF_SHADE = Color3.new(0.72, 0.73, 0.75)
-- Bocanadas alrededor de cada pilar, un poco por encima del fondo
local COLLAR_HEIGHT = -19
local COLLAR_MARGIN = 5 -- studs que sobresalen del pilar
local COLLAR_SIZE = 26
local COLLAR_RATE = 0.45
local COLLAR_TRANSPARENCY = 0.25

local localPlayer = Players.LocalPlayer
local folder: Folder
local layers: { Layer } = {}
local cells: { Cell } = {}
local collars: { [Instance]: Cell } = {}
local targetY = Config.TowerTopY - Config.CloudDepth
local currentY = targetY
local currentTower = 0
local cloudColor = Color3.new(1, 1, 1)
local visibility = 1
local glowAmount = 0
local lookDirty = true
local lastLookUpdate = 0
local lastTargetUpdate = 0
local overrideY: number? = nil -- durante la caída larga, FallController mueve la niebla

local function fogPart(name: string, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Fabric -- mate: un material liso refleja la luna y parece agua
	part.Transparency = 1
	part.Size = size
	return part
end

local function makeLayer(index: number): Layer
	local settings = LAYERS[index]
	local part = fogPart(`Layer{index}`, Vector3.new(LAYER_SIZE, 1, LAYER_SIZE))
	local texture = script.Parent.FogLayer:Clone() :: Texture
	texture.StudsPerTileU = settings.tile
	texture.StudsPerTileV = settings.tile
	texture.Parent = part
	part.Parent = folder
	return {
		part = part,
		texture = texture,
		height = settings.height,
		tile = settings.tile,
		rotation = CFrame.Angles(0, math.rad(settings.yaw), 0),
		drift = settings.drift,
		transparency = settings.transparency,
		shade = settings.shade,
		solid = settings.solid,
	}
end

local function multiply(a: Color3, b: Color3): Color3
	return Color3.new(a.R * b.R, a.G * b.G, a.B * b.B)
end

local function makeCell(offset: Vector3, width: number, rate: number, sizeMin: number, sizeMax: number): Cell
	local part = fogPart("Puffs", Vector3.new(width, PUFF_THICKNESS, width))
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = PUFF_TEXTURE
	emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2
	emitter.FlipbookFramerate = NumberRange.new(0)
	emitter.FlipbookStartRandom = true -- cada bocanada es uno de los 4 dibujos, fijo
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.Rate = rate
	emitter.Lifetime = PUFF_LIFETIME
	emitter.Speed = NumberRange.new(0) -- quietas: si subieran, podrían tapar una torre
	emitter.LockedToPart = true -- acompañan a la niebla cuando sube o baja
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, sizeMin),
		NumberSequenceKeypoint.new(1, sizeMax),
	})
	emitter.Rotation = NumberRange.new(-12, 12)
	emitter.RotSpeed = NumberRange.new(-0.8, 0.8)
	emitter.LightEmission = 0
	emitter.Parent = part
	part.Parent = folder
	return {
		part = part,
		emitter = emitter,
		offset = offset,
		-- Lo más alto posible sin que ninguna bocanada pase de CloudTop
		height = Config.CloudTop - sizeMax * PUFF_VISIBLE_RADIUS - PUFF_THICKNESS / 2,
		transparency = PUFF_TRANSPARENCY,
		fixed = false,
	}
end

-- Las capas siguen al jugador de a saltos de una repetición exacta: la textura queda fija en el mundo
local function placeLayers(center: Vector3, now: number)
	for _, layer in layers do
		local wind = layer.drift * now
		local localCenter = layer.rotation:PointToObjectSpace(center)
		local x = math.round((localCenter.X - wind.X) / layer.tile) * layer.tile + wind.X
		local z = math.round((localCenter.Z - wind.Z) / layer.tile) * layer.tile + wind.Z
		local position = layer.rotation:PointToWorldSpace(Vector3.new(x, 0, z))
		layer.part.CFrame = CFrame.new(position.X, currentY + layer.height, position.Z) * layer.rotation
	end
end

-- Ubica las bocanadas; las que quedaron lejos pasan al otro lado del campo
local function placeCells(center: Vector3)
	local span = FIELD_HALF * 2
	for _, cell in cells do
		local offset = cell.offset
		if not cell.fixed then
			local x = offset.X - math.round((offset.X - center.X) / span) * span
			local z = offset.Z - math.round((offset.Z - center.Z) / span) * span
			offset = Vector3.new(x, 0, z)
			cell.offset = offset
		end
		cell.part.Position = Vector3.new(offset.X, currentY + cell.height, offset.Z)
	end
end

local function applyLook()
	local hidden = visibility < 0.02
	local function fade(transparency: number): number
		return if hidden then 1 else 1 - (1 - transparency) * visibility
	end
	-- El fondo sigue opaco hasta la estratósfera (ver LAYERS) y recién ahí se desvanece
	local floor = 1 - math.clamp(visibility * 2, 0, 1)
	if hidden then
		floor = 1
	end
	for _, layer in layers do
		local color = multiply(cloudColor, layer.shade)
		layer.texture.Color3 = color
		layer.texture.Transparency = if layer.solid then floor else fade(layer.transparency)
		layer.texture.EmissiveTint = color
		layer.texture.EmissiveStrength = glowAmount * LAYER_GLOW
		if layer.solid then
			layer.part.Color = color
			layer.part.Transparency = floor
		end
	end
	local puffColor = ColorSequence.new(multiply(cloudColor, PUFF_SHADE))
	for _, cell in cells do
		local puff = fade(cell.transparency)
		cell.emitter.Color = puffColor
		cell.emitter.LightInfluence = 1 - math.min(glowAmount * PUFF_GLOW, 0.7)
		cell.emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, puff),
			NumberSequenceKeypoint.new(0.75, puff),
			NumberSequenceKeypoint.new(1, 1),
		})
		cell.emitter.Enabled = not hidden
	end
end

-- Altura de la niebla para una torre: CloudDepth por debajo de ella, o más si alguna de las próximas
-- es tan baja que la niebla podría taparla
local function seaLevel(index: number): number?
	local topY = ActiveCourse.towerTopY(index)
	if not topY then
		return nil
	end
	local level = topY - Config.CloudDepth
	for ahead = 1, Config.CloudLookAhead do
		local nextTopY = ActiveCourse.towerTopY(index + ahead)
		if nextTopY then
			level = math.min(level, nextTopY - Config.CloudClearance - Config.CloudTop)
		end
	end
	return level
end

local function setTower(index: number)
	currentTower = index
	targetY = seaLevel(index) or targetY
end

-- Las torres flotantes (en el espacio) no tienen pilar que esconder
local function isCap(instance: Instance): boolean
	return instance:IsA("BasePart")
		and instance.Name:match("^Tower%d+$") ~= nil
		and instance:GetAttribute("Floating") ~= true
end

local function addCollar(instance: Instance)
	if collars[instance] or not isCap(instance) then
		return
	end
	local cap = instance :: BasePart
	local width = cap.Size.X + COLLAR_MARGIN * 2
	local cell = makeCell(cap.Position, width, COLLAR_RATE, COLLAR_SIZE, COLLAR_SIZE)
	cell.fixed = true
	cell.height = math.min(cell.height, COLLAR_HEIGHT)
	cell.transparency = COLLAR_TRANSPARENCY
	collars[instance] = cell
	table.insert(cells, cell)
	lookDirty = true
end

local function removeCollar(instance: Instance)
	local cell = collars[instance]
	if not cell then
		return
	end
	collars[instance] = nil
	local index = table.find(cells, cell)
	if index then
		table.remove(cells, index)
	end
	cell.part:Destroy()
end

-- Solo llevan niebla al pie las torres del recorrido en el que está el jugador
local function watchCourse(name: string)
	local course = workspace:WaitForChild(name, 30)
	if not course then
		return
	end
	local function sync()
		local active = ActiveCourse.get() == course
		for _, child in course:GetChildren() do
			if active then
				addCollar(child)
			else
				removeCollar(child)
			end
		end
	end
	course.ChildAdded:Connect(function(child: Instance)
		if ActiveCourse.get() == course then
			addCollar(child)
		end
	end)
	course.ChildRemoved:Connect(removeCollar)
	localPlayer:GetAttributeChangedSignal("Mode"):Connect(sync)
	sync()
end

-- Altura actual del mar de niebla
function CloudController.getY(): number
	return currentY
end

-- La usa FallController durante la caída: fija la altura de la niebla (nil = volver a seguir la torre)
function CloudController.setOverrideY(y: number?)
	overrideY = y
end

-- La llama EnvironmentController con el color, la visibilidad (0 a 1) y el brillo propio (0 a 1)
function CloudController.setLook(color: Color3, newVisibility: number, newGlow: number)
	if
		color ~= cloudColor
		or math.abs(newVisibility - visibility) > 0.001
		or math.abs(newGlow - glowAmount) > 0.001
	then
		cloudColor = color
		visibility = newVisibility
		glowAmount = newGlow
		lookDirty = true
	end
end

function CloudController.start()
	folder = Instance.new("Folder")
	folder.Name = "LocalClouds"

	for index in LAYERS do
		table.insert(layers, makeLayer(index))
	end

	local width = FIELD_HALF * 2 / CELLS_PER_SIDE
	for i = 0, CELLS_PER_SIDE - 1 do
		for j = 0, CELLS_PER_SIDE - 1 do
			local offset = Vector3.new((i + 0.5) * width - FIELD_HALF, 0, (j + 0.5) * width - FIELD_HALF)
			table.insert(cells, makeCell(offset, width, Config.CloudParticleRate, PUFF_SIZE_MIN, PUFF_SIZE_MAX))
		end
	end

	applyLook()
	placeLayers(Vector3.zero, 0)
	placeCells(Vector3.zero)
	folder.Parent = workspace
	task.spawn(watchCourse, "Course")
	task.spawn(watchCourse, "RaceCourse")

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" and typeof(data.tower) == "number" then
			setTower(data.tower)
		end
	end)
	Remotes.get("RunEnded").OnClientEvent:Connect(function()
		setTower(0)
	end)

	local startTime = os.clock()
	RunService.Heartbeat:Connect(function(dt: number)
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local center = if root and root:IsA("BasePart") then root.Position else Vector3.zero
		center = Vector3.new(center.X, 0, center.Z)

		local now = os.clock()
		if now - lastTargetUpdate > 0.5 then
			lastTargetUpdate = now
			-- Por si alguna torre todavía no había llegado al cliente
			setTower(currentTower)
		end
		-- En la caída la altura la manda FallController, sin suavizado
		currentY = overrideY or currentY + (targetY - currentY) * math.min(1, dt * 1.5)
		placeLayers(center, now - startTime)
		placeCells(center)

		if lookDirty and now - lastLookUpdate > 0.2 then
			lastLookUpdate = now
			lookDirty = false
			applyLook()
		end
	end)
end

return CloudController
