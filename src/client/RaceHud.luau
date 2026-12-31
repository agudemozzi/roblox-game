--!strict
-- Interfaz de la Carrera:
--   * abajo al centro, el aviso para anotarse o bajarse. Se ve también desde el Clásico, sin volver al lobby;
--   * en la carrera, el tiempo, la torre y el puesto arriba, y las posiciones a la izquierda;
--   * el 3, 2, 1 de la largada y el resultado final.
-- Todo sale de los atributos que mantiene el servidor (ver RaceService).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RaceHud = {}

local UPDATE_INTERVAL = 0.1
local GO_TIME = 1 -- segundos que se ve el "¡YA!"
local CHECKPOINT_TIME = 2 -- y el aviso de punto de control
local MAX_ROWS = 6
local PANEL_COLOR = Color3.fromRGB(20, 20, 24)
local ACCENT = Color3.fromRGB(255, 170, 60)
local LOCAL_COLOR = Color3.fromRGB(255, 220, 90)
local WHITE = Color3.new(1, 1, 1)

type Racer = { player: Player, place: number, tower: number, finished: boolean }

local localPlayer = Players.LocalPlayer
local signUp: Frame
local signUpText: TextLabel
local signUpButton: TextButton
local timeLabel: TextLabel
local infoLabel: TextLabel
local standings: Frame
local rows: { TextLabel } = {}
local bigLabel: TextLabel
local noticeLabel: TextLabel
local noticeUntil = 0

local function makeLabel(parent: Instance, position: UDim2, size: UDim2): TextLabel
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 0.4
	label.Visible = false
	label.Text = ""
	label.Parent = parent
	return label
end

local function makePanel(parent: Instance): Frame
	local panel = Instance.new("Frame")
	panel.BackgroundColor3 = PANEL_COLOR
	panel.BackgroundTransparency = 0.25
	panel.BorderSizePixel = 0
	panel.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel
	panel.Parent = parent
	return panel
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Race"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	signUp = makePanel(gui)
	signUp.AnchorPoint = Vector2.new(0.5, 1)
	signUp.Position = UDim2.new(0.5, 0, 1, -10)
	signUp.Size = UDim2.fromOffset(340, 36)
	signUpText = Instance.new("TextLabel")
	signUpText.BackgroundTransparency = 1
	signUpText.Position = UDim2.fromOffset(12, 0)
	signUpText.Size = UDim2.new(1, -116, 1, 0)
	signUpText.Font = Enum.Font.GothamBold
	signUpText.TextSize = 14
	signUpText.TextColor3 = WHITE
	signUpText.TextXAlignment = Enum.TextXAlignment.Left
	signUpText.TextTruncate = Enum.TextTruncate.AtEnd
	signUpText.Parent = signUp
	signUpButton = Instance.new("TextButton")
	signUpButton.AnchorPoint = Vector2.new(1, 0.5)
	signUpButton.Position = UDim2.new(1, -4, 0.5, 0)
	signUpButton.Size = UDim2.fromOffset(96, 28)
	signUpButton.BackgroundColor3 = ACCENT
	signUpButton.BorderSizePixel = 0
	signUpButton.Font = Enum.Font.GothamBold
	signUpButton.TextSize = 14
	signUpButton.TextColor3 = PANEL_COLOR
	signUpButton.Selectable = false -- que el botón A del joystick siga siendo solo para saltar
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = signUpButton
	signUpButton.Parent = signUp

	timeLabel = makeLabel(gui, UDim2.fromScale(0.5, 0.01), UDim2.fromScale(0.2, 0.08))
	infoLabel = makeLabel(gui, UDim2.fromScale(0.5, 0.09), UDim2.fromScale(0.3, 0.045))
	bigLabel = makeLabel(gui, UDim2.fromScale(0.5, 0.22), UDim2.fromScale(0.7, 0.18))
	noticeLabel = makeLabel(gui, UDim2.fromScale(0.5, 0.42), UDim2.fromScale(0.5, 0.055))
	noticeLabel.TextColor3 = LOCAL_COLOR

	standings = makePanel(gui)
	standings.Position = UDim2.fromOffset(8, 8)
	for i = 1, MAX_ROWS do
		local row = Instance.new("TextLabel")
		row.BackgroundTransparency = 1
		row.Position = UDim2.fromOffset(10, 4 + (i - 1) * 20)
		row.Size = UDim2.new(1, -20, 0, 20)
		row.Font = Enum.Font.GothamBold
		row.TextSize = 14
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextTruncate = Enum.TextTruncate.AtEnd
		row.Parent = standings
		rows[i] = row
	end

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
end

local function getRacers(): { Racer }
	local list: { Racer } = {}
	for _, player in Players:GetPlayers() do
		local place = player:GetAttribute("RacePlace")
		local tower = player:GetAttribute("RaceTower")
		if typeof(place) == "number" and typeof(tower) == "number" then
			table.insert(list, {
				player = player,
				place = place,
				tower = tower,
				finished = player:GetAttribute("RaceFinished") == true,
			})
		end
	end
	table.sort(list, function(a: Racer, b: Racer)
		return a.place < b.place
	end)
	return list
end

local function countSigned(): number
	local count = 0
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("RaceSigned") == true then
			count += 1
		end
	end
	return count
end

