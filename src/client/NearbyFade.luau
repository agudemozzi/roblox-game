--!strict
-- Durante la partida, los otros jugadores se vuelven semitransparentes cuando están cerca tuyo o entre la
-- cámara y tu personaje, para que no tapen la torre. Solo cambia lo que ve cada uno en su pantalla.
-- En el lobby se ven normales.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local NearbyFade = {}

local FADE_SPEED = 5 -- cambio de transparencia por segundo
local STEP = 0.05 -- se aplica de a escalones, para no recorrer el personaje en cada cuadro
local REAPPLY_INTERVAL = 1 -- por si le apareció una pieza nueva (ropa, casco) mientras estaba transparente

type Fade = { value: number, applied: number, appliedAt: number }

local localPlayer = Players.LocalPlayer
local fades: { [Model]: Fade } = setmetatable({}, { __mode = "k" }) :: any

local function apply(character: Model, transparency: number)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			descendant.LocalTransparencyModifier = transparency
		end
	end
end

-- Distancia de `point` al segmento que va de `a` a `b`
local function distanceToSegment(point: Vector3, a: Vector3, b: Vector3): number
	local along = b - a
	local lengthSquared = along:Dot(along)
	local t = if lengthSquared > 1e-6 then math.clamp((point - a):Dot(along) / lengthSquared, 0, 1) else 0
	return (point - (a + along * t)).Magnitude
end

local function rootOf(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function update(dt: number)
	local camera = workspace.CurrentCamera
	local localRoot = rootOf(localPlayer.Character)
	local playing = localPlayer:GetAttribute("Mode") == "classic"
	local now = os.clock()

	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = rootOf(character)
		if player == localPlayer or not character or not root then
			continue
		end
		local target = 0
		if playing and localRoot and camera then
			local distance = distanceToSegment(root.Position, camera.CFrame.Position, localRoot.Position)
			local range = Config.NearbyFadeEnd - Config.NearbyFadeStart
			local closeness = 1 - math.clamp((distance - Config.NearbyFadeStart) / range, 0, 1)
			target = Config.NearbyTransparency * closeness
		end

		local fade = fades[character]
		if not fade then
			fade = { value = 0, applied = 0, appliedAt = now }
			fades[character] = fade
		end
		fade.value += math.clamp(target - fade.value, -FADE_SPEED * dt, FADE_SPEED * dt)
		local rounded = math.round(fade.value / STEP) * STEP
		if rounded ~= fade.applied or (rounded > 0 and now - fade.appliedAt > REAPPLY_INTERVAL) then
			fade.applied = rounded
			fade.appliedAt = now
			apply(character, rounded)
		end
	end
end

function NearbyFade.start()
	RunService.Heartbeat:Connect(update)
end

return NearbyFade
