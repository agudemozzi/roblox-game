--!strict
-- Recorrido de la Carrera: uno nuevo en cada carrera, con la misma dificultad que el Clásico, pero con final.
-- Está lejos del Clásico y avanza para el otro lado (-Z), así nunca se cruzan.
-- Cada RaceCheckpointEvery torres (las de descanso) hay un punto de control donde se reaparece al caer.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)
local TowerBuilder = require(script.Parent.TowerBuilder)

type TowerData = TowerGenerator.TowerData

local RaceCourse = {}

local BUILD_BATCH = 4 -- torres que se crean por cuadro, para que no se trabe el juego
local CHECKPOINT_COLOR = Color3.fromRGB(90, 220, 255)
local GOAL_COLOR = Color3.fromRGB(255, 205, 70)
local BEACON_HEIGHT = 60

local origin = CFrame.new(0, 0, -Config.RaceDistance) * CFrame.Angles(0, math.pi, 0)
local folder: Folder? = nil
local towers: { [number]: TowerData } = {}
local ready = false

-- El generador siempre arranca en el origen y hacia +Z: acá se lleva a su lugar
local function place(data: TowerData): TowerData
	local placed = table.clone(data)
	placed.center = origin:PointToWorldSpace(data.center)
	placed.yaw = data.yaw + math.pi
	placed.heading = data.heading + math.pi
	return placed
end

-- Columna de luz y cartel, para ver de lejos los puntos de control y la meta
local function makeBeacon(parent: Instance, data: TowerData, text: string, color: Color3)
	local beacon = Instance.new("Part")
	beacon.Name = "Baliza"
	beacon.Shape = Enum.PartType.Cylinder
	beacon.Anchored = true
	beacon.CanCollide = false
	beacon.CanQuery = false
	beacon.CanTouch = false
	beacon.CastShadow = false
	beacon.Material = Enum.Material.Neon
	beacon.Color = color
	beacon.Transparency = 0.8
	beacon.Size = Vector3.new(BEACON_HEIGHT, data.side * 0.7, data.side * 0.7)
	beacon.CFrame = CFrame.new(data.center + Vector3.new(0, BEACON_HEIGHT / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2)

	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromScale(12, 3) -- en studs
	sign.StudsOffsetWorldSpace = Vector3.new(0, 11 - BEACON_HEIGHT / 2, 0)
	sign.MaxDistance = 250
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = sign
	sign.Parent = beacon
	beacon.Parent = parent
end

function RaceCourse.start(): Folder
	local created = Instance.new("Folder")
	created.Name = "RaceCourse"
	created.Parent = workspace
	folder = created
	return created
end

function RaceCourse.isReady(): boolean
	return ready
end

function RaceCourse.clear()
	ready = false
	towers = {}
	if folder then
		folder:ClearAllChildren()
	end
end

-- Arma un recorrido nuevo de a poco. Vuelve cuando está completo.
function RaceCourse.build()
	RaceCourse.clear()
	local parent = folder
	if not parent then
		return
	end
	local seed = Random.new():NextInteger(1, 2 ^ 30)
	local rng = Random.new(seed)
	local current = TowerGenerator.first()
	local list = { [0] = current }
	for index = 1, Config.RaceGoalTower do
		current = TowerGenerator.nextTower(rng, index, current)
		list[index] = current
	end
	for index = 0, Config.RaceGoalTower do
		list[index] = place(list[index])
	end
	towers = list

	for index = 0, Config.RaceGoalTower do
		local data = list[index]
		TowerBuilder.build(parent, data, seed)
		if index == Config.RaceGoalTower then
			makeBeacon(parent, data, "META", GOAL_COLOR)
		elseif index > 0 and index % Config.RaceCheckpointEvery == 0 then
			makeBeacon(parent, data, `CONTROL {index}`, CHECKPOINT_COLOR)
		end
		if RaceCourse.checkpointFor(index) == index then
			local toward = list[index + 1] or data
			local facing = (toward.center - data.center) * Vector3.new(1, 0, 1)
			if facing.Magnitude < 1e-3 then
				facing = -Vector3.zAxis
			end
			TowerBuilder.makeSpawn(parent, `Spawn{index}`, data.center, facing.Unit)
		end
		if index % BUILD_BATCH == BUILD_BATCH - 1 then
			task.wait()
		end
	end
	ready = true
end

function RaceCourse.getTower(index: number): TowerData?
	return towers[index]
end

-- Último punto de control de alguien que llegó a esa torre (la largada y la meta también lo son)
function RaceCourse.checkpointFor(index: number): number
	if index >= Config.RaceGoalTower then
		return Config.RaceGoalTower
	end
	return index - index % Config.RaceCheckpointEvery
end

function RaceCourse.getSpawn(checkpoint: number): SpawnLocation?
	local spawn = folder and folder:FindFirstChild(`Spawn{checkpoint}`)
	return if spawn and spawn:IsA("SpawnLocation") then spawn else nil
end

return RaceCourse
