--!strict
-- Mar de nubes de ESTE jugador (solo visual, se crea en el cliente).
--
-- * Queda siempre CloudDepth studs debajo de la torre actual del jugador y lo sigue suave al subir.
-- * Los cúmulos están fijos en el mundo (para que haya paralaje al saltar) y se "teletransportan" al
--   otro lado del campo cuando quedan lejos, así el mar de nubes nunca se termina.
-- * Color y visibilidad los fija EnvironmentController según la zona (en el espacio desaparecen).
-- * Si hay modelos en ReplicatedStorage.CloudAssets (archivos .rbxm en assets/models/clouds), se usan
--   esos; si no, se arman cúmulos con esferas.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

type Cell = {
	model: Model,
	offset: Vector3, -- posición horizontal del centro de la celda (el Y lo pone el controlador)
	rotation: CFrame,
	parts: { BasePart },
	baseTransparency: { number },
	emitter: ParticleEmitter?,
	fixed: boolean?, -- nubes pegadas a una torre: no dan la vuelta con el campo
}

local CloudController = {}

local FIELD_HALF = 450 -- las celdas se reparten en un cuadrado de 900x900 alrededor del jugador
local CLUSTER_COUNT = 70
local FOG_COUNT = 16
local COLLAR_COUNT = 3 -- nubes alrededor de cada torre, para tapar el pilar a la altura del mar de nubes
local COLLAR_WIDTH_MIN = 22
local COLLAR_WIDTH_MAX = 38
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

local localPlayer = Players.LocalPlayer
local folder: Model
local glow: Highlight
local glowAmount = 0
local baseLayer: BasePart
local cells: { Cell } = {}
local targetY = Config.TowerTopY - Config.CloudDepth
local currentY = targetY
local currentTower = 0
local cloudColor = Color3.new(1, 1, 1)
local visibility = 1
local lookDirty = true
local lastLookUpdate = 0
local lastWrap = 0
local overrideY: number? = nil -- durante la caída larga, FallController mueve las nubes

local function cloudPart(shape: Enum.PartType, size: Vector3): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.Size = size
	return part
end

-- Un cúmulo: esferas superpuestas, más anchas abajo y más chicas arriba (forma de "coliflor")
local function makeCluster(rng: Random): Cell
	local model = Instance.new("Model")
	model.Name = "Cumulus"
	local parts = {}
	local transparencies = {}
	local radius = rng:NextNumber(10, 24)
	for _ = 1, rng:NextInteger(5, 9) do
		local height = rng:NextNumber(-0.2, 0.6) -- 0 = base, 0.6 = copete
		local size = radius * rng:NextNumber(0.9, 1.6) * (1 - 0.45 * math.max(height, 0) / 0.6)
		local spread = radius * 1.3 * (1 - 0.5 * math.max(height, 0) / 0.6)
		local ball = cloudPart(Enum.PartType.Ball, Vector3.one * size)
		ball.Position = Vector3.new(rng:NextNumber(-spread, spread), height * radius, rng:NextNumber(-spread, spread))
		local transparency = rng:NextNumber(0, 0.25)
		ball.Transparency = transparency
		ball.Parent = model
		table.insert(parts, ball)
		table.insert(transparencies, transparency)
	end
	model.WorldPivot = CFrame.new()
	return {
		model = model,
		offset = Vector3.zero,
		rotation = CFrame.new(),
		parts = parts,
		baseTransparency = transparencies,
		emitter = nil,
	}
end

-- Una nube a partir de un modelo del Creator Store: se clona, se le sacan los scripts y se varía
local function makeAssetCluster(rng: Random, template: Instance, minWidth: number, maxWidth: number): Cell
	local clone = template:Clone()
	local model: Model
	if clone:IsA("Model") then
		model = clone
	else
		model = Instance.new("Model")
		clone.Parent = model
	end
	model.Name = "Cloud"

	local parts = {}
	local transparencies = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") or descendant:IsA("ModuleScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.CastShadow = false
			table.insert(parts, descendant)
			table.insert(transparencies, descendant.Transparency)
		end
	end

	-- Centrar el pivote y llevar el ancho a un tamaño al azar
	local boxCFrame, boxSize = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(boxCFrame.Position)
	local width = math.max(boxSize.X, boxSize.Z, 0.1)
	model:ScaleTo(model:GetScale() * rng:NextNumber(minWidth, maxWidth) / width)

	return {
		model = model,
		offset = Vector3.zero,
		rotation = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
		parts = parts,
		baseTransparency = transparencies,
		emitter = nil,
	}
end

