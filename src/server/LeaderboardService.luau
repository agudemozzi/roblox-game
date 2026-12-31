--!strict
-- Cartel del lobby con los que llegaron más alto en el Clásico, entre los jugadores de todos los servidores.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserService = game:GetService("UserService")

local Config = require(ReplicatedStorage.Shared.Config)
local DataService = require(script.Parent.DataService)

local LeaderboardService = {}

local ROWS = 10
local REFRESH_INTERVAL = 60 -- segundos
local WIDTH = 13
local HEIGHT = 10
local FRAME = 0.8 -- grosor del marco de piedra
local LEGS = 1 -- altura del cartel sobre el piso
local PODIUM: { Color3 } = {
	Color3.fromRGB(255, 215, 90),
	Color3.fromRGB(215, 222, 232),
	Color3.fromRGB(225, 155, 100),
}

type Row = { name: TextLabel, tower: TextLabel }

local rows: { Row } = {}
local message: TextLabel
local names: { [number]: string } = {}

local function makeText(parent: Instance, position: UDim2, size: UDim2, align: Enum.TextXAlignment): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextXAlignment = align
	label.Text = ""
	label.Parent = parent
	return label
end

local function makePart(parent: Instance, name: string, size: Vector3, frame: CFrame, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Material = Enum.Material.Slate
	part.Color = color
	part.Size = size
	part.CFrame = frame
	part.Parent = parent
	return part
end

local function build()
	local model = Instance.new("Model")
	model.Name = "CartelRecords"
	-- Apoyado en el piso, mirando al centro del lobby
	local center = Vector3.new(0, Config.TowerTopY, -Config.LobbyDistance)
	local base = CFrame.lookAt(center + Config.LobbyBoardOffset, center)
	local stone = Color3.fromRGB(128, 122, 112)
	local middle = LEGS + HEIGHT / 2

	local board = makePart(
		model,
		"Tablero",
		Vector3.new(WIDTH, HEIGHT, 0.5),
		base * CFrame.new(0, middle, 0),
		Color3.fromRGB(38, 38, 46)
	)
	for _, side in { -1, 1 } do
		local x = side * (WIDTH + FRAME) / 2
		makePart(
			model,
			"Marco",
			Vector3.new(FRAME, HEIGHT + LEGS, 1),
			base * CFrame.new(x, (HEIGHT + LEGS) / 2, 0),
			stone
		)
	end
	makePart(
		model,
		"Marco",
		Vector3.new(WIDTH + FRAME * 2 + 0.6, FRAME, 1.3),
		base * CFrame.new(0, LEGS + HEIGHT + FRAME / 2, 0),
		stone
	)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Ranking"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0.3

	local title = makeText(gui, UDim2.fromScale(0.05, 0.03), UDim2.fromScale(0.9, 0.1), Enum.TextXAlignment.Center)
	title.Font = Enum.Font.GothamBlack
	title.TextColor3 = Color3.fromRGB(255, 220, 90)
	title.Text = "LOS QUE LLEGARON MÁS ALTO"

	message = makeText(gui, UDim2.fromScale(0.1, 0.4), UDim2.fromScale(0.8, 0.16), Enum.TextXAlignment.Center)
	message.TextWrapped = true
	message.Text = "Cargando..."

	for position = 1, ROWS do
		local y = 0.17 + (position - 1) * 0.08
		local size = 0.058
		local row = {
			name = makeText(gui, UDim2.fromScale(0.05, y), UDim2.fromScale(0.62, size), Enum.TextXAlignment.Left),
			tower = makeText(gui, UDim2.fromScale(0.68, y), UDim2.fromScale(0.27, size), Enum.TextXAlignment.Right),
		}
		local color = PODIUM[position]
		if color then
			row.name.TextColor3 = color
			row.tower.TextColor3 = color
		end
		rows[position] = row
	end
	gui.Parent = board

	model.Parent = workspace:WaitForChild("Lobby")
end

-- Averigua los nombres que falten. Si falla, se vuelve a intentar en la próxima actualización.
local function loadNames(userIds: { number })
	local missing = {}
	for _, userId in userIds do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			names[userId] = player.DisplayName
		elseif not names[userId] then
			table.insert(missing, userId)
		end
	end
	if #missing == 0 then
		return
	end
	local ok, err = pcall(function()
		for _, info in UserService:GetUserInfosByUserIdsAsync(missing) do
			names[info.Id] = info.DisplayName
		end
	end)
	if not ok then
		warn(`[Ranking] no se pudieron leer los nombres: {err}`)
	end
end

local function refresh()
	local top = DataService.getTop(ROWS)
	if not top then
		-- Si ya había algo en el cartel, queda lo último que se pudo leer
		if message.Visible then
			message.Text = "El ranking no está disponible por ahora"
		end
		return
	end
	local userIds = {}
	for _, entry in top do
		table.insert(userIds, entry.userId)
	end
	loadNames(userIds)

	message.Visible = #top == 0
	message.Text = "Todavía no hay récords. ¡Podés ser el primero!"
	for position, row in rows do
		local entry = top[position]
		row.name.Text = if entry then `{position}. {names[entry.userId] or "Jugador"}` else ""
		row.tower.Text = if entry then `Torre {entry.tower}` else ""
	end
end

function LeaderboardService.start()
	build()
	task.spawn(function()
		while true do
			refresh()
			task.wait(REFRESH_INTERVAL)
		end
	end)
end

return LeaderboardService
