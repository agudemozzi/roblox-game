--!strict
-- Guarda los récords de cada jugador entre partidas, y la torre más alta en el ranking global.
--
-- Un récord solo puede subir, así que siempre se guarda el mayor entre lo que ya estaba y lo nuevo. Con eso,
-- si falla la carga, o si alguien pasa de un servidor a otro antes de que termine de guardarse, no se pierde nada.
--
-- Hace falta que el juego esté publicado. En Studio, además: Game Settings > Security > Enable Studio Access
-- to API Services. Sin eso el juego funciona igual, pero los récords duran lo que dura la sesión.
-- Lo que se juega en Studio se guarda aparte ("_studio") y no aparece en el ranking real.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local RunTracker = require(script.Parent.RunTracker)

type Record = {
	points: number,
	tower: number,
	dirty: boolean, -- ¿tiene algo sin guardar?
}

local DataService = {}

local SUFFIX = if RunService:IsStudio() then "_studio" else ""
local PROGRESS_STORE = "Progress_v1" .. SUFFIX
local RANKING_STORE = "TopTower_v1" .. SUFFIX
local ATTEMPTS = 3
local RETRY_WAIT = 2
local SAVE_INTERVAL = 30 -- segundos entre guardados de lo que haya cambiado
local CLOSE_TIMEOUT = 25 -- Roblox da 30 segundos al cerrar un servidor

local progressStore: DataStore? = nil
local rankingStore: OrderedDataStore? = nil
local records: { [Player]: Record } = {}
local saving = 0

local function retry(description: string, action: () -> ()): boolean
	local problem: unknown = nil
	for attempt = 1, ATTEMPTS do
		local ok, err = pcall(action)
		if ok then
			return true
		end
		problem = err
		if attempt < ATTEMPTS then
			task.wait(RETRY_WAIT * attempt)
		end
	end
	warn(`[Data] no se pudo {description}: {problem}`)
	return false
end

local function readNumber(data: any, key: string): number
	local value = if typeof(data) == "table" then data[key] else nil
	return if typeof(value) == "number" then value else 0
end

local function save(player: Player, record: Record)
	local progress, ranking = progressStore, rankingStore
	if not progress or not ranking or not record.dirty then
		return
	end
	record.dirty = false
	saving += 1
	local key = tostring(player.UserId)
	local points, tower = record.points, record.tower
	local ok = retry(`guardar el récord de {player.Name}`, function()
		progress:UpdateAsync(key, function(old: any)
			local data = if typeof(old) == "table" then old else {}
			data.points = math.max(readNumber(old, "points"), points)
			data.tower = math.max(readNumber(old, "tower"), tower)
			return data
		end)
		if tower > 0 then
			ranking:UpdateAsync(key, function(old: number?): (number, { number }?, {}?)
				return math.max(old or 0, tower), nil, nil
			end)
		end
	end)
	if not ok then
		record.dirty = true
	end
	saving -= 1
end

local function onPlayerAdded(player: Player)
	-- Los jugadores de prueba de Studio (Server & Clients) tienen UserId negativo: no se guardan
	local store = progressStore
	if not store or player.UserId <= 0 then
		return
	end
	local record: Record = { points = 0, tower = 0, dirty = false }
	records[player] = record

	local data: any = nil
	local loaded = retry(`cargar el récord de {player.Name}`, function()
		data = store:GetAsync(tostring(player.UserId))
	end)
	if loaded and records[player] == record then
		record.points = math.max(record.points, readNumber(data, "points"))
		record.tower = math.max(record.tower, readNumber(data, "tower"))
		RunTracker.applySavedBest(player, record.points)
	end
end

local function onRecord(player: Player, points: number, tower: number)
	local record = records[player]
	if record and (points > record.points or tower > record.tower) then
		record.points = math.max(record.points, points)
		record.tower = math.max(record.tower, tower)
		record.dirty = true
	end
end

-- Los `count` primeros del ranking global, o nil si no se pudo consultar
function DataService.getTop(count: number): { { userId: number, tower: number } }?
	local store = rankingStore
	if not store then
		return nil
	end
	local top = {}
	local ok, err = pcall(function()
		for _, entry in store:GetSortedAsync(false, count):GetCurrentPage() do
			local userId = tonumber(entry.key)
			if userId then
				table.insert(top, { userId = userId, tower = entry.value })
			end
		end
	end)
	if not ok then
		warn(`[Data] no se pudo leer el ranking: {err}`)
		return nil
	end
	return top
end

function DataService.start()
	local ok, err = pcall(function()
		progressStore = DataStoreService:GetDataStore(PROGRESS_STORE)
		rankingStore = DataStoreService:GetOrderedDataStore(RANKING_STORE)
	end)
	if not ok then
		progressStore = nil
		rankingStore = nil
		warn(`[Data] sin guardado (¿el juego está publicado?): {err}`)
		return
	end

	RunTracker.onRecord(onRecord)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local record = records[player]
		records[player] = nil
		if record then
			save(player, record)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(SAVE_INTERVAL)
			for player, record in table.clone(records) do
				task.spawn(save, player, record)
			end
		end
	end)

	game:BindToClose(function()
		for player, record in table.clone(records) do
			task.spawn(save, player, record)
		end
		local deadline = os.clock() + CLOSE_TIMEOUT
		while saving > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return DataService