-- Niebla: partículas enormes y lentas que rellenan los huecos entre cúmulos
local function makeFog(): Cell
	local model = Instance.new("Model")
	model.Name = "Fog"
	local volume = cloudPart(Enum.PartType.Block, Vector3.new(180, 6, 180))
	volume.Transparency = 1
	volume.Position = Vector3.zero
	volume.Parent = model

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SMOKE_TEXTURE
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.Rate = Config.CloudParticleRate
	emitter.Lifetime = NumberRange.new(14, 20)
	emitter.Speed = NumberRange.new(0.3, 1)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 40),
		NumberSequenceKeypoint.new(1, 80),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, 0.55),
		NumberSequenceKeypoint.new(0.8, 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-4, 4)
	emitter.LightInfluence = 1
	emitter.LightEmission = 0.05
	emitter.Parent = volume

	model.WorldPivot = CFrame.new()
	return {
		model = model,
		offset = Vector3.zero,
		rotation = CFrame.new(),
		parts = {},
		baseTransparency = {},
		emitter = emitter,
	}
end

local function placeCell(cell: Cell)
	cell.model:PivotTo(CFrame.new(cell.offset.X, currentY, cell.offset.Z) * cell.rotation)
end

-- Mueve al otro lado del campo las celdas que quedaron lejos del jugador (el campo "da la vuelta")
local function wrapCells(center: Vector3)
	for _, cell in cells do
		if cell.fixed then
			continue
		end
		local dx = cell.offset.X - center.X
		local dz = cell.offset.Z - center.Z
		local moved = false
		if dx > FIELD_HALF then
			cell.offset -= Vector3.new(FIELD_HALF * 2, 0, 0)
			moved = true
		elseif dx < -FIELD_HALF then
			cell.offset += Vector3.new(FIELD_HALF * 2, 0, 0)
			moved = true
		end
		if dz > FIELD_HALF then
			cell.offset -= Vector3.new(0, 0, FIELD_HALF * 2)
			moved = true
		elseif dz < -FIELD_HALF then
			cell.offset += Vector3.new(0, 0, FIELD_HALF * 2)
			moved = true
		end
		if moved then
			placeCell(cell)
		end
	end
end

local function applyLook()
	local hidden = visibility < 0.02
	for _, cell in cells do
		for i, part in cell.parts do
			part.Color = cloudColor
			local base = cell.baseTransparency[i]
			part.Transparency = if hidden then 1 else base + (1 - visibility) * (1 - base)
		end
		local emitter = cell.emitter
		if emitter then
			emitter.Color = ColorSequence.new(cloudColor)
			emitter.Enabled = not hidden
		end
	end
	baseLayer.Color = cloudColor
	baseLayer.Transparency = if hidden then 1 else 0.6 + (1 - visibility) * 0.4
	-- Brillo propio (sobre todo de noche), para que no se vean como manchas oscuras
	glow.FillColor = cloudColor
	glow.FillTransparency = 1 - glowAmount * visibility
	glow.Enabled = not hidden and glowAmount > 0.01
end

local function towerTopY(index: number): number?
	local course = workspace:FindFirstChild("Course")
	local cap = course and course:FindFirstChild(`Tower{index}`)
	local topY = cap and cap:GetAttribute("TopY")
	return if typeof(topY) == "number" then topY else nil
end

local function setTower(index: number)
	currentTower = index
	local topY = towerTopY(index)
	if topY then
		targetY = topY - Config.CloudDepth
	end
end

local templates: { Instance } = {}
local collars: { [Instance]: { Cell } } = {}
local collarRng = Random.new()

