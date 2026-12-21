--!strict
-- Efecto de caída al perder.
--
-- Cuando el jugador queda FallLostDepth studs por debajo de su torre sin tocar nada, ya no hay vuelta
-- atrás: arranca la caída. Cuanto más alto estaba, más larga es (Fall.luau). Mientras cae:
-- * la velocidad de caída tiene un tope, así dura varios segundos y no se ve como un tirón;
-- * el cielo baja de zona en zona (espacio, estratósfera, anochecer, atardecer, día);
-- * el mar de nubes se acerca desde abajo y al final se lo atraviesa;
-- * se abre el campo visual y pasan líneas de viento hacia arriba;
-- * al entrar en las nubes la pantalla se pone blanca, y se aclara cuando reaparece en la torre 0.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Fall = require(ReplicatedStorage.Shared.Fall)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Cinematics = require(script.Parent.Cinematics)
local CloudController = require(script.Parent.CloudController)
local EnvironmentController = require(script.Parent.EnvironmentController)

local FallController = {}

local LONG_FALL_DEPTH = 40 -- desde esta profundidad extra se activan cielo, nubes y viento
local SKY_DONE_AT = 0.75 -- a esta altura de la caída (0 a 1) el cielo ya es de día
local CLOUDS_APPROACH_AT = 0.55 -- desde acá las nubes se acercan hasta atravesarlas
local CLOUDS_END_OFFSET = -10 -- al final de la caída, el jugador queda esto por debajo del centro de las nubes

type FallState = {
	startY: number,
	killY: number,
	long: boolean,
	strength: number, -- 0 a 1: qué tan alta es la caída (escala el campo visual y el viento)
	startSky: number,
	cloudGap: number, -- distancia inicial entre el jugador y las nubes
	baseFov: number,
	flashed: boolean,
	progress: number, -- 0 a 1: cuánto de la caída ya pasó
}

local localPlayer = Players.LocalPlayer
local currentTower = 0
local falling: FallState? = nil
local flash: Frame
local windPart: Part
local wind: ParticleEmitter

local function towerTopY(index: number): number?
	local course = workspace:FindFirstChild("Course")
	local cap = course and course:FindFirstChild(`Tower{index}`)
	local topY = cap and cap:GetAttribute("TopY")
	return if typeof(topY) == "number" then topY else nil
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function showFlash()
	TweenService:Create(flash, TweenInfo.new(0.2), { BackgroundTransparency = 0.05 }):Play()
end

