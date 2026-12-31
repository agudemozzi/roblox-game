--!strict
-- Tabla de puntajes, arriba a la derecha. Reemplaza a la lista de jugadores de Roblox, que se puede
-- cerrar y no deja a la vista cómo volver a abrirla. Esta arranca abierta y tiene un botón que nunca
-- desaparece para ocultarla y volver a mostrarla (en PC también con Tab).
-- Los números salen de "leaderstats", que mantiene el servidor (RunTracker).

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local ScoreboardController = {}

local WIDTH = 270
local ROW_HEIGHT = 26
local BUTTON_HEIGHT = 28
local GAP = 4
local MARGIN = 8
local MAX_HEIGHT = 0.4 -- fracción de la pantalla que puede ocupar la lista; si no entra, se desplaza
local SMALL_SCREEN = 500 -- pantallas más bajas que esto (celulares) usan la tabla achicada
local SMALL_SCALE = 0.75

local HEADER_COLOR = Color3.fromRGB(190, 195, 210)
local TEXT_COLOR = Color3.new(1, 1, 1)
local LOCAL_COLOR = Color3.fromRGB(255, 220, 90) -- la fila propia
local PANEL_COLOR = Color3.fromRGB(20, 20, 24)

type Row = { frame: Frame, name: TextLabel, points: TextLabel, best: TextLabel }
type Entry = { player: Player, points: number, best: number }

local localPlayer = Players.LocalPlayer
local rows: { [Player]: Row } = {}
local panel: Frame
local list: ScrollingFrame
local toolbar: Frame
local button: TextButton
local scale: UIScale
local refreshQueued = false

