--!strict
-- Las cinemáticas del juego (las reproduce CinematicPlayer):
--   * intro: al entrar, el personaje cae del cielo y aterriza en la torre 0
--   * casco: antes de la estratósfera, se pone el casco con las dos manos
--   * quíntuple: festejo canchero con la cámara girando alrededor
--   * reentrada: al caer desde el espacio, se prende fuego delante del casco

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CinematicPlayer = require(script.Parent.CinematicPlayer)
local PoseAnimator = require(script.Parent.PoseAnimator)

local Cinematics = {}

local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE_TEXTURE = "rbxasset://textures/particles/fire_main.dds"
local INTRO_HEIGHT = 150 -- desde qué altura sobre la torre 0 cae en la intro
local INTRO_FALL_SPEED = 95

local localPlayer = Players.LocalPlayer
local introPlayed = false
local lastTower = 0

local function smooth(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

local function flatten(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function parts(): (Model?, BasePart?, Humanoid?, BasePart?)
	local character = localPlayer.Character
	if not character then
		return nil, nil, nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local head = character:FindFirstChild("Head")
	return character,
		if root and root:IsA("BasePart") then root else nil,
		humanoid,
		if head and head:IsA("BasePart") then head else nil
end

local function facingOf(root: BasePart): Vector3
	local look = flatten(root.CFrame.LookVector)
	return if look.Magnitude > 1e-3 then look.Unit else Vector3.new(0, 0, 1)
end

-- Polvo al aterrizar
local function dustBurst(position: Vector3)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Position = position
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SMOKE_TEXTURE
	emitter.Rate = 0
	emitter.Speed = NumberRange.new(10, 18)
	emitter.SpreadAngle = Vector2.new(85, 85)
	emitter.Drag = 5
	emitter.Lifetime = NumberRange.new(0.6, 1.1)
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 4.5) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	emitter.Color = ColorSequence.new(Color3.fromRGB(225, 215, 200))
	emitter.Parent = part
	part.Parent = workspace
	emitter:Emit(30)
	Debris:AddItem(part, 2)
end

-- 1) Intro: cae del cielo y aterriza en la torre 0
local function playIntro()
	local character = localPlayer.Character or localPlayer.CharacterAdded:Wait()
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not root or not root:IsA("BasePart") or not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	task.wait(0.2) -- que el personaje termine de aparecer en la torre
	local course = workspace:WaitForChild("Course", 10)
	local cap = course and course:WaitForChild("Tower0", 10)
	if not cap or not cap:IsA("BasePart") or localPlayer.Character ~= character then
		return
	end
	local topY = cap:GetAttribute("TopY")
	local top = Vector3.new(cap.Position.X, if typeof(topY) == "number" then topY else cap.Position.Y, cap.Position.Z)
	local facing = Vector3.new(0, 0, 1) -- el recorrido arranca hacia +Z
	local startPos = top + Vector3.new(0, INTRO_HEIGHT, 0)
	root.CFrame = CFrame.lookAt(startPos, startPos + facing)
	root.AssemblyLinearVelocity = Vector3.zero

	local cameraPos = top + Vector3.new(16, 4, 20) -- de costado y adelante de la torre, mirando para arriba
	local landedAt: number? = nil
	local shakeUntil = 0

	CinematicPlayer.play({
		freeze = true,
		update = function(t: number)
			local camera = workspace.CurrentCamera
			if not camera then
				return true
			end
			local position = root.Position
			if not landedAt then
				local velocity = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = Vector3.new(0, math.max(velocity.Y, -INTRO_FALL_SPEED), 0)
				if t > 0.3 and humanoid.FloorMaterial ~= Enum.Material.Air then
					landedAt = t
					shakeUntil = t + 0.35
					PoseAnimator.setLocalCharge(0.85)
					task.delay(0.12, PoseAnimator.setLocalCharge, 0)
					dustBurst(top + Vector3.new(0, 0.5, 0))
				end
			end

			local shot = CFrame.lookAt(cameraPos, position + Vector3.new(0, 1, 0))
			local landed = landedAt
			if landed then
				-- Después del golpe, la cámara se acomoda detrás del personaje
				local u = smooth((t - landed - 0.5) / 1.1)
				local behind = position - facing * 11 + Vector3.new(0, 4.5, 0)
				local target = CFrame.lookAt(behind, position + facing * 6 + Vector3.new(0, 1, 0))
				shot = shot:Lerp(target, u)
				if u >= 1 then
					camera.CFrame = shot
					return true
				end
			end
			if t < shakeUntil then
				local strength = (shakeUntil - t) * 1.2
				shot *= CFrame.new(math.random() * strength - strength / 2, math.random() * strength - strength / 2, 0)
			end
			camera.CFrame = shot
			return t > 8 -- por las dudas
		end,
		onEnd = function(skipped: boolean)
			if skipped and not landedAt and root.Parent then
				-- Si la saltearon en el aire, lo dejamos directo sobre la torre
				local spot = top + Vector3.new(0, 3.5, 0)
				root.CFrame = CFrame.lookAt(spot, spot + facing)
				root.AssemblyLinearVelocity = Vector3.zero
			end
			PoseAnimator.setLocalCharge(0)
		end,
	})
end