-- Un cúmulo chico (de modelo si hay, o de esferas)
local function makeSmallCloud(): Cell
	if #templates > 0 then
		local template = templates[collarRng:NextInteger(1, #templates)]
		local ok, result = pcall(makeAssetCluster, collarRng, template, COLLAR_WIDTH_MIN, COLLAR_WIDTH_MAX)
		if ok then
			return result
		end
	end
	local cell = makeCluster(collarRng)
	cell.model:ScaleTo(0.6)
	return cell
end

-- Rodea el pilar de una torre con nubes a la altura del mar de nubes
local function addCollar(cap: BasePart)
	if collars[cap] then
		return
	end
	local list = {}
	local radius = cap.Size.X / 2 + 4
	local angle0 = collarRng:NextNumber(0, math.pi * 2)
	for i = 1, COLLAR_COUNT do
		local angle = angle0 + (i - 1) * (math.pi * 2 / COLLAR_COUNT)
		local cell = makeSmallCloud()
		cell.fixed = true
		cell.offset =
			Vector3.new(cap.Position.X + math.cos(angle) * radius, 0, cap.Position.Z + math.sin(angle) * radius)
		cell.model.Parent = folder
		placeCell(cell)
		table.insert(cells, cell)
		table.insert(list, cell)
	end
	collars[cap] = list
	lookDirty = true
end

local function removeCollar(cap: Instance)
	local list = collars[cap]
	if not list then
		return
	end
	collars[cap] = nil
	for _, cell in list do
		local i = table.find(cells, cell)
		if i then
			table.remove(cells, i)
		end
		cell.model:Destroy()
	end
end

local function isCap(instance: Instance): boolean
	-- Las torres flotantes (en el espacio) no llevan nubes alrededor
	return instance:IsA("BasePart")
		and instance.Name:match("^Tower%d+$") ~= nil
		and instance:GetAttribute("Floating") ~= true
end

local function watchCourse()
	local course = workspace:WaitForChild("Course", 30)
	if not course then
		return
	end
	for _, child in course:GetChildren() do
		if isCap(child) then
			addCollar(child :: BasePart)
		end
	end
	course.ChildAdded:Connect(function(child)
		if isCap(child) then
			addCollar(child :: BasePart)
		end
	end)
	course.ChildRemoved:Connect(removeCollar)
end

-- Altura actual del mar de nubes
function CloudController.getY(): number
	return currentY
end

-- La usa FallController durante la caída: fija la altura de las nubes (nil = volver a seguir la torre)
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
	folder = Instance.new("Model")
	folder.Name = "LocalClouds"

	glow = Instance.new("Highlight")
	glow.Adornee = folder
	glow.OutlineTransparency = 1
	glow.FillTransparency = 1
	glow.DepthMode = Enum.HighlightDepthMode.Occluded
	glow.Enabled = false
	glow.Parent = folder

	-- Modelos de nube propios, si los hay
	local assets = ReplicatedStorage:WaitForChild("CloudAssets", 3)
	if assets then
		for _, child in assets:GetChildren() do
			if child:IsA("Model") or child:IsA("BasePart") then
				table.insert(templates, child)
			end
		end
	end
	print(
		if #templates > 0
			then `[Clouds] usando {#templates} modelos de CloudAssets`
			else "[Clouds] sin modelos en CloudAssets: uso cúmulos de esferas"
	)

	local rng = Random.new(7)
	for _ = 1, CLUSTER_COUNT do
		local cell: Cell? = nil
		if #templates > 0 then
			local template = templates[rng:NextInteger(1, #templates)]
			local ok, result = pcall(makeAssetCluster, rng, template, 40, 90)
			if ok then
				cell = result
			else
				warn(`[Clouds] no se pudo usar el modelo {template.Name}: {result}`)
			end
		end
		local finalCell: Cell = cell or makeCluster(rng)
		finalCell.offset =
			Vector3.new(rng:NextNumber(-FIELD_HALF, FIELD_HALF), 0, rng:NextNumber(-FIELD_HALF, FIELD_HALF))
		finalCell.model.Parent = folder
		table.insert(cells, finalCell)
	end
	for _ = 1, FOG_COUNT do
		local cell = makeFog()
		cell.offset = Vector3.new(rng:NextNumber(-FIELD_HALF, FIELD_HALF), 0, rng:NextNumber(-FIELD_HALF, FIELD_HALF))
		cell.model.Parent = folder
		table.insert(cells, cell)
	end

	-- Una sola capa base, muy transparente y bien abajo, para que no se vea el vacío entre cúmulos
	baseLayer = cloudPart(Enum.PartType.Block, Vector3.new(2048, 1, 2048))
	baseLayer.Name = "Base"
	baseLayer.Transparency = 0.6
	baseLayer.Parent = folder

	for _, cell in cells do
		placeCell(cell)
	end
	folder.Parent = workspace
	task.spawn(watchCourse)

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" and typeof(data.tower) == "number" then
			setTower(data.tower)
		end
	end)
	Remotes.get("RunEnded").OnClientEvent:Connect(function()
		setTower(0)
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local center = if root and root:IsA("BasePart") then root.Position else Vector3.zero

		local now = os.clock()
		local wantedY = overrideY
		if wantedY then
			-- Caída: la altura la manda FallController, sin suavizado
			if math.abs(currentY - wantedY) > 0.05 then
				currentY = wantedY
				for _, cell in cells do
					placeCell(cell)
				end
			end
		elseif math.abs(currentY - targetY) > 0.05 then
			currentY += (targetY - currentY) * math.min(1, dt * 1.5)
			for _, cell in cells do
				placeCell(cell)
			end
		end
		baseLayer.Position = Vector3.new(center.X, currentY - 10, center.Z)

		if now - lastWrap > 0.5 then
			lastWrap = now
			wrapCells(center)
			-- Por si la torre todavía no había llegado al cliente cuando cambió
			setTower(currentTower)
		end
		if lookDirty and now - lastLookUpdate > 0.2 then
			lastLookUpdate = now
			lookDirty = false
			applyLook()
		end
	end)
end

return CloudController
