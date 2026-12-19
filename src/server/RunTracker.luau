--!strict
-- Lleva el puntaje de cada jugador y valida en el servidor los aterrizajes que informa el cliente.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CourseService = require(script.Parent.CourseService)

type RunState = {
	current: number, -- torre más lejana alcanzada en esta partida
	best: number, -- récord de la sesión
	newBest: boolean, -- ¿esta partida ya superó el récord?
}

local RunTracker = {}

local states: { [Player]: RunState } = {}

local landedRemote = Remotes.get("Landed")
local runUpdateRemote = Remotes.get("RunUpdate")
local runEndedRemote = Remotes.get("RunEnded")

local function syncCourse()
	local indices = {}
	for _, state in states do
		table.insert(indices, state.current)
	end
	CourseService.sync(indices)
end

local function onLanded(player: Player, index: unknown)
	local state = states[player]
	if not state or typeof(index) ~= "number" or index % 1 ~= 0 then
		return
	end
	-- Solo cuenta avanzar, y hasta 2 torres de una (saltarse una está permitido)
	if index <= state.current or index > state.current + 2 then
		return
	end

	local tower = CourseService.getTower(index)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not tower or not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return
	end

	-- El jugador tiene que estar realmente arriba de la tapa de esa torre (con 1 stud de margen)
	local offset = root.Position - tower.center
	local margin = tower.side / 2 + 1
	if math.abs(offset.X) > margin or math.abs(offset.Z) > margin or offset.Y < -1 or offset.Y > 6 then
		return
	end

	state.current = index
	if index > state.best then
		state.best = index
		state.newBest = true
	end
	runUpdateRemote:FireClient(player, { score = state.current, best = state.best })
	syncCourse()
end

local function onDied(player: Player)
	local state = states[player]
	if not state then
		return
	end
	runEndedRemote:FireClient(player, {
		score = state.current,
		best = state.best,
		isNewBest = state.newBest and state.current > 0,
	})
	state.current = 0
	state.newBest = false
	syncCourse()
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		onDied(player)
	end)
	-- Estado inicial para la interfaz (el cliente puede tardar unos instantes en escuchar)
	task.delay(1, function()
		local state = states[player]
		if state and player.Parent then
			runUpdateRemote:FireClient(player, { score = state.current, best = state.best })
		end
	end)
end

function RunTracker.start()
	landedRemote.OnServerEvent:Connect(onLanded)

	local function onPlayerAdded(player: Player)
		states[player] = { current = 0, best = 0, newBest = false }
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
		syncCourse()
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		syncCourse()
	end)
end

return RunTracker
