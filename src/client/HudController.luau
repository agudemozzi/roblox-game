--!strict
-- Interfaz: puntos, torre y récord, cartel de bonus por saltos múltiples, cartel al perder y
-- avisos en el chat cuando alguien hace un salto grande.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HudController = {}

local FONT = Enum.Font.GothamBlack

-- Nombre y color del cartel según cuántas torres avanzó en un salto
local BONUS_LEVELS: { [number]: { name: string, color: Color3 } } = {
	[2] = { name = "¡DOBLE!", color = Color3.fromRGB(90, 220, 255) },
	[3] = { name = "¡TRIPLE!", color = Color3.fromRGB(120, 255, 120) },
	[4] = { name = "¡CUÁDRUPLE!", color = Color3.fromRGB(255, 200, 60) },
	[5] = { name = "¡QUÍNTUPLE!", color = Color3.fromRGB(255, 90, 200) },
}

local scoreLabel: TextLabel
local scoreScale: UIScale
local infoLabel: TextLabel
local bonusLabel: TextLabel
local bonusScale: UIScale
local resultFrame: Frame
local resultTitle: TextLabel
local resultSubtitle: TextLabel
local resultToken = 0
local bonusToken = 0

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
	scoreScale = Instance.new("UIScale")
	scoreScale.Parent = scoreLabel

	infoLabel = makeLabel("Info", gui)
	infoLabel.AnchorPoint = Vector2.new(0.5, 0)
	infoLabel.Position = UDim2.fromScale(0.5, 0.11)
	infoLabel.Size = UDim2.fromScale(0.3, 0.04)
	infoLabel.TextTransparency = 0.2
	infoLabel.Font = Enum.Font.GothamBold
	infoLabel.Text = "Torre 0 · Récord 0"

	bonusLabel = makeLabel("Bonus", gui)
	bonusLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	bonusLabel.Position = UDim2.fromScale(0.5, 0.3)
	bonusLabel.Size = UDim2.fromScale(0.6, 0.14)
	bonusLabel.TextStrokeTransparency = 0
	bonusLabel.Visible = false
	bonusScale = Instance.new("UIScale")
	bonusScale.Parent = bonusLabel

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

local function readNumber(data: { [any]: any }, key: string): number
	local value = data[key]
	return if typeof(value) == "number" then value else 0
end

local function setScore(score: number, tower: number, best: number)
	scoreLabel.Text = tostring(score)
	infoLabel.Text = `Torre {tower} · Récord {best}`
end

local function popScore()
	scoreScale.Scale = 1.35
	TweenService:Create(scoreScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		:Play()
end

local function playSound(soundId: string?, volume: number)
	if not soundId or soundId == "" then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume
	sound.Parent = SoundService
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

local function showBonus(advanced: number, gained: number)
	local level = BONUS_LEVELS[math.min(advanced, 5)]
	if not level then
		return
	end
	bonusToken += 1
	local token = bonusToken

	bonusLabel.Text = if gained > 0 then `{level.name} +{gained}` else level.name -- en la carrera no hay puntos
	bonusLabel.TextColor3 = level.color
	bonusLabel.TextTransparency = 0
	bonusLabel.TextStrokeTransparency = 0
	bonusLabel.Rotation = math.random(-6, 6)
	bonusLabel.Visible = true
	bonusScale.Scale = 0.3
	TweenService:Create(bonusScale, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		:Play()
	playSound(Config.BonusSoundIds[math.min(advanced, 5)], 0.7)

	task.delay(1.2, function()
		if token ~= bonusToken then
			return
		end
		local fade = TweenInfo.new(0.35)
		TweenService:Create(bonusLabel, fade, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		task.delay(0.35, function()
			if token == bonusToken then
				bonusLabel.Visible = false
			end
		end)
	end)
end

local function showResult(score: number, tower: number, isNewBest: boolean)
	resultToken += 1
	local token = resultToken
	local points = if score == 1 then "1 punto" else `{score} puntos`
	resultTitle.Text = `Perdiste: {points}`
	resultSubtitle.Text = if isNewBest then `¡Nuevo récord! (torre {tower})` else `Llegaste a la torre {tower}`
	resultFrame.Visible = true
	task.delay(math.max(Config.RespawnTime - 0.1, 0.5), function()
		if token == resultToken then
			resultFrame.Visible = false
		end
	end)
end

local function announce(name: string, advanced: number, gained: number)
	local level = BONUS_LEVELS[math.min(advanced, 5)]
	local label = if level then level.name else `{advanced} torres`
	local channels = TextChatService:FindFirstChild("TextChannels")
	local general = channels and channels:FindFirstChild("RBXGeneral")
	if general and general:IsA("TextChannel") then
		general:DisplaySystemMessage(`{name} hizo un {label} +{gained}`)
	end
end

function HudController.start()
	buildGui()

	-- El puntaje es solo del Clásico (la carrera tiene su propia interfaz: RaceHud)
	local function onModeChanged()
		local playing = Players.LocalPlayer:GetAttribute("Mode") == "classic"
		scoreLabel.Visible = playing
		infoLabel.Visible = playing
	end
	Players.LocalPlayer:GetAttributeChangedSignal("Mode"):Connect(onModeChanged)
	onModeChanged()

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) ~= "table" then
			return
		end
		setScore(readNumber(data, "score"), readNumber(data, "tower"), readNumber(data, "best"))
		local advanced = readNumber(data, "advanced")
		if advanced >= 1 then
			popScore()
		end
		if advanced >= 2 then
			showBonus(advanced, readNumber(data, "gained"))
		end
	end)

	Remotes.get("RunEnded").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) ~= "table" then
			return
		end
		showResult(readNumber(data, "score"), readNumber(data, "tower"), data.isNewBest == true)
		setScore(0, 0, readNumber(data, "best"))
	end)

	Remotes.get("Announce").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" and typeof(data.name) == "string" then
			announce(data.name, readNumber(data, "advanced"), readNumber(data, "gained"))
		end
	end)
end

return HudController
