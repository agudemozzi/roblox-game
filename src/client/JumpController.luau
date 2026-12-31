--!strict
-- Salto cargado: mantener apretado para cargar, soltar para saltar.
--
-- Estados:
--   Idle       en el piso; se puede caminar y empezar a cargar
--   Charging   cargando; no camina, solo gira siguiendo la cámara
--   Airborne   en el aire; la velocidad horizontal la controlamos nosotros
--              (el Humanoid frenaría el salto en seco si lo dejáramos)
--   Stumbling  trastabilleo al aterrizar con carga casi máxima

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local JumpPhysics = require(ReplicatedStorage.Shared.JumpPhysics)
local ActiveCourse = require(script.Parent.ActiveCourse)
local CinematicPlayer = require(script.Parent.CinematicPlayer)
local FallController = require(script.Parent.FallController)
local PoseAnimator = require(script.Parent.PoseAnimator)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TowerFooting = require(ReplicatedStorage.Shared.TowerFooting)

local ACTION_NAME = "ChargeJump"
local LANDING_GRACE = 0.1 -- segundos después de saltar en los que no se detecta aterrizaje
local TOWER_CHECK_INTERVAL = 0.1 -- cada cuántos segundos se revisa en qué torre está parado
local COLLISION_SPEED_DIFF = 20 -- si la velocidad real difiere tanto de la nuestra, chocamos con algo
-- Un choque suave no llega a esa diferencia: seguiríamos empujando contra la pared y el roce sostendría al
-- personaje en el aire para siempre. Se nota porque deja de acelerar hacia abajo.
local STALL_TIME = 0.1 -- segundos sin acelerar hacia abajo para darlo por trabado: se deja de empujar
local STALL_FRAMES = 3 -- y cuadros seguidos, para no confundirlo con un tirón de la computadora

-- Si el cuerpo queda apoyado en el filo de una torre con los pies colgando, Roblox no lo cuenta como piso
-- y el personaje se quedaba ahí para siempre: lo soltamos hacia afuera para que caiga.
local HANG_SPEED = 1 -- studs/s: en el aire y más lento que esto, está enganchado
local HANG_DELAY = 0.15 -- segundos enganchado antes de soltarlo
local HANG_PUSH_SPEED = 14 -- studs/s hacia afuera de la torre
local HANG_PUSH_TIME = 0.35

type State = "Idle" | "Charging" | "Airborne" | "Stumbling"

local JumpController = {}

local player = Players.LocalPlayer

local state: State = "Idle"
local humanoid: Humanoid? = nil
local root: BasePart? = nil

local chargeStart = 0
local launchCharge = 0
local launchTime = 0
local launchPosition = Vector3.zero
local baseHorizontal = Vector3.zero -- velocidad horizontal del lanzamiento
local airDelta = Vector3.zero -- corrección acumulada con el control en el aire
local lastSetHorizontal = Vector3.zero
local collided = false
local lastFallSpeed = 0 -- velocidad vertical en el cuadro anterior
local stalledFor = 0
local stalledFrames = 0
local stumbleDirection = Vector3.zero
local stumbleStart = 0
local poseRemote: RemoteEvent? = nil
local landedRemote: RemoteEvent? = nil
local lastReported = 0 -- torre más lejana avisada al servidor en esta partida
local lastTowerCheck = 0
type Pose = "idle" | "charging" | "airborne"
local currentPose: Pose = "idle"
local fallingSince: number? = nil
local hangingSince: number? = nil
local hangPushUntil = 0
local hangPushDirection = Vector3.zero

