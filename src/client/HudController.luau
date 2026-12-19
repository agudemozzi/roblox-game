--!strict
-- Interfaz: puntaje, récord de la sesión, cartel al perder y resaltado de la torre siguiente.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HudController = {}

local FONT = Enum.Font.GothamBold

local scoreLabel: TextLabel
local bestLabel: TextLabel
local resultFrame: Frame
local resultTitle: TextLabel
local resultSubtitle: TextLabel
local highlight: Highlight
local targetIndex = 0
local resultToken = 0

local function makeLabel(name: string, parent: Instance): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Font = FONT
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.4
	label.TextScaled = true
	label.Parent = parent
	return label
end

local function buildGui()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Hud"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

	scoreLabel = makeLabel("Score", gui)
	scoreLabel.AnchorPoint = Vector2.new(0.5, 0)
	scoreLabel.Position = UDim2.fromScale(0.5, 0.02)
	scoreLabel.Size = UDim2.fromScale(0.2, 0.09)
	scoreLabel.Text = "0"

	bestLabel = makeLabel("Best", gui)
	bestLabel.AnchorPoint = Vector2.new(0.5, 0)
	bestLabel.Position = UDim2.fromScale(0.5, 0.11)
	bestLabel.Size = UDim2.fromScale(0.2, 0.04)
	bestLabel.TextTransparency = 0.2
	bestLabel.Text = "Récord: 0"

	resultFrame = Instance.new("Frame")
	resultFrame.Name = "Result"
	resultFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	resultFrame.Position = UDim2.fromScale(0.5, 0.4)
	resultFrame.Size = UDim2.fromScale(0.5, 0.2)
	resultFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
	resultFrame.BackgroundTransparency = 0.25
	resultFrame.BorderSizePixel = 0
	resultFrame.Visible = false
	resultFrame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = resultFrame

	resultTitle = makeLabel("Title", resultFrame)
	resultTitle.Position = UDim2.fromScale(0.05, 0.1)
	resultTitle.Size = UDim2.fromScale(0.9, 0.5)

	resultSubtitle = makeLabel("Subtitle", resultFrame)
	resultSubtitle.Position = UDim2.fromScale(0.05, 0.65)
	resultSubtitle.Size = UDim2.fromScale(0.9, 0.25)
	resultSubtitle.TextColor3 = Color3.fromRGB(255, 220, 90)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function buildHighlight()
	highlight = Instance.new("Highlight")
	highlight.Name = "NextTower"
	highlight.FillColor = Color3.fromRGB(255, 235, 90)
	highlight.FillTransparency = 0.55
	highlight.OutlineColor = Color3.new(1, 1, 1)
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
end

-- Resalta la tapa de la torre `index` (solo en la pantalla de este jugador)
local function highlightTower(index: number)
	targetIndex = index
	task.spawn(function()
		local course = workspace:WaitForChild("Course", 5)
		if not course then
			return
		end
		local cap = course:WaitForChild(`Tower{index}`, 5)
		if cap and targetIndex == index then
			highlight.Adornee = cap
			highlight.Parent = workspace
		end
	end)
end

local function setScore(score: number, best: number)
	scoreLabel.Text = tostring(score)
	bestLabel.Text = `Récord: {best}`
	highlightTower(score + 1)
end

local function readNumber(data: { [any]: any }, key: string): number
	local value = data[key]
	return if typeof(value) == "number" then value else 0
end

local function showResult(score: number, isNewBest: boolean)
	resultToken += 1
	local token = resultToken
	resultTitle.Text = if score == 1 then "Perdiste: 1 torre" else `Perdiste: {score} torres`
	resultSubtitle.Text = if isNewBest then "¡Nuevo récord!" else ""
	resultFrame.Visible = true
	task.delay(math.max(Config.RespawnTime - 0.1, 0.5), function()
		if token == resultToken then
			resultFrame.Visible = false
		end
	end)
end

function HudController.start()
	buildGui()
	buildHighlight()
	highlightTower(1)

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" then
			setScore(readNumber(data, "score"), readNumber(data, "best"))
		end
	end)

	Remotes.get("RunEnded").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" then
			local score = readNumber(data, "score")
			showResult(score, data.isNewBest == true)
			setScore(0, readNumber(data, "best"))
		end
	end)
end

return HudController
