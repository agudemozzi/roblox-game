--!strict
-- La Carrera: quiénes están anotados, la largada, las posiciones y el ganador.
--
-- Al anotarse se sigue jugando. Cuando hay RaceMinPlayers anotados arranca una cuenta regresiva, y al terminar
-- largan todos juntos en un recorrido nuevo (RaceCourse). Gana el primero que llega a la meta; si se acaba el
-- tiempo, el que llegó más lejos. Los que se anotan con una carrera en marcha quedan para la siguiente.
--
-- El estado viaja en atributos, así también lo ve el que entra al servidor en el medio:
--   workspace.RaceCourse: Phase ("waiting", "countdown", "hold", "running", "results") y EndsAt (hora del servidor)
--   cada jugador: RaceSigned, RaceHold y, mientras corre, RaceTower (la más lejana), RacePlace y RaceFinished
--
-- Para probarla solo en Studio: atributo booleano "DebugRace" en Workspace (arranca con un anotado).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local RaceCourse = require(script.Parent.RaceCourse)
local Respawn = require(script.Parent.Respawn)
local RunTracker = require(script.Parent.RunTracker)

type Racer = {
	player: Player,
	tower: number, -- la más lejana que alcanzó
	reachedAt: number, -- cuándo llegó a ella: desempata
}

local RaceService = {}

local TICK = 0.2
local LOAD_TIMEOUT = 8 -- segundos que se espera a que aparezcan todos en la largada

local signed: { [Player]: boolean } = {}
local racers: { Racer } = {}
local running = false
local firstFinishAt: number? = nil
local course: Folder

local function setPhase(phase: string, seconds: number?)
	course:SetAttribute("EndsAt", if seconds then workspace:GetServerTimeNow() + seconds else nil)
	course:SetAttribute("Phase", phase)
end

local function minPlayers(): number
	return if RunService:IsStudio() and workspace:GetAttribute("DebugRace") == true then 1 else Config.RaceMinPlayers
end

local function countSigned(): number
	local count = 0
	for _ in signed do
		count += 1
	end
	return count
end

local function setSigned(player: Player, value: boolean)
	signed[player] = if value then true else nil
	player:SetAttribute("RaceSigned", if value then true else nil)
end

function RaceService.signUp(player: Player)
	if player.Parent == Players and RunTracker.getMode(player) ~= "race" then
		setSigned(player, true)
	end
end

local function updatePlaces()
	table.sort(racers, function(a: Racer, b: Racer)
		if a.tower ~= b.tower then
			return a.tower > b.tower
		end
		return a.reachedAt < b.reachedAt
	end)
	for place, racer in racers do
		racer.player:SetAttribute("RaceTower", racer.tower)
		racer.player:SetAttribute("RacePlace", place)
		racer.player:SetAttribute("RaceFinished", racer.tower >= Config.RaceGoalTower)
	end
end

local function clearRacer(player: Player)
	for _, name in { "RaceHold", "RaceTower", "RacePlace", "RaceFinished" } do
		player:SetAttribute(name, nil)
	end
end

-- Saca a los que se fueron del juego o volvieron al lobby
local function dropAbsent()
	local changed = false
	for i = #racers, 1, -1 do
		local player = racers[i].player
		if player.Parent ~= Players or RunTracker.getMode(player) ~= "race" then
			table.remove(racers, i)
			clearRacer(player)
			changed = true
		end
	end
	if changed then
		updatePlaces()
	end
end

local function onAdvance(player: Player, tower: number)
	if not running then
		return
	end
	for _, racer in racers do
		if racer.player == player and tower > racer.tower then
			racer.tower = tower
			racer.reachedAt = os.clock()
			if tower >= Config.RaceGoalTower and not firstFinishAt then
				firstFinishAt = os.clock()
			end
			updatePlaces()
			return
		end
	end
end

-- Espera a que haya anotados suficientes y pase la cuenta regresiva
local function waitForPlayers()
	setPhase("waiting")
	while true do
		while countSigned() < minPlayers() do
			task.wait(TICK)
		end
		if not RaceCourse.isReady() then
			RaceCourse.build()
		end
		setPhase("countdown", Config.RaceCountdown)
		local deadline = os.clock() + Config.RaceCountdown
		while os.clock() < deadline and countSigned() >= minPlayers() do
			task.wait(TICK)
		end
		if countSigned() >= minPlayers() then
			return
		end
		setPhase("waiting") -- alguien se bajó
	end
end

local function lineUp()
	setPhase("hold")
	racers = {}
	local pending = 0
	for player in table.clone(signed) do
		setSigned(player, false)
		player:SetAttribute("RaceHold", true)
		RunTracker.setMode(player, "race")
		table.insert(racers, { player = player, tower = 0, reachedAt = 0 })
		pending += 1
		task.spawn(function()
			Respawn.now(player)
			pending -= 1
		end)
	end
	updatePlaces()
	local deadline = os.clock() + LOAD_TIMEOUT
	while pending > 0 and os.clock() < deadline do
		task.wait(TICK)
	end
	setPhase("hold", Config.RaceHoldTime)
	task.wait(Config.RaceHoldTime)
end

local function run()
	firstFinishAt = nil
	running = true
	setPhase("running", Config.RaceDuration)
	for _, racer in racers do
		racer.player:SetAttribute("RaceHold", nil)
	end
	local alone = #racers <= 1 -- solo pasa con DebugRace
	local deadline = os.clock() + Config.RaceDuration
	local shortened = false
	while os.clock() < deadline do
		task.wait(TICK)
		dropAbsent()
		local finished = 0
		for _, racer in racers do
			if racer.tower >= Config.RaceGoalTower then
				finished += 1
			end
		end
		if finished == #racers or (#racers == 1 and not alone) then
			break -- llegaron todos, o quedó uno solo
		end
		local first = firstFinishAt
		if first and not shortened then
			shortened = true
			deadline = math.min(deadline, first + Config.RaceFinishGrace)
			setPhase("running", deadline - os.clock())
		end
	end
	running = false
end

local function showResults()
	dropAbsent()
	if #racers == 0 then
		return
	end
	setPhase("results", Config.RaceResultsTime)
	task.wait(Config.RaceResultsTime)
end

local function sendBack()
	dropAbsent()
	for _, racer in racers do
		local player = racer.player
		clearRacer(player)
		RunTracker.setMode(player, "lobby")
		task.spawn(Respawn.now, player)
	end
	racers = {}
	task.wait(1) -- que ya estén en el lobby antes de sacarles el piso
	RaceCourse.clear() -- el próximo recorrido es nuevo
end

function RaceService.start()
	course = RaceCourse.start()
	setPhase("waiting")
	RunTracker.onRaceAdvance(onAdvance)

	Remotes.get("RaceSignUp").OnServerEvent:Connect(function(player: Player, value: unknown)
		if value == true then
			RaceService.signUp(player)
		elseif value == false then
			setSigned(player, false)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		signed[player] = nil
	end)

	task.spawn(function()
		while true do
			waitForPlayers()
			lineUp()
			run()
			showResults()
			sendBack()
		end
	end)
end

return RaceService