local function updateSignUp(phase: string, secondsLeft: number)
	local mine = localPlayer:GetAttribute("RaceSigned") == true
	local count = countSigned()
	signUp.Visible = localPlayer:GetAttribute("Mode") ~= "race" and count > 0
	if not signUp.Visible then
		return
	end
	if phase == "countdown" then
		signUpText.Text = `Carrera en {math.ceil(secondsLeft)} s · {count} anotados`
	elseif phase == "waiting" then
		local missing = math.max(Config.RaceMinPlayers - count, 1)
		signUpText.Text = `Carrera: falta{if missing == 1 then "" else "n"} {missing} para largar`
	else
		signUpText.Text = `Próxima carrera · {count} anotado{if count == 1 then "" else "s"}`
	end
	signUpButton.Text = if mine then "Bajarme" else "Anotarme"
end

local function updateStandings(racers: { Racer })
	standings.Visible = #racers > 0
	local shown = math.min(#racers, MAX_ROWS)
	standings.Size = UDim2.fromOffset(180, 8 + shown * 20)
	for i, row in rows do
		local racer = racers[i]
		-- Si no entra en la lista, el jugador ocupa la última fila con su puesto real
		if i == MAX_ROWS and #racers > MAX_ROWS then
			for _, other in racers do
				if other.player == localPlayer and other.place > MAX_ROWS then
					racer = other
				end
			end
		end
		row.Visible = racer ~= nil
		if racer then
			local progress = if racer.finished then "META" else tostring(racer.tower)
			row.Text = `{racer.place}º {progress} · {racer.player.DisplayName}`
			row.TextColor3 = if racer.player == localPlayer then LOCAL_COLOR else WHITE
		end
	end
end

local function resultText(racers: { Racer }): string
	local first = racers[1]
	if not first or (first.tower == 0 and #racers > 1) then
		return "No ganó nadie"
	elseif first.player == localPlayer then
		return "¡GANASTE!"
	end
	return `Ganó {first.player.DisplayName}`
end

local function announceWinner()
	local first = getRacers()[1]
	local channels = TextChatService:FindFirstChild("TextChannels")
	local general = channels and channels:FindFirstChild("RBXGeneral")
	if first and first.tower > 0 and general and general:IsA("TextChannel") then
		local how = if first.finished then "llegó primero a la meta" else `llegó más lejos: torre {first.tower}`
		general:DisplaySystemMessage(`{first.player.DisplayName} ganó la carrera ({how})`)
	end
end

function RaceHud.start()
	buildGui()
	local course = workspace:WaitForChild("RaceCourse")
	local signUpRemote = Remotes.get("RaceSignUp")
	signUpButton.Activated:Connect(function()
		signUpRemote:FireServer(localPlayer:GetAttribute("RaceSigned") ~= true)
	end)

	local lastPhase: string? = nil
	local goUntil = 0

	local function update()
		local now = workspace:GetServerTimeNow()
		local phase = course:GetAttribute("Phase") :: string? or "waiting"
		local endsAt = course:GetAttribute("EndsAt")
		local timed = typeof(endsAt) == "number"
		local secondsLeft = if typeof(endsAt) == "number" then math.max(endsAt - now, 0) else 0
		if phase ~= lastPhase then
			if phase == "running" and lastPhase == "hold" then
				goUntil = os.clock() + GO_TIME
			elseif phase == "results" and lastPhase then
				announceWinner()
			end
			lastPhase = phase
		end

		updateSignUp(phase, secondsLeft)

		local racing = localPlayer:GetAttribute("Mode") == "race"
		timeLabel.Visible = racing and phase == "running"
		infoLabel.Visible = racing and (phase == "running" or phase == "results")
		bigLabel.Visible = false
		noticeLabel.Visible = racing and os.clock() < noticeUntil
		if not racing then
			standings.Visible = false
			return
		end

		local racers = getRacers()
		updateStandings(racers)
		local seconds = math.ceil(secondsLeft)
		timeLabel.Text = string.format("%d:%02d", seconds // 60, seconds % 60)
		timeLabel.TextColor3 = if seconds <= 30 then ACCENT else WHITE
		for _, racer in racers do
			if racer.player == localPlayer then
				infoLabel.Text = if racer.finished
					then `Llegaste {racer.place}º de {#racers}`
					else `Torre {racer.tower}/{Config.RaceGoalTower} · {racer.place}º de {#racers}`
			end
		end

		if phase == "hold" then
			bigLabel.Visible = true
			bigLabel.TextColor3 = WHITE
			bigLabel.Text = if timed then tostring(math.max(seconds, 1)) else "Preparados…"
		elseif phase == "results" then
			bigLabel.Visible = true
			bigLabel.Text = resultText(racers)
			bigLabel.TextColor3 = LOCAL_COLOR
		elseif os.clock() < goUntil then
			bigLabel.Visible = true
			bigLabel.Text = "¡YA!"
			bigLabel.TextColor3 = ACCENT
		end
	end

	-- Avisa cuando llega a un punto de control y, después de caer, desde cuál sigue
	local lastTower = 0
	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) ~= "table" or typeof(data.tower) ~= "number" then
			return
		end
		local tower = data.tower
		local previous = lastTower
		lastTower = tower
		if localPlayer:GetAttribute("Mode") ~= "race" or tower >= Config.RaceGoalTower then
			return
		end
		local every = Config.RaceCheckpointEvery
		if tower < previous and tower > 0 then
			noticeLabel.Text = `Seguís desde la torre {tower}`
		elseif tower // every > previous // every then
			noticeLabel.Text = `Punto de control: torre {tower - tower % every}`
		else
			return
		end
		noticeUntil = os.clock() + CHECKPOINT_TIME
	end)

	while true do
		update()
		task.wait(UPDATE_INTERVAL)
	end
end

return RaceHud
