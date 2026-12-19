--!strict
-- Recorrido infinito. Los datos de las torres se generan en orden con una semilla (así es el
-- mismo para todos); las partes solo existen cerca de cada jugador, para no acumular objetos.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)

type TowerData = TowerGenerator.TowerData

local CourseService = {}

local CAP_HEIGHT = 0.5

local rng = Random.new()
local towers: { [number]: TowerData } = {}
local highestGenerated = 0
local built: { [number]: { BasePart } } = {}
local course: Folder? = nil
local lava: BasePart? = nil

local function ensureGenerated(upTo: number)
	while highestGenerated < upTo do
		local index = highestGenerated + 1
		towers[index] = TowerGenerator.nextTower(rng, index, towers[highestGenerated])
		highestGenerated = index
	end
end

local function makeTower(parent: Instance, data: TowerData): { BasePart }
	local topY = data.center.Y
	local pillarHeight = topY - CAP_HEIGHT

	local pillar = Instance.new("Part")
	pillar.Name = `Tower{data.index}_Pillar`
	pillar.Anchored = true
	pillar.Size = Vector3.new(data.side, pillarHeight, data.side)
	pillar.Position = Vector3.new(data.center.X, pillarHeight / 2, data.center.Z)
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

	local lavaPart = Instance.new("Part")
	lavaPart.Name = "Lava"
	lavaPart.Anchored = true
	lavaPart.CanCollide = false
	lavaPart.Size = Vector3.new(4096, 2, 4096)
	lavaPart.Position = Vector3.new(0, Config.LavaSurfaceY - 1, 0)
	lavaPart.Material = Enum.Material.Neon
	lavaPart.Color = Color3.fromRGB(255, 90, 20)
	lavaPart.Transparency = 0.1
	lavaPart.Parent = folder
	lava = lavaPart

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

	-- La lava acompaña al jugador que más avanzó
	local lavaPart = lava
	local leaderTower = towers[leader]
	if lavaPart and leaderTower then
		lavaPart.Position = Vector3.new(leaderTower.center.X, Config.LavaSurfaceY - 1, leaderTower.center.Z)
	end
end

return CourseService