local function hideFlash()
	TweenService:Create(flash, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
end

local function stopFalling()
	local state = falling
	falling = nil
	wind.Enabled = false
	CloudController.setOverrideY(nil)
	EnvironmentController.setOverride(nil)
	local camera = workspace.CurrentCamera
	if state and camera then
		TweenService:Create(camera, TweenInfo.new(0.5), { FieldOfView = state.baseFov }):Play()
	end
end

local function startFalling(root: BasePart, humanoid: Humanoid, topY: number)
	-- Ya perdió: el input deja de mover y girar al personaje (al reaparecer se crea uno nuevo)
	humanoid.WalkSpeed = 0
	humanoid.AutoRotate = false
	local extra = Fall.extraDepth(currentTower)
	local camera = workspace.CurrentCamera
	falling = {
		startY = root.Position.Y,
		killY = Fall.killY(topY, currentTower),
		long = extra >= LONG_FALL_DEPTH,
		strength = math.clamp(extra / Fall.maxExtraDepth(), 0, 1),
		startSky = EnvironmentController.getShownTower(),
		cloudGap = root.Position.Y - CloudController.getY(),
		baseFov = if camera then camera.FieldOfView else 70,
		flashed = false,
		progress = 0,
	}
	local state = falling :: FallState
	if state.long and currentTower >= Config.FloatingFromTower then
		-- Desde el espacio: cinemática de reentrada (fuego delante del casco)
		Cinematics.playReentry(function(): number
			if falling ~= state then
				return 1
			end
			return state.progress
		end)
	end
end

local function update(dt: number)
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return
	end

	local state = falling
	if not state then
		local topY = towerTopY(currentTower)
		if topY and humanoid.FloorMaterial == Enum.Material.Air and root.Position.Y < topY - Config.FallLostDepth then
			startFalling(root, humanoid, topY)
			state = falling
		end
		if not state then
			return
		end
	end

	-- Raro, pero posible: cayó sobre una torre vieja más baja. No perdió: se cancela la caída.
	if humanoid.FloorMaterial ~= Enum.Material.Air then
		stopFalling()
		hideFlash()
		humanoid.WalkSpeed = Config.WalkSpeed
		humanoid.AutoRotate = true
		return
	end

	-- Tope de velocidad de caída y se va frenando el avance horizontal (cae casi derecho)
	local velocity = root.AssemblyLinearVelocity
	local keep = 1 - math.min(1, dt * 1.5)
	root.AssemblyLinearVelocity =
		Vector3.new(velocity.X * keep, math.max(velocity.Y, -Config.FallTerminalSpeed), velocity.Z * keep)

	local y = root.Position.Y
	local progress = math.clamp((state.startY - y) / math.max(state.startY - state.killY, 1), 0, 1)
	state.progress = progress

	if state.long then
		EnvironmentController.setOverride(state.startSky * math.max(0, 1 - progress / SKY_DONE_AT))

		local gap = state.cloudGap
		if progress > CLOUDS_APPROACH_AT then
			gap = lerp(state.cloudGap, CLOUDS_END_OFFSET, (progress - CLOUDS_APPROACH_AT) / (1 - CLOUDS_APPROACH_AT))
		end
		CloudController.setOverrideY(y - gap)

		local camera = workspace.CurrentCamera
		if camera then
			camera.FieldOfView = state.baseFov + Config.FallFovBoost * state.strength * math.min(1, progress * 3)
		end

		wind.Enabled = true
		wind.Rate = 40 + 120 * state.strength
		windPart.CFrame = CFrame.new(root.Position - Vector3.new(0, 35, 0))
	end

	if not state.flashed and y < CloudController.getY() + 2 then
		state.flashed = true
		showFlash()
	end
end

-- ¿Ya perdió y está cayendo? (JumpController deja de empujar el salto)
function FallController.isFalling(): boolean
	return falling ~= nil
end

function FallController.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "FallFlash"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = -1 -- debajo del HUD, así el cartel de "Perdiste" se sigue leyendo
	flash = Instance.new("Frame")
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundColor3 = Color3.new(1, 1, 1)
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	-- Líneas de viento: se emiten debajo del jugador y suben, así parece que cae rápido
	windPart = Instance.new("Part")
	windPart.Name = "FallWind"
	windPart.Anchored = true
	windPart.CanCollide = false
	windPart.CanQuery = false
	windPart.CanTouch = false
	windPart.Transparency = 1
	windPart.Size = Vector3.new(50, 1, 50)
	wind = Instance.new("ParticleEmitter")
	wind.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	wind.Shape = Enum.ParticleEmitterShape.Box
	wind.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	wind.EmissionDirection = Enum.NormalId.Top
	wind.Orientation = Enum.ParticleOrientation.VelocityParallel
	wind.Speed = NumberRange.new(60, 90)
	wind.Lifetime = NumberRange.new(0.5, 0.8)
	wind.Size = NumberSequence.new(0.25)
	wind.Squash = NumberSequence.new(3)
	wind.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	wind.LightEmission = 1
	wind.Enabled = false
	wind.Parent = windPart
	windPart.Parent = workspace

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) == "table" and typeof(data.tower) == "number" then
			currentTower = data.tower
		end
	end)
	Remotes.get("RunEnded").OnClientEvent:Connect(function()
		currentTower = 0
	end)

	localPlayer.CharacterAdded:Connect(function()
		stopFalling()
		hideFlash()
	end)

	RunService.PreSimulation:Connect(update)
end

return FallController
