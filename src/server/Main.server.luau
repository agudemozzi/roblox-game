--!strict
-- Punto de entrada del servidor.

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Fall = require(ReplicatedStorage.Shared.Fall)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CourseService = require(script.Parent.CourseService)
local DataService = require(script.Parent.DataService)
local LeaderboardService = require(script.Parent.LeaderboardService)
local LobbyService = require(script.Parent.LobbyService)
local ModeService = require(script.Parent.ModeService)
local RaceService = require(script.Parent.RaceService)
local RunTracker = require(script.Parent.RunTracker)

Players.RespawnTime = Config.RespawnTime
CourseService.build()
LobbyService.build()
RunTracker.start()
ModeService.start()
RaceService.start()
DataService.start()
LeaderboardService.start()

-- Los jugadores no chocan entre sí (se ven pero se atraviesan)
local PLAYERS_GROUP = "Players"
pcall(function()
	PhysicsService:RegisterCollisionGroup(PLAYERS_GROUP)
end)
PhysicsService:CollisionGroupSetCollidable(PLAYERS_GROUP, PLAYERS_GROUP, false)

local function setCollisionGroup(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = PLAYERS_GROUP
	end
end

local function onCharacterAdded(character: Model)
	for _, descendant in character:GetDescendants() do
		setCollisionGroup(descendant)
	end
	character.DescendantAdded:Connect(setCollisionGroup)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded(player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

-- El cliente avisa su pose (cargando, en el aire o quieto). La guardamos como atributo del
-- personaje para que todos los clientes puedan animar a los demás jugadores.
local VALID_POSES = { idle = true, charging = true, airborne = true }
local poseRemote = Remotes.get("PoseState")
poseRemote.OnServerEvent:Connect(function(player: Player, pose: unknown)
	if typeof(pose) ~= "string" or not VALID_POSES[pose] then
		return
	end
	local character = player.Character
	if character then
		character:SetAttribute("Pose", pose)
		character:SetAttribute("PoseStartedAt", workspace:GetServerTimeNow())
	end
end)

-- Si alguien cae debajo de sus nubes, pierde. El límite depende de la torre actual: cuanto más alto,
-- más larga es la caída (ver Fall.luau). Se revisa en el servidor.
task.spawn(function()
	while true do
		task.wait(0.1)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local tower = RunTracker.getTower(player)
			if humanoid and root and root:IsA("BasePart") and tower and humanoid.Health > 0 then
				local killY = Fall.killY(tower.center.Y, tower.index)
				if root.Position.Y < killY then
					humanoid.Health = 0
				end
			end
		end
	end
end)

print("[Server] Juego iniciado")