local function makeText(parent: Instance, x: number, width: number, align: Enum.TextXAlignment): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(x, 0)
	label.Size = UDim2.fromScale(width, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 15
	label.TextColor3 = TEXT_COLOR
	label.TextXAlignment = align
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = parent
	return label
end

local function makeRow(parent: Instance): Row
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	local row = {
		frame = frame,
		name = makeText(frame, 0.04, 0.46, Enum.TextXAlignment.Left),
		points = makeText(frame, 0.5, 0.22, Enum.TextXAlignment.Right),
		best = makeText(frame, 0.73, 0.23, Enum.TextXAlignment.Right),
	}
	frame.Parent = parent
	return row
end

local function addCorner(parent: Instance)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = parent
end

local function readStat(player: Player, name: string): number
	local stats = player:FindFirstChild("leaderstats")
	local value = stats and stats:FindFirstChild(name)
	return if value and value:IsA("IntValue") then value.Value else 0
end

local function updateSize()
	local camera = workspace.CurrentCamera
	local screenHeight = if camera then camera.ViewportSize.Y else 720
	scale.Scale = if screenHeight < SMALL_SCREEN then SMALL_SCALE else 1
	local maxHeight = screenHeight * MAX_HEIGHT / scale.Scale
	local listHeight = math.min(#Players:GetPlayers() * ROW_HEIGHT, maxHeight)
	list.Size = UDim2.new(1, 0, 0, listHeight)
	panel.Size = UDim2.new(1, 0, 0, ROW_HEIGHT + listHeight)
end

local function refresh()
	local present: { [Player]: boolean } = {}
	local entries: { Entry } = {}
	for _, player in Players:GetPlayers() do
		present[player] = true
		table.insert(entries, {
			player = player,
			points = readStat(player, "Puntos"),
			best = readStat(player, "Récord"),
		})
	end
	for player, row in rows do
		if not present[player] then
			row.frame:Destroy()
			rows[player] = nil
		end
	end

	-- Primero el que más puntos tiene en esta partida; si empatan, el de mejor récord
	table.sort(entries, function(a: Entry, b: Entry)
		if a.points ~= b.points then
			return a.points > b.points
		elseif a.best ~= b.best then
			return a.best > b.best
		end
		return a.player.Name < b.player.Name
	end)
	for position, entry in entries do
		local row = rows[entry.player]
		if not row then
			row = makeRow(list)
			rows[entry.player] = row
			local color = if entry.player == localPlayer then LOCAL_COLOR else TEXT_COLOR
			row.name.TextColor3 = color
			row.points.TextColor3 = color
			row.best.TextColor3 = color
		end
		row.frame.LayoutOrder = position
		row.name.Text = entry.player.DisplayName
		row.points.Text = tostring(entry.points)
		row.best.Text = tostring(entry.best)
	end
	updateSize()
end

-- Varios cambios en el mismo instante (puntos y récord) se dibujan una sola vez
local function queueRefresh()
	if refreshQueued then
		return
	end
	refreshQueued = true
	task.defer(function()
		refreshQueued = false
		refresh()
	end)
end

local function watchPlayer(player: Player)
	local function watchValue(instance: Instance)
		local parent = instance.Parent
		if instance:IsA("IntValue") and parent and parent.Name == "leaderstats" then
			instance.Changed:Connect(queueRefresh)
			queueRefresh()
		end
	end
	player.DescendantAdded:Connect(watchValue)
	for _, descendant in player:GetDescendants() do
		watchValue(descendant)
	end
	queueRefresh()
end

local function setOpen(open: boolean)
	panel.Visible = open
	button.Text = if open then "Ocultar tabla" else "Ver puntajes"
end

local function makeButton(name: string, text: string, width: number): TextButton
	local newButton = Instance.new("TextButton")
	newButton.Name = name
	newButton.Size = UDim2.fromOffset(width, BUTTON_HEIGHT)
	newButton.BackgroundColor3 = PANEL_COLOR
	newButton.BackgroundTransparency = 0.25
	newButton.BorderSizePixel = 0
	newButton.Font = Enum.Font.GothamBold
	newButton.TextSize = 14
	newButton.TextColor3 = TEXT_COLOR
	newButton.Text = text
	newButton.Selectable = false -- que el botón A del joystick siga siendo solo para saltar
	addCorner(newButton)
	newButton.Parent = toolbar
	return newButton
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Scoreboard"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- debajo de la barra de Roblox

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.new(1, -MARGIN, 0, MARGIN)
	root.Size = UDim2.fromOffset(WIDTH, BUTTON_HEIGHT)
	root.BackgroundTransparency = 1
	root.Parent = gui
	scale = Instance.new("UIScale")
	scale.Parent = root

	-- Fila de botones, pegada a la derecha. Los que se agregan después quedan a la izquierda.
	toolbar = Instance.new("Frame")
	toolbar.Name = "Toolbar"
	toolbar.Size = UDim2.fromScale(1, 1)
	toolbar.BackgroundTransparency = 1
	toolbar.Parent = root
	local toolbarLayout = Instance.new("UIListLayout")
	toolbarLayout.FillDirection = Enum.FillDirection.Horizontal
	toolbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	toolbarLayout.SortOrder = Enum.SortOrder.LayoutOrder
	toolbarLayout.Padding = UDim.new(0, GAP)
	toolbarLayout.Parent = toolbar

	button = makeButton("Toggle", "", 120)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Position = UDim2.fromOffset(0, BUTTON_HEIGHT + GAP)
	panel.BackgroundColor3 = PANEL_COLOR
	panel.BackgroundTransparency = 0.35
	panel.BorderSizePixel = 0
	panel.Parent = root
	addCorner(panel)

	local header = makeRow(panel)
	header.name.Text = "Jugador"
	header.points.Text = "Puntos"
	header.best.Text = "Récord"
	for _, label in { header.name, header.points, header.best } do
		label.TextColor3 = HEADER_COLOR
		label.TextSize = 13
	end

	list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.fromOffset(0, ROW_HEIGHT)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Selectable = false
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateSize)
end

-- Agrega un botón a la izquierda del de la tabla
function ScoreboardController.addButton(name: string, text: string, width: number, onPressed: () -> ()): TextButton
	local newButton = makeButton(name, text, width)
	newButton.LayoutOrder = -1
	newButton.Activated:Connect(function()
		onPressed()
	end)
	return newButton
end

function ScoreboardController.start()
	buildGui()
	setOpen(true)
	refresh()

	local function toggle()
		setOpen(not panel.Visible)
	end
	button.Activated:Connect(toggle)

	-- En la carrera nadie suma puntos y las posiciones tienen su propia lista (RaceHud): la tabla se guarda
	-- sola, así no tapa el tiempo, y al salir vuelve a como estaba. El botón la sigue abriendo.
	local openBeforeRace = true
	local wasRacing = false
	localPlayer:GetAttributeChangedSignal("Mode"):Connect(function()
		local racing = localPlayer:GetAttribute("Mode") == "race"
		if racing and not wasRacing then
			openBeforeRace = panel.Visible
			setOpen(false)
		elseif wasRacing and not racing then
			setOpen(openBeforeRace)
		end
		wasRacing = racing
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.KeyCode == Enum.KeyCode.Tab and not processed then
			toggle()
		end
	end)

	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(function()
		-- Se espera un instante: durante el evento, el jugador todavía puede figurar en la lista
		task.delay(0.1, queueRefresh)
	end)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end

	-- Recién ahora se saca la de Roblox: si algo de arriba falla, queda la original
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end

return ScoreboardController
