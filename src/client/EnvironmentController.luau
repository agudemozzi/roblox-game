--!strict
-- El cielo cambia a medida que el jugador avanza: día, atardecer, anochecer, estratósfera y espacio.
-- Se calcula en cada cliente con SU torre: dos jugadores en el mismo servidor ven cielos distintos.
-- (Los cambios a Lighting hechos desde el cliente no se replican.)

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CloudController = require(script.Parent.CloudController)

type Keyframe = {
	tower: number,
	name: string,
	clock: number,
	brightness: number,
	ambient: Color3,
	outdoor: Color3,
	density: number,
	atmosphereColor: Color3,
	decay: Color3,
	haze: number,
	glare: number,
	stars: number,
	tint: Color3,
	cloudColor: Color3,
	cloudVisibility: number,
	cloudGlow: number,
}

local KEYFRAMES: { Keyframe } = {
	{
		tower = 0,
		name = "DÍA",
		clock = 14,
		brightness = 3,
		ambient = Color3.fromRGB(90, 90, 100),
		outdoor = Color3.fromRGB(140, 140, 150),
		density = 0.3,
		atmosphereColor = Color3.fromRGB(199, 220, 255),
		decay = Color3.fromRGB(106, 112, 125),
		haze = 1,
		glare = 0,
		stars = 0,
		tint = Color3.fromRGB(255, 255, 255),
		cloudColor = Color3.fromRGB(255, 255, 255),
		cloudVisibility = 1,
		cloudGlow = 0,
	},
	{
		tower = 25,
		name = "ATARDECER",
		clock = 17.6,
		brightness = 2.5,
		ambient = Color3.fromRGB(110, 80, 70),
		outdoor = Color3.fromRGB(170, 120, 100),
		density = 0.35,
		atmosphereColor = Color3.fromRGB(255, 170, 120),
		decay = Color3.fromRGB(180, 90, 90),
		haze = 2,
		glare = 0.6,
		stars = 0,
		tint = Color3.fromRGB(255, 235, 220),
		cloudColor = Color3.fromRGB(255, 205, 170),
		cloudVisibility = 1,
		cloudGlow = 0.05,
	},
	{
		tower = 50,
		name = "ANOCHECER",
		clock = 18.9,
		brightness = 1.5,
		ambient = Color3.fromRGB(80, 70, 110),
		outdoor = Color3.fromRGB(120, 110, 160),
		density = 0.3,
		atmosphereColor = Color3.fromRGB(150, 110, 190),
		decay = Color3.fromRGB(70, 50, 110),
		haze = 1.2,
		glare = 0.2,
		stars = 2000,
		tint = Color3.fromRGB(230, 225, 255),
		cloudColor = Color3.fromRGB(190, 165, 225),
		cloudVisibility = 0.85,
		cloudGlow = 0.15,
	},
	{
		tower = 75,
		name = "ESTRATÓSFERA",
		clock = 21,
		brightness = 1,
		ambient = Color3.fromRGB(70, 80, 120),
		outdoor = Color3.fromRGB(110, 120, 170),
		density = 0.15,
		atmosphereColor = Color3.fromRGB(40, 50, 100),
		decay = Color3.fromRGB(20, 25, 60),
		haze = 0.3,
		glare = 0,
		stars = 4000,
		tint = Color3.fromRGB(215, 225, 255),
		cloudColor = Color3.fromRGB(70, 85, 140),
		cloudVisibility = 0.5,
		cloudGlow = 0.25,
	},
	{
		tower = 100,
		name = "ESPACIO",
		clock = 24, -- medianoche (se usa 24 para interpolar sin saltar a 0)
		brightness = 1.5,
		ambient = Color3.fromRGB(90, 90, 110),
		outdoor = Color3.fromRGB(130, 130, 150),
		density = 0,
		atmosphereColor = Color3.fromRGB(0, 0, 0),
		decay = Color3.fromRGB(0, 0, 0),
		haze = 0,
		glare = 0,
		stars = 5000,
		tint = Color3.fromRGB(255, 255, 255),
		cloudColor = Color3.fromRGB(30, 60, 140),
		cloudVisibility = 0.12,
		cloudGlow = 0,
	},
}

local EnvironmentController = {}

local targetTower = 0
local shownTower = 0 -- avanza suave hacia targetTower
local lastZone = 1
local override: number? = nil -- durante la caída, FallController decide qué cielo se ve

local atmosphere: Atmosphere
local sky: Sky
local colorCorrection: ColorCorrectionEffect
local zoneLabel: TextLabel
local zoneToken = 0