local function flatten(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function isGrounded(hum: Humanoid): boolean
	return hum.FloorMaterial ~= Enum.Material.Air
end

-- Avisa al servidor (y al animador) si estamos cargando, para que todos vean el agachado
-- Avisa al animador y al servidor la pose actual, para que todos vean el agachado, el salto y la caída
local function setPose(pose: Pose)
	if pose == currentPose then
		return
	end
	currentPose = pose
	if pose ~= "charging" then
		PoseAnimator.setLocalCharge(0)
	end
	PoseAnimator.setLocalCharging(pose == "charging")
	PoseAnimator.setLocalAirborne(pose == "airborne")
	if poseRemote then
		poseRemote:FireServer(pose)
	end
end

-- En la largada de la carrera nadie se mueve hasta el "¡Ya!"
local function isHeld(): boolean
	return player:GetAttribute("RaceHold") == true
end

local function enterIdle()
	state = "Idle"
	fallingSince = nil
	setPose("idle")
	local hum = humanoid
	if hum then
		hum.WalkSpeed = if isHeld() then 0 else Config.WalkSpeed
		hum.AutoRotate = true
	end
end

local function startCharge()
	local hum, hrp = humanoid, root
	if state ~= "Idle" or not hum or not hrp or hum.Health <= 0 or CinematicPlayer.isPlaying() or isHeld() then
		return
	end
	if not isGrounded(hum) then
		return
	end
	if flatten(hrp.AssemblyLinearVelocity).Magnitude > Config.ChargeMaxSpeed then
		return
	end
	state = "Charging"
	setPose("charging")
	chargeStart = os.clock()
	hum.WalkSpeed = 0
	hum.AutoRotate = false
end

-- Torre sobre la que está parado el personaje. Se compara con cada tapa en lugar de tirar un rayo desde
-- el centro del cuerpo: parado en el borde, el rayo pasa por al lado de la torre y no la encuentra.
local function findTowerUnder(hrp: BasePart): number?
	local course = ActiveCourse.get()
	if not course then
		return nil
	end
	for _, cap in course:GetChildren() do
		local index = cap:GetAttribute("Index")
		if cap:IsA("BasePart") and typeof(index) == "number" then
			local top = cap.Position + Vector3.new(0, cap.Size.Y / 2, 0)
			local side = cap:GetAttribute("Side") :: number
			local sides = cap:GetAttribute("Sides") :: number
			local yaw = cap:GetAttribute("Yaw") :: number
			if not TowerFooting.problem(hrp.Position - top, side, sides, yaw) then
				return index
			end
		end
	end
	return nil
end

-- Avisa al servidor cuando el jugador está parado en una torre nueva (el servidor lo valida).
-- Si una torre no se avisa, el salto siguiente se cuenta desde la anterior y sale un bonus de más.
local function reportTower(hum: Humanoid, hrp: BasePart)
	local remote = landedRemote
	if not remote or not isGrounded(hum) then
		return
	end
	local index = findTowerUnder(hrp)
	if index and index > lastReported then
		lastReported = index
		remote:FireServer(index)
	end
end

local function releaseCharge()
	if state ~= "Charging" then
		return
	end
	local hum, hrp = humanoid, root
	if not hum or not hrp then
		enterIdle()
		return
	end

	reportTower(hum, hrp) -- que el servidor sepa de qué torre sale este salto

	local charge = math.clamp((os.clock() - chargeStart) / Config.ChargeTime, 0, 1)
	local velocity = JumpPhysics.launchVelocity(charge, hrp.CFrame.LookVector)

	launchCharge = charge
	launchTime = os.clock()
	launchPosition = hrp.Position
	baseHorizontal = flatten(velocity)
	airDelta = Vector3.zero
	lastSetHorizontal = baseHorizontal
	collided = false
	lastFallSpeed = velocity.Y
	stalledFor = 0
	stalledFrames = 0

	state = "Airborne"
	setPose("airborne")
	hum.WalkSpeed = 0
	hum.AutoRotate = false
	hrp.AssemblyLinearVelocity = velocity
	hum:ChangeState(Enum.HumanoidStateType.Freefall)
end

local function onLanded(hum: Humanoid, hrp: BasePart)
	-- Medición de debug: distancia real contra la teórica
	local realDistance = flatten(hrp.Position - launchPosition).Magnitude
	local expected = JumpPhysics.maxRange(JumpPhysics.chargeToSpeed(launchCharge), hrp.Position.Y - launchPosition.Y)
	local expectedText = if expected then string.format("%.1f", expected) else "n/a"
	print(
		`[Jump] carga={string.format("%.2f", launchCharge)} | distancia real={string.format("%.1f", realDistance)} | esperada (sin control en el aire)={expectedText}`
	)

	if launchCharge >= Config.StumbleThreshold then
		local direction = if collided then flatten(hrp.AssemblyLinearVelocity) else baseHorizontal + airDelta
		if direction.Magnitude < 0.1 then
			direction = flatten(hrp.CFrame.LookVector)
		end
		stumbleDirection = direction.Unit
		stumbleStart = os.clock()
		state = "Stumbling"
		setPose("idle")
	else
		local velocity = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
		hum.WalkSpeed = Config.WalkSpeed
		hum.AutoRotate = true
		state = "Idle"
		setPose("idle")
		reportTower(hum, hrp)
	end
end

-- Hacia dónde soltar a alguien enganchado: en contra del centro de la torre más cercana
local function awayFromTower(hrp: BasePart): Vector3
	local away = -flatten(hrp.CFrame.LookVector)
	local nearest = math.huge
	local course = ActiveCourse.get()
	if course then
		for _, cap in course:GetChildren() do
			if cap:IsA("BasePart") and cap:GetAttribute("Index") then
				local offset = flatten(hrp.Position - cap.Position)
				if offset.Magnitude < nearest and offset.Magnitude < cap.Size.Magnitude then
					nearest = offset.Magnitude
					away = offset
				end
			end
		end
	end
	return if away.Magnitude > 1e-3 then away.Unit else Vector3.zAxis
end

local function releaseFromEdge(hum: Humanoid, hrp: BasePart)
	if isGrounded(hum) then
		hangingSince = nil
		hangPushUntil = 0
		return
	end
	local now = os.clock()
	if now < hangPushUntil then
		local push = hangPushDirection * HANG_PUSH_SPEED
		hrp.AssemblyLinearVelocity = Vector3.new(push.X, hrp.AssemblyLinearVelocity.Y, push.Z)
		return
	end
	if hrp.Anchored or hrp.AssemblyLinearVelocity.Magnitude > HANG_SPEED then
		hangingSince = nil
		return
	end
	local since = hangingSince or now
	hangingSince = since
	if now - since >= HANG_DELAY then
		hangingSince = nil
		collided = true -- que el salto no lo vuelva a empujar contra la torre
		hangPushDirection = awayFromTower(hrp)
		hangPushUntil = now + HANG_PUSH_TIME
	end
end

local function onHeartbeat(dt: number)
	local hum, hrp = humanoid, root
	if not hum or not hrp or hum.Health <= 0 then
		return
	end

	releaseFromEdge(hum, hrp)

	if state == "Idle" then
		-- Si se cae caminando (sin haber saltado), también agita los brazos
		if isGrounded(hum) then
			fallingSince = nil
			setPose("idle")
			-- También cuenta si llegó sin saltar (por ejemplo, cayéndose del borde a una torre más baja)
			if os.clock() - lastTowerCheck >= TOWER_CHECK_INTERVAL then
				lastTowerCheck = os.clock()
				reportTower(hum, hrp)
			end
		else
			fallingSince = fallingSince or os.clock()
			if os.clock() - (fallingSince :: number) > Config.FallPoseDelay then
				setPose("airborne")
			end
		end
	elseif state == "Charging" then
		if not isGrounded(hum) then
			enterIdle()
			return
		end
		local charge = math.clamp((os.clock() - chargeStart) / Config.ChargeTime, 0, 1)
		PoseAnimator.setLocalCharge(charge)

		-- A/D (o el joystick hacia los costados) giran al personaje en el lugar para afinar la puntería
		local camera = workspace.CurrentCamera
		if camera then
			local right = flatten(camera.CFrame.RightVector)
			if right.Magnitude > 1e-3 then
				local turn = math.clamp(hum.MoveDirection:Dot(right.Unit), -1, 1)
				if math.abs(turn) > 0.05 then
					local yaw = -turn * math.rad(Config.ChargeTurnSpeed) * dt
					hrp.CFrame = hrp.CFrame * CFrame.Angles(0, yaw, 0)
				end
			end
		end
	elseif state == "Airborne" then
		local current = hrp.AssemblyLinearVelocity

		-- En el aire, la gravedad siempre acelera hacia abajo. Si no lo hace, algo lo está sosteniendo.
		if current.Y - lastFallSpeed > -0.5 * workspace.Gravity * dt then
			stalledFor += dt
			stalledFrames += 1
		else
			stalledFor = 0
			stalledFrames = 0
		end
		lastFallSpeed = current.Y
		if stalledFrames >= STALL_FRAMES and stalledFor >= STALL_TIME and not FallController.isFalling() then
			collided = true -- si aun así no cae, lo suelta releaseFromEdge
		end

		if not collided then
			-- Si algo nos frenó o desvió (chocamos con una torre), dejamos de forzar la velocidad
			if (flatten(current) - lastSetHorizontal).Magnitude > COLLISION_SPEED_DIFF then
				collided = true
			end
		end

		if not collided and FallController.isFalling() then
			-- Ya perdió: dejamos de empujar el salto y FallController frena el avance (cae derecho)
			collided = true
		end

		if not collided then
			-- Control en el aire: el input empuja un poco, con un tope total por salto
			local push = flatten(hum.MoveDirection) * Config.AirControlAccel * dt
			local delta = airDelta + push
			if delta.Magnitude > Config.AirControlMaxDelta then
				delta = delta.Unit * Config.AirControlMaxDelta
			end
			airDelta = delta

			local desired = baseHorizontal + airDelta
			lastSetHorizontal = desired
			hrp.AssemblyLinearVelocity = Vector3.new(desired.X, current.Y, desired.Z)
		end

		if os.clock() - launchTime > LANDING_GRACE and isGrounded(hum) then
			onLanded(hum, hrp)
		end
	elseif state == "Stumbling" then
		local elapsed = os.clock() - stumbleStart
		local current = hrp.AssemblyLinearVelocity
		if elapsed >= Config.StumbleDuration then
			hrp.AssemblyLinearVelocity = Vector3.new(0, current.Y, 0)
			enterIdle()
			reportTower(hum, hrp)
		else
			-- Frena de forma gradual; el recorrido total es StumbleDistance
			local speed = 2 * (Config.StumbleDistance / Config.StumbleDuration) * (1 - elapsed / Config.StumbleDuration)
			local push = stumbleDirection * speed
			hrp.AssemblyLinearVelocity = Vector3.new(push.X, current.Y, push.Z)
		end
	end
end

local function onAction(
	_actionName: string,
	inputState: Enum.UserInputState,
	_input: InputObject
): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		startCharge()
	elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		releaseCharge()
	end
	-- Sink: que el salto nativo de Roblox no se entere de esta tecla
	return Enum.ContextActionResult.Sink
end

local function onCharacterAdded(character: Model)
	local hum = character:WaitForChild("Humanoid") :: Humanoid
	local hrp = character:WaitForChild("HumanoidRootPart") :: BasePart
	humanoid = hum
	root = hrp
	lastReported = 0

	-- Sin salto nativo. Con JumpPower en 0 el botón de salto del celular también se oculta.
	hum.JumpPower = 0
	hum.JumpHeight = 0
	hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	enterIdle()
	hum.Died:Connect(function()
		if humanoid == hum then
			enterIdle()
		end
	end)
end

local function styleTouchButton()
	ContextActionService:SetTitle(ACTION_NAME, "SALTAR")
	ContextActionService:SetPosition(ACTION_NAME, UDim2.new(1, -150, 1, -150))
	-- El botón se crea de forma asíncrona; reintentamos unas veces
	for _ = 1, 10 do
		local button = ContextActionService:GetButton(ACTION_NAME)
		if button then
			button.Size = UDim2.fromOffset(110, 110)
			return
		end
		task.wait(0.25)
	end
end

-- Después de mover al personaje de lugar (por ejemplo, al entrar a un portal): corta el salto o la carga
function JumpController.reset()
	lastReported = 0
	enterIdle()
end

function JumpController.start()
	poseRemote = Remotes.get("PoseState")
	landedRemote = Remotes.get("Landed")
	ContextActionService:BindActionAtPriority(
		ACTION_NAME,
		onAction,
		true, -- crea el botón táctil en celulares
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.Space,
		Enum.KeyCode.ButtonA
	)
	task.spawn(styleTouchButton)

	RunService.Heartbeat:Connect(onHeartbeat)
	player:GetAttributeChangedSignal("RaceHold"):Connect(enterIdle)

	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end
end

return JumpController
