--!strict
-- Lleva el puntaje de cada jugador y valida en el servidor los aterrizajes que informa el cliente.
--
-- Puntos: si un salto avanza n torres, suma n² (1, 4, 9, 16, 25). Arriesgar se paga.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TowerFooting = require(ReplicatedStorage.Shared.TowerFooting)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)
local CourseService = require(script.Parent.CourseService)
local HelmetService = require(script.Parent.HelmetService)
local LobbyService = require(script.Parent.LobbyService)
local RaceCourse = require(script.Parent.RaceCourse)

export type Mode = "lobby" | "classic" | "race"

type RunState = {
	mode: Mode,
	current: number, -- torre donde está (la más lejana alcanzada en esta partida)
	points: number, -- puntos de esta partida
	best: number, -- récord de puntos (el guardado, cuando termina de cargar)
	debug: boolean, -- arrancó con DebugStartTower: sus récords no se guardan
	newBest: boolean, -- ¿esta partida ya superó el récord?
	reported: number, -- última torre que informó el cliente (puede no estar validada todavía)
	pending: { Hop }, -- saltos informados que esperan validación, en orden
	pointsStat: IntValue, -- lo que ven todos en la lista de jugadores
	bestStat: IntValue,
}

-- Un salto informado por el cliente: de qué torre a qué torre
type Hop = { from: number, to: number }

local RunTracker = {}

local VALIDATION_INTERVAL = 0.1
local VALIDATION_TIMEOUT = 1.5 -- la posición del cliente le llega al servidor con retraso: esperamos a verla

local states: { [Player]: RunState } = {}
local recordListener: ((player: Player, points: number, tower: number) -> ())? = nil
local raceListener: ((player: Player, tower: number) -> ())? = nil

local landedRemote = Remotes.get("Landed")
local runUpdateRemote = Remotes.get("RunUpdate")
local runEndedRemote = Remotes.get("RunEnded")
local announceRemote = Remotes.get("Announce")

local function syncCourse()
	local indices = {}
	for _, state in states do
		-- Los que están en la carrera avanzan por otro recorrido
		table.insert(indices, if state.mode == "race" then 0 else state.current)
	end
	CourseService.sync(indices)
end

-- "leaderstats" es la carpeta donde Roblox espera los puntajes de cada jugador. Se replica a todos, y de
-- ahí los lee la tabla de arriba a la derecha (ScoreboardController, en el cliente).
local function createLeaderstats(player: Player): (IntValue, IntValue)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local points = Instance.new("IntValue")
	points.Name = "Puntos"
	points.Parent = folder
	local best = Instance.new("IntValue")
	best.Name = "Récord"
	best.Parent = folder
	folder.Parent = player
	return points, best
end

local function syncLeaderstats(state: RunState)
	state.pointsStat.Value = state.points
	state.bestStat.Value = state.best
end

local function towerOf(state: RunState, index: number)
	return if state.mode == "race" then RaceCourse.getTower(index) else CourseService.getTower(index)
end

local function sendUpdate(player: Player, state: RunState, advanced: number, gained: number)
	runUpdateRemote:FireClient(player, {
		score = state.points,
		tower = state.current,
		best = state.best,
		advanced = advanced,
		gained = gained,
	})
end

-- Devuelve nil si el personaje está sobre la tapa de la torre, o el motivo por el que no
local function checkPosition(player: Player, state: RunState, index: number): string?
	local tower = towerOf(state, index)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not tower then
		return "la torre no existe"
	end
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return "sin personaje vivo"
	end
	return TowerFooting.problem(root.Position - tower.center, tower.side, tower.sides, tower.yaw)
end

-- Cada salto se puntúa por lo que avanzó desde la torre donde despegó, no desde la última validada.
-- Así, varios saltitos seguidos de a una torre suman 1 + 1 + 1 aunque el servidor los confirme todos juntos.
local function acceptClassic(player: Player, state: RunState, index: number)
	while #state.pending > 0 and state.pending[1].to <= index do
		local hop = table.remove(state.pending, 1) :: Hop
		local advanced = hop.to - math.max(hop.from, state.current)
		if advanced > 0 then
			local gained = advanced * advanced
			state.current = hop.to
			state.points += gained
			if state.points > state.best then
				state.best = state.points
				state.newBest = true
			end
			syncLeaderstats(state)
			local listener = recordListener
			if listener and not state.debug then
				listener(player, state.points, state.current)
			end
			sendUpdate(player, state, advanced, gained)
			HelmetService.update(player, state.current, Config.HelmetCinematicDelay)
			if advanced >= Config.AnnounceMinTowers then
				announceRemote:FireAllClients({ name = player.DisplayName, advanced = advanced, gained = gained })
			end
		end
	end
	syncCourse()
end

-- En la carrera no hay puntos ni récord: solo importa a qué torre llegó
local function acceptRace(player: Player, state: RunState, index: number)
	while #state.pending > 0 and state.pending[1].to <= index do
		local hop = table.remove(state.pending, 1) :: Hop
		local advanced = hop.to - math.max(hop.from, state.current)
		if advanced > 0 then
			state.current = hop.to
			player.RespawnLocation = RaceCourse.getSpawn(RaceCourse.checkpointFor(state.current))
			sendUpdate(player, state, advanced, 0)
			local listener = raceListener
			if listener then
				listener(player, state.current)
			end
		end
	end
end

local function accept(player: Player, state: RunState, index: number)
	if state.mode == "race" then
		acceptRace(player, state, index)
	else
		acceptClassic(player, state, index)
	end
end

