--!strict
-- Recorrido infinito. Los datos de las torres se generan en orden con una semilla (así es el
-- mismo para todos); las partes solo existen cerca de cada jugador, para no acumular objetos.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)

type TowerData = TowerGenerator.TowerData

local CourseService = {}

local CAP_HEIGHT = 0.5
local PILLAR_DEPTH_BELOW_CLOUDS = 40
local CLOUD_COLOR = Color3.fromRGB(245, 248, 255)

local function cloudPart(shape: Enum.PartType, size: Vector3, position: Vector3, transparency: number): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = CLOUD_COLOR
	part.Size = size
	part.Position = position
	part.Transparency = transparency
	return part
end

-- Mar de nubes: capas grandes semitransparentes y "bollos" de nube. Todo sin colisión.
local function buildClouds(parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "Clouds"

	local layers = {
		{ offset = 0, transparency = 0.45 },
		{ offset = -5, transparency = 0.3 },
		{ offset = -11, transparency = 0.05 },
	}
	for _, layer in layers do
		local part = cloudPart(
			Enum.PartType.Block,
			Vector3.new(2048, 1, 2048),
			Vector3.new(0, Config.CloudY + layer.offset, 0),
			layer.transparency
		)
		part.Name = "Layer"
		part.Parent = model
	end

	local puffRng = Random.new(7)
	for _ = 1, 60 do
		local angle = puffRng:NextNumber(0, math.pi * 2)
		local distance = puffRng:NextNumber(30, 700)
		local center = Vector3.new(
			math.cos(angle) * distance,
			Config.CloudY + puffRng:NextNumber(0, 4),
			math.sin(angle) * distance
		)
		for _ = 1, 3 do
			local size = puffRng:NextNumber(14, 34)
			local offset =
				Vector3.new(puffRng:NextNumber(-14, 14), puffRng:NextNumber(-2, 3), puffRng:NextNumber(-14, 14))
			local puff = cloudPart(Enum.PartType.Ball, Vector3.one * size, center + offset, 0.15)
			puff.Name = "Puff"
			puff.Parent = model
		end
	end

	model.WorldPivot = CFrame.new()
	model.Parent = parent
	return model
end

local rng = Random.new()
local towers: { [number]: TowerData } = {}
local highestGenerated = 0
local built: { [number]: { BasePart } } = {}
local course: Folder? = nil
local clouds: Model? = nil

local function ensureGenerated(upTo: number)
	while highestGenerated < upTo do
		local index = highestGenerated + 1
		towers[index] = TowerGenerator.nextTower(rng, index, towers[highestGenerated])
		highestGenerated = index
	end
end

local function makeTower(parent: Instance, data: TowerData): { BasePart }
	local topY = data.center.Y
	-- El pilar baja hasta perderse dentro de las nubes
	local bottomY = Config.CloudY - PILLAR_DEPTH_BELOW_CLOUDS
	local pillarHeight = topY - CAP_HEIGHT - bottomY

	local pillar = Instance.new("Part")
	pillar.Name = `Tower{data.index}_Pillar`
	pillar.Anchored = true
	pillar.Size = Vector3.new(data.side, pillarHeight, data.side)
	pillar.Position = Vector3.new(data.center.X, bottomY + pillarHeight / 2, data.center.Z)
	pillar.Material = Enum.Material.Slate
	pillar.Color = Color3.fromRGB(70, 70, 80)
	pillar.TopSurface = Enum.SurfaceType.Smooth
	pillar.Parent = parent

	-- La tapa es donde se aterriza. La torre 0 usa SpawnLocation para que ahí aparezcan los jugadores.
	local cap: BasePart
	if data.index == 0 then
		local spawn = Instance.new("SpawnLocation")
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.AllowTeamChangeOnTouch = false
		local decal = spawn:FindFirstChildOfClass("Decal")
		if decal then
			decal.Transparency = 1
		end
		cap = spawn
	else
		cap = Instance.new("Part")
	end
	cap.Name = `Tower{data.index}`
	cap.Anchored = true
	cap.Size = Vector3.new(data.side, CAP_HEIGHT, data.side)
	cap.Position = Vector3.new(data.center.X, topY - CAP_HEIGHT / 2, data.center.Z)
	cap.Material = Enum.Material.SmoothPlastic
	cap.Color = if data.index == 0 then Color3.fromRGB(80, 200, 120) else Color3.fromRGB(90, 160, 255)
	cap:SetAttribute("Index", data.index)
	cap:SetAttribute("TopY", topY)
	cap.Parent = parent

	return { pillar, cap }
end

function CourseService.build()
	-- Sacar lo que trae la plantilla de Studio (Baseplate y spawns propios)
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("SpawnLocation") then
			descendant:Destroy()
		end
	end

	local seed = Random.new():NextInteger(1, 2 ^ 30)
	rng = Random.new(seed)
	towers = { [0] = TowerGenerator.first() }
	highestGenerated = 0

	local folder = Instance.new("Folder")
	folder.Name = "Course"
	folder.Parent = workspace
	course = folder

	clouds = buildClouds(folder)

	CourseService.sync({})

	-- Autocomprobación en Studio: ninguna torre puede ser imposible
	if game:GetService("RunService"):IsStudio() then
		local ok, problem = TowerGenerator.verify(500, seed)
		if ok then
			print("[Course] 500 torres verificadas")
		else
			warn(`[Course] PROBLEMA en el generador: {problem}`)
		end
	end
	print(`[Course] listo (semilla {seed})`)
end

function CourseService.getTower(index: number): TowerData?
	return towers[index]
end

-- Deja creadas solo las torres cercanas a los índices dados (el avance de cada jugador).
function CourseService.sync(focusIndices: { number })
	local parent = course
	if not parent then
		return
	end

	local wanted: { [number]: boolean } = { [0] = true }
	local highestWanted = 0
	local leader = 0
	for _, focus in focusIndices do
		leader = math.max(leader, focus)
		for i = math.max(0, focus - Config.TowersBehind), focus + Config.TowersAhead do
			wanted[i] = true
			highestWanted = math.max(highestWanted, i)
		end
	end
	if #focusIndices == 0 then
		for i = 0, Config.TowersAhead do
			wanted[i] = true
		end
		highestWanted = Config.TowersAhead
	end
	ensureGenerated(highestWanted)

	for index, parts in built do
		if not wanted[index] then
			for _, part in parts do
				part:Destroy()
			end
			built[index] = nil
		end
	end
	for index in wanted do
		if not built[index] then
			built[index] = makeTower(parent, towers[index])
		end
	end

	-- Las nubes acompañan al jugador que más avanzó
	local cloudModel = clouds
	local leaderTower = towers[leader]
	if cloudModel and leaderTower then
		cloudModel:PivotTo(CFrame.new(leaderTower.center.X, 0, leaderTower.center.Z))
	end
end

return CourseService