local function findOrCreate<T>(className: string): T
	local existing = Lighting:FindFirstChildOfClass(className)
	if existing then
		return existing :: any
	end
	local created = Instance.new(className :: any)
	created.Parent = Lighting
	return created :: any
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Índice de la zona en la que está una torre
local function zoneOf(tower: number): number
	local zone = 1
	for i, keyframe in KEYFRAMES do
		if tower >= keyframe.tower then
			zone = i
		end
	end
	return zone
end

local function apply(tower: number)
	local zone = zoneOf(tower)
	local from = KEYFRAMES[zone]
	local to = KEYFRAMES[math.min(zone + 1, #KEYFRAMES)]
	local t = if to == from then 0 else math.clamp((tower - from.tower) / (to.tower - from.tower), 0, 1)

	Lighting.ClockTime = lerp(from.clock, to.clock, t) % 24
	Lighting.Brightness = lerp(from.brightness, to.brightness, t)
	Lighting.Ambient = from.ambient:Lerp(to.ambient, t)
	Lighting.OutdoorAmbient = from.outdoor:Lerp(to.outdoor, t)
	atmosphere.Density = lerp(from.density, to.density, t)
	atmosphere.Color = from.atmosphereColor:Lerp(to.atmosphereColor, t)
	atmosphere.Decay = from.decay:Lerp(to.decay, t)
	atmosphere.Haze = lerp(from.haze, to.haze, t)
	atmosphere.Glare = lerp(from.glare, to.glare, t)
	sky.StarCount = math.floor(lerp(from.stars, to.stars, t))
	colorCorrection.TintColor = from.tint:Lerp(to.tint, t)
	CloudController.setLook(
		from.cloudColor:Lerp(to.cloudColor, t),
		lerp(from.cloudVisibility, to.cloudVisibility, t),
		lerp(from.cloudGlow, to.cloudGlow, t)
	)
end

local function showZone(name: string)
	zoneToken += 1
	local token = zoneToken
	zoneLabel.Text = name
	zoneLabel.TextTransparency = 1
	zoneLabel.TextStrokeTransparency = 1
	zoneLabel.Visible = true
	TweenService:Create(zoneLabel, TweenInfo.new(0.6), { TextTransparency = 0, TextStrokeTransparency = 0.5 }):Play()
	task.delay(2.2, function()
		if token ~= zoneToken then
			return
		end
		TweenService:Create(zoneLabel, TweenInfo.new(0.8), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
end

local function setTarget(tower: number)
	targetTower = tower
	local zone = zoneOf(tower)
	if zone > lastZone then
		showZone(KEYFRAMES[zone].name)
	end
	lastZone = zone
end

-- Cielo que se está mostrando, medido en torres (puede tener decimales)
function EnvironmentController.getShownTower(): number
	return shownTower
end

-- La usa FallController: muestra el cielo de esa "torre" sin suavizado (nil = volver a lo normal)
function EnvironmentController.setOverride(tower: number?)
	override = tower
	if tower then
		shownTower = tower
		apply(tower)
	end
end

function EnvironmentController.start()
	atmosphere = findOrCreate("Atmosphere")
	sky = findOrCreate("Sky")
	colorCorrection = findOrCreate("ColorCorrectionEffect")
	sky.CelestialBodiesShown = true

	local gui = Instance.new("ScreenGui")
	gui.Name = "Zone"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	zoneLabel = Instance.new("TextLabel")
	zoneLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	zoneLabel.Position = UDim2.fromScale(0.5, 0.18)
	zoneLabel.Size = UDim2.fromScale(0.5, 0.07)
	zoneLabel.BackgroundTransparency = 1
	zoneLabel.Font = Enum.Font.GothamBlack
	zoneLabel.TextColor3 = Color3.new(1, 1, 1)
	zoneLabel.TextScaled = true
	zoneLabel.Visible = false
	zoneLabel.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	apply(0)

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" and typeof(data.tower) == "number" then
			setTarget(data.tower)
		end
	end)
	Remotes.get("RunEnded").OnClientEvent:Connect(function()
		setTarget(0)
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if override or math.abs(shownTower - targetTower) < 0.01 then
			return
		end
		-- Hacia adelante cambia de a poco; al perder vuelve rápido al día
		local rate = if targetTower > shownTower then 1.2 else 3
		shownTower += (targetTower - shownTower) * math.min(1, dt * rate)
		apply(shownTower)
	end)
end

return EnvironmentController
