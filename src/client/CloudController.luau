--!strict
-- Mar de nubes de ESTE jugador (solo visual, se crea en el cliente).
--
-- * Queda siempre CloudDepth studs debajo de la torre actual del jugador y lo sigue suave al subir.
-- * Los cúmulos están fijos en el mundo (para que haya paralaje al saltar) y se "teletransportan" al
--   otro lado del campo cuando quedan lejos, así el mar de nubes nunca se termina.
-- * Color y visibilidad los fija EnvironmentController según la zona (en el espacio desaparecen).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

type Cell = {
	model: Model,
	offset: Vector3, -- posición horizontal del centro de la celda (el Y lo pone el controlador)
	parts: { BasePart },
	baseTransparency: { number },
	emitter: ParticleEmitter?,
}

local CloudController = {}

local FIELD_HALF = 450 -- las celdas se reparten en un cuadrado de 900x900 alrededor del jugador
local CLUSTER_COUNT = 70
local FOG_COUNT = 16
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

local localPlayer = Players.LocalPlayer
local folder: Folder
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
	return { model = model, offset = Vector3.zero, parts = parts, baseTransparency = transparencies, emitter = nil }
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
	return { model = model, offset = Vector3.zero, parts = {}, baseTransparency = {}, emitter = emitter }
end

local function placeCell(cell: Cell)
	cell.model:PivotTo(CFrame.new(cell.offset.X, currentY, cell.offset.Z))
end

-- Mueve al otro lado del campo las celdas que quedaron lejos del jugador (el campo "da la vuelta")
local function wrapCells(center: Vector3)
	for _, cell in cells do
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

-- La llama EnvironmentController con el color y la visibilidad (0 a 1) de la zona actual
function CloudController.setLook(color: Color3, newVisibility: number)
	if color ~= cloudColor or math.abs(newVisibility - visibility) > 0.001 then
		cloudColor = color
		visibility = newVisibility
		lookDirty = true
	end
end

function CloudController.start()
	folder = Instance.new("Folder")
	folder.Name = "LocalClouds"

	local rng = Random.new(7)
	for _ = 1, CLUSTER_COUNT do
		local cell = makeCluster(rng)
		cell.offset = Vector3.new(rng:NextNumber(-FIELD_HALF, FIELD_HALF), 0, rng:NextNumber(-FIELD_HALF, FIELD_HALF))
		cell.model.Parent = folder
		table.insert(cells, cell)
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
		if math.abs(currentY - targetY) > 0.05 then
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