-- 2) Casco: plano de frente, sube las manos y aparece el casco (lo pone el servidor, con retraso)
local function playHelmet()
	local _, root, _, head = parts()
	local camera = workspace.CurrentCamera
	if not root or not head or not camera then
		return
	end
	local facing = facingOf(root)
	local from = camera.CFrame
	local gestured = false

	CinematicPlayer.play({
		freeze = true,
		update = function(t: number)
			if not gestured and t >= 0.25 then
				gestured = true
				PoseAnimator.setLocalGesture("helmet")
			end
			local center = head.Position
			local angle = 0.45 * smooth((t - 0.6) / 2)
			local dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(facing)
			local front = CFrame.lookAt(center + dir * 5.5 + Vector3.new(0, 0.4, 0), center - Vector3.new(0, 0.6, 0))
			camera.CFrame = from:Lerp(front, smooth(t / 0.6))
			return t >= 2.6
		end,
		onEnd = function()
			PoseAnimator.setLocalGesture(nil)
		end,
	})
end

-- 3) Quíntuple: la cámara gira alrededor mientras festeja
local function playCelebration()
	local _, root = parts()
	local camera = workspace.CurrentCamera
	if not root or not camera then
		return
	end
	local facing = facingOf(root)
	local from = camera.CFrame
	PoseAnimator.setLocalGesture("celebrate")

	CinematicPlayer.play({
		freeze = true,
		update = function(t: number)
			local center = root.Position + Vector3.new(0, 1, 0)
			local angle = math.rad(55) - math.rad(120) * smooth(t / 2.6)
			local dir = CFrame.Angles(0, angle, 0):VectorToWorldSpace(facing)
			local orbit = CFrame.lookAt(center + dir * 9 + Vector3.new(0, 1.2, 0), center)
			camera.CFrame = from:Lerp(orbit, smooth(t / 0.4))
			return t >= 2.6
		end,
		onEnd = function()
			PoseAnimator.setLocalGesture(nil)
		end,
	})
end

-- 4) Reentrada: al caer desde el espacio, fuego delante del casco. `progress` da la caída (0 a 1).
function Cinematics.playReentry(progress: () -> number)
	local _, root, _, head = parts()
	local camera = workspace.CurrentCamera
	if not root or not head or not camera then
		return
	end
	local facing = facingOf(root)

	local attachment = Instance.new("Attachment")
	attachment.Name = "ReentryFire"
	attachment.Position = Vector3.new(0, -0.2, -head.Size.Z * 0.95)
	attachment.Parent = head

	local flames = Instance.new("ParticleEmitter")
	flames.Texture = FIRE_TEXTURE
	flames.EmissionDirection = Enum.NormalId.Top
	flames.Speed = NumberRange.new(4, 9)
	flames.SpreadAngle = Vector2.new(35, 35)
	flames.Lifetime = NumberRange.new(0.25, 0.45)
	flames.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 0.2) })
	flames.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	flames.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 80, 20))
	flames.LightEmission = 1
	flames.Rate = 0
	flames.Parent = attachment

	local fire = Instance.new("Fire")
	fire.Color = Color3.fromRGB(255, 120, 30)
	fire.SecondaryColor = Color3.fromRGB(255, 220, 90)
	fire.Size = 2
	fire.Heat = 18
	fire.Enabled = false
	fire.Parent = attachment

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 140, 50)
	light.Range = 14
	light.Brightness = 0
	light.Parent = attachment

	CinematicPlayer.play({
		update = function(t: number)
			local p = progress()
			-- Prende de a poco, arde fuerte y se apaga antes de llegar a las nubes
			local heat = smooth(p / 0.12) * (1 - smooth((p - 0.32) / 0.15))
			flames.Rate = 140 * heat
			fire.Enabled = heat > 0.05
			fire.Size = 2 + 6 * heat
			light.Brightness = 3 * heat

			-- Cámara abajo y adelante, mirando hacia arriba a la cara (se ve venir el fuego)
			local center = head.Position
			local shake = 0.25 * heat
			local position = center
				+ facing * 6
				+ Vector3.new(0, -6.5, 0)
				+ Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * shake
			camera.CFrame = CFrame.lookAt(position, center + Vector3.new(0, 1, 0))
			return p >= 0.55 or t > 8
		end,
		onEnd = function()
			flames.Rate = 0
			fire.Enabled = false
			light.Brightness = 0
			Debris:AddItem(attachment, 1)
		end,
	})
end

function Cinematics.start()
	localPlayer.CharacterAdded:Connect(function()
		lastTower = 0
		if introPlayed then
			return
		end
		introPlayed = true
		local debugTower = workspace:GetAttribute("DebugStartTower")
		if typeof(debugTower) == "number" and debugTower > 0 then
			return -- en modo debug arrancamos directo en otra torre
		end
		task.defer(playIntro)
	end)
	if localPlayer.Character and not introPlayed then
		introPlayed = true
		local debugTower = workspace:GetAttribute("DebugStartTower")
		if not (typeof(debugTower) == "number" and debugTower > 0) then
			task.defer(playIntro)
		end
	end

	Remotes.get("RunUpdate").OnClientEvent:Connect(function(data: unknown)
		if typeof(data) ~= "table" or typeof(data.tower) ~= "number" then
			return
		end
		local tower = data.tower
		local advanced = if typeof(data.advanced) == "number" then data.advanced else 0
		local previous = lastTower
		lastTower = tower
		if advanced <= 0 then
			return
		end
		if previous < Config.HelmetFromTower and tower >= Config.HelmetFromTower then
			playHelmet()
		elseif advanced >= 5 then
			playCelebration()
		end
	end)
	Remotes.get("RunEnded").OnClientEvent:Connect(function()
		lastTower = 0
	end)
end

return Cinematics