local function onLanded(player: Player, index: unknown)
	local state = states[player]
	if not state or state.mode == "lobby" or typeof(index) ~= "number" or index % 1 ~= 0 then
		return
	end
	local from = math.max(state.reported, state.current)
	if index <= from or index > from + Config.MaxSkip then
		return
	end
	state.reported = index
	table.insert(state.pending, { from = from, to = index })

	-- Revisamos varias veces: el servidor ve la posición del jugador con unas décimas de retraso
	task.spawn(function()
		local deadline = os.clock() + VALIDATION_TIMEOUT
		local mode = state.mode
		local reason: string? = nil
		while os.clock() < deadline do
			if states[player] ~= state or state.mode ~= mode or index <= state.current then
				return -- murió, se fue o ya se contó un aterrizaje más lejano
			end
			reason = checkPosition(player, state, index)
			if not reason then
				accept(player, state, index)
				return
			end
			task.wait(VALIDATION_INTERVAL)
		end
		warn(`[Run] aterrizaje en la torre {index} de {player.Name} rechazado: {reason}`)
	end)
end

local function resetRun(state: RunState)
	state.current = 0
	state.points = 0
	state.newBest = false
	syncLeaderstats(state)
	state.reported = 0
	table.clear(state.pending)
	syncCourse()
end

local function onDied(player: Player)
	local state = states[player]
	if not state then
		return
	end
	if state.mode == "race" then
		-- En la carrera no se pierde: se sigue desde el último punto de control
		state.current = RaceCourse.checkpointFor(state.current)
		state.reported = state.current
		table.clear(state.pending)
		sendUpdate(player, state, 0, 0)
		return
	end
	-- Caerse del lobby no es perder una partida: solo reaparece
	if state.mode == "classic" then
		runEndedRemote:FireClient(player, {
			score = state.points,
			tower = state.current,
			best = state.best,
			isNewBest = state.newBest and state.points > 0,
		})
	end
	resetRun(state)
end

-- Cambia de modo: corta la partida en curso (el récord queda) y define dónde reaparece
function RunTracker.setMode(player: Player, mode: Mode)
	local state = states[player]
	if not state then
		return
	end
	state.mode = mode
	if mode == "race" then
		player.RespawnLocation = RaceCourse.getSpawn(0)
	elseif mode == "classic" then
		player.RespawnLocation = CourseService.getSpawn()
	else
		player.RespawnLocation = LobbyService.getSpawn()
	end
	player:SetAttribute("Mode", mode)
	resetRun(state)
	sendUpdate(player, state, 0, 0)
end

-- Avisa los puntos y la torre de la partida cada vez que alguien avanza (DataService decide si es récord)
function RunTracker.onRecord(listener: (player: Player, points: number, tower: number) -> ())
	recordListener = listener
end

-- Avisa cada torre nueva que alguien alcanza en la carrera
function RunTracker.onRaceAdvance(listener: (player: Player, tower: number) -> ())
	raceListener = listener
end

-- Récord guardado de otras veces. Puede llegar cuando el jugador ya está jugando.
function RunTracker.applySavedBest(player: Player, best: number)
	local state = states[player]
	if not state or best <= state.best then
		return
	end
	state.best = best
	state.newBest = false
	syncLeaderstats(state)
	sendUpdate(player, state, 0, 0)
end

function RunTracker.getMode(player: Player): Mode?
	local state = states[player]
	return if state then state.mode else nil
end

-- Solo en Studio: atributo numérico "DebugStartTower" en Workspace para arrancar desde esa torre
local function debugStartTower(): number
	if not RunService:IsStudio() then
		return 0
	end
	local value = workspace:GetAttribute("DebugStartTower")
	if typeof(value) == "number" and value > 0 then
		return math.floor(value)
	end
	return 0
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		onDied(player)
	end)

	local startTower = debugStartTower()
	local state = states[player]
	if state and startTower > 0 and state.mode ~= "race" then
		-- Primero se crean las torres y se mueve al jugador; recién después se cambia su torre actual
		-- (si no, el límite de caída de la torre de destino lo mataría antes de llegar)
		CourseService.sync({ startTower })
		local tower = CourseService.getTower(startTower)
		task.delay(0.5, function()
			if tower and character.Parent and states[player] == state then
				RunTracker.setMode(player, "classic")
				character:PivotTo(CFrame.new(tower.center + Vector3.new(0, 4, 0)))
				state.debug = true
				state.current = startTower
				state.reported = startTower
				table.clear(state.pending)
				syncCourse()
				sendUpdate(player, state, 0, 0)
				HelmetService.update(player, startTower)
				print(`[Run] debug: {player.Name} arranca en la torre {startTower}`)
			end
		end)
	end

	-- Estado inicial para la interfaz (el cliente puede tardar unos instantes en escuchar)
	task.delay(1, function()
		local current = states[player]
		if current and player.Parent then
			sendUpdate(player, current, 0, 0)
		end
	end)
end

-- Torre en la que está el jugador, en el recorrido de su modo (en el lobby, la 0 del Clásico)
function RunTracker.getTower(player: Player): TowerGenerator.TowerData?
	local state = states[player]
	return if state then towerOf(state, state.current) else nil
end

function RunTracker.start()
	landedRemote.OnServerEvent:Connect(onLanded)

	local function onPlayerAdded(player: Player)
		local pointsStat, bestStat = createLeaderstats(player)
		states[player] = {
			mode = "lobby",
			current = 0,
			points = 0,
			best = 0,
			debug = false,
			newBest = false,
			reported = 0,
			pending = {},
			pointsStat = pointsStat,
			bestStat = bestStat,
		}
		RunTracker.setMode(player, "lobby")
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
