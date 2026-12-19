--!strict
-- Crea el recorrido. En la Fase 1 son pocas torres fijas de prueba y la lava.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local CourseService = {}

local CAP_HEIGHT = 0.5

local function makeTower(parent: Instance, index: number, centerZ: number, side: number)
	local pillarHeight = Config.TowerTopY - CAP_HEIGHT

	local pillar = Instance.new("Part")
	pillar.Name = `Tower{index}_Pillar`
	pillar.Anchored = true
	pillar.Size = Vector3.new(side, pillarHeight, side)
	pillar.Position = Vector3.new(0, pillarHeight / 2, centerZ)
	pillar.Material = Enum.Material.Slate
	pillar.Color = Color3.fromRGB(70, 70, 80)
	pillar.TopSurface = Enum.SurfaceType.Smooth
	pillar.Parent = parent

	-- La tapa es donde se aterriza. La torre 0 usa SpawnLocation para que ahí aparezcan los jugadores.
	local cap: BasePart
	if index == 0 then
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
	cap.Name = `Tower{index}`
	cap.Anchored = true
	cap.Size = Vector3.new(side, CAP_HEIGHT, side)
	cap.Position = Vector3.new(0, Config.TowerTopY - CAP_HEIGHT / 2, centerZ)
	cap.Material = Enum.Material.SmoothPlastic
	cap.Color = if index == 0 then Color3.fromRGB(80, 200, 120) else Color3.fromRGB(90, 160, 255)
	cap:SetAttribute("Index", index)
	cap:SetAttribute("TopY", Config.TowerTopY)
	cap.Parent = parent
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

	local course = Instance.new("Folder")
	course.Name = "Course"

	makeTower(course, 0, 0, Config.StartTowerSide)
	for i, distance in Config.TestTowerDistances do
		makeTower(course, i, distance, Config.TestTowerSide)
	end

	local lava = Instance.new("Part")
	lava.Name = "Lava"
	lava.Anchored = true
	lava.CanCollide = false
	lava.Size = Vector3.new(2048, 2, 2048)
	lava.Position = Vector3.new(0, Config.LavaSurfaceY - 1, 0)
	lava.Material = Enum.Material.Neon
	lava.Color = Color3.fromRGB(255, 90, 20)
	lava.Transparency = 0.1
	lava.Parent = course

	course.Parent = workspace
	print(`[Course] {#Config.TestTowerDistances + 1} torres de prueba creadas`)
end

return CourseService
