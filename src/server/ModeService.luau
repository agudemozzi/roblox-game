--!strict
-- Pasa a los jugadores del lobby a un modo de juego y de vuelta.
-- El modo de cada uno está en su atributo "Mode" ("lobby" o "classic"), que ven todos los clientes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CourseService = require(script.Parent.CourseService)
local LobbyService = require(script.Parent.LobbyService)
local RunTracker = require(script.Parent.RunTracker)

local ModeService = {}

local CHECK_INTERVAL = 0.1
local STAND_HEIGHT = 3.5 -- studs del centro del personaje sobre la tapa al llegar

local teleportRemote = Remotes.get("Teleport")
local returnRemote = Remotes.get("ReturnToLobby")
local loading: { [Player]: boolean } = {}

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
	if loading[player] or RunTracker.getMode(player) ~= "classic" then
		return
	end
	RunTracker.setMode(player, "lobby")
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return -- ya está por reaparecer, y va a hacerlo en el lobby
	end
	-- Personaje nuevo: así no arrastra el salto, la caída ni el casco de la partida
	loading[player] = true
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	loading[player] = nil
	if not ok then
		warn(`[Mode] {player.Name} no pudo volver al lobby: {err}`)
	end
end

function ModeService.start()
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
					if LobbyService.portalAt(root.Position) == "classic" then
						enterClassic(player)
					end
				end
			end
		end
	end)
end

return ModeService
