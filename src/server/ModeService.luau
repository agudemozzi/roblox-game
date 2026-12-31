--!strict
-- Pasa a los jugadores del lobby a un modo de juego y de vuelta.
-- El modo de cada uno está en su atributo "Mode" ("lobby", "classic" o "race"), que ven todos los clientes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CourseService = require(script.Parent.CourseService)
local LobbyService = require(script.Parent.LobbyService)
local RaceService = require(script.Parent.RaceService)
local Respawn = require(script.Parent.Respawn)
local RunTracker = require(script.Parent.RunTracker)

local ModeService = {}

local CHECK_INTERVAL = 0.1
local STAND_HEIGHT = 3.5 -- studs del centro del personaje sobre la tapa al llegar

local teleportRemote = Remotes.get("Teleport")
local returnRemote = Remotes.get("ReturnToLobby")

local function enterClassic(player: Player)
	local tower = CourseService.getTower(0)
	if not tower then
		return
	end
	RunTracker.setMode(player, "classic")
	-- Lo mueve su propio cliente, que es quien maneja la física del personaje: así no hay tirones
	local spot = tower.center + Vector3.new(0, STAND_HEIGHT, 0)
	teleportRemote:FireClient(player, CFrame.lookAt(spot, spot + Vector3.zAxis))
end

local function returnToLobby(player: Player)
	local mode = RunTracker.getMode(player)
	if Respawn.isLoading(player) or not mode or mode == "lobby" then
		return
	end
	RunTracker.setMode(player, "lobby")
	Respawn.now(player)
end

function ModeService.start()
	local atRacePortal: { [Player]: boolean } = {}
	Players.PlayerRemoving:Connect(function(player)
		atRacePortal[player] = nil
	end)
	returnRemote.OnServerEvent:Connect(returnToLobby)

	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			for _, player in Players:GetPlayers() do
				if RunTracker.getMode(player) ~= "lobby" then
					continue
				end
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
					local portal = LobbyService.portalAt(root.Position)
					if portal == "classic" then
						enterClassic(player)
					elseif portal == "race" and not atRacePortal[player] then
						RaceService.signUp(player)
					end
					-- Anota una vez por visita: si se baja estando ahí parado, no lo vuelve a anotar
					atRacePortal[player] = if portal == "race" then true else nil
				end
			end
		end
	end)
end

return ModeService
