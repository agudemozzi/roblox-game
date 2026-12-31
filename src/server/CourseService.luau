--!strict
-- Recorrido infinito. Los datos de las torres se generan en orden con una semilla (así es el
-- mismo para todos); las partes solo existen cerca de cada jugador, para no acumular objetos.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)
local TowerStyle = require(script.Parent.TowerStyle)

type TowerData = TowerGenerator.TowerData

local CourseService = {}

local rng = Random.new()
local courseSeed = 0
local towers: { [number]: TowerData } = {}
local highestGenerated = 0
local built: { [number]: { BasePart } } = {}
local course: Folder? = nil

local function ensureGenerated(upTo: number)
	while highestGenerated < upTo do
		local index = highestGenerated + 1
		towers[index] = TowerGenerator.nextTower(rng, index, towers[highestGenerated])
		highestGenerated = index
	end
end

local function makeTower(parent: Instance, data: TowerData): { BasePart }
	-- Misma semilla por torre: si se borra y se vuelve a crear, queda igual
	local styleRng = Random.new(courseSeed * 7 + data.index)
	local zone = TowerStyle.zone(data.index, styleRng)
	-- La tapa es donde se aterriza: es la única pieza que se llama Tower<n> y lleva los atributos
	local pieces, cap = TowerStyle.build(parent, data, zone)
	cap.Name = `Tower{data.index}`
	cap:SetAttribute("Index", data.index)
	cap:SetAttribute("TopY", data.center.Y)
	cap:SetAttribute("Floating", data.index >= Config.FloatingFromTower)
	cap:SetAttribute("Side", data.side)
	cap:SetAttribute("Sides", data.sides)
	cap:SetAttribute("Yaw", data.yaw)
	cap.Parent = parent

	-- En la torre 0 reaparecen los que están jugando al Clásico (ver RunTracker.setMode)
	if data.index == 0 then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "Spawn"
		spawn.Anchored = true
		spawn.CanCollide = false
		spawn.CanQuery = false
		spawn.CanTouch = false
		spawn.Transparency = 1
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.AllowTeamChangeOnTouch = false
		spawn.Size = Vector3.new(6, 0.2, 6)
		-- Mirando hacia el recorrido (+Z)
		spawn.CFrame = CFrame.new(data.center - Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, math.pi, 0)
		local decal = spawn:FindFirstChildOfClass("Decal")
		if decal then
			decal.Transparency = 1
		end
		spawn.Parent = parent
		table.insert(pieces, spawn)
	end

	return pieces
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
	courseSeed = seed
	towers = { [0] = TowerGenerator.first() }
	highestGenerated = 0

	local folder = Instance.new("Folder")
	folder.Name = "Course"
	folder.Parent = workspace
	course = folder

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

-- Dónde reaparecen los que están jugando en el recorrido
function CourseService.getSpawn(): SpawnLocation?
	local spawn = course and course:FindFirstChild("Spawn")
	return if spawn and spawn:IsA("SpawnLocation") then spawn else nil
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
	for _, focus in focusIndices do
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
end

return CourseService
