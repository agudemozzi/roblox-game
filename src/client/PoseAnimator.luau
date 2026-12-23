--!strict
-- Poses del personaje:
--   * salto: agachado según la carga, despegue, aire y aterrizaje (poses de Blender, en JumpPoses)
--   * molinete: al caerse (sin saltar, o cuando ya perdió) gira los brazos y agita las piernas
--   * gestos de las cinemáticas: ponerse el casco y festejar
--
-- Funciona con avatares R15 modificando el Transform de las articulaciones (sin assets de animación).
-- Las articulaciones pueden ser Motor6D (rig clásico) o AnimationConstraint (rig con la
-- "Avatar Joint Upgrade" de Roblox, que hoy es el default). Ambas tienen Transform.
-- Esos cambios no se replican, así que cada cliente anima a todos los personajes:
--   * el propio, con el estado local (setLocalCharge / setLocalAirborne)
--   * los demás, con los atributos "Pose" y "PoseStartedAt" que fija el servidor
-- Si pasa de "cargando" a "en el aire" es un salto; si no, es una caída.
-- Si el avatar no es R15, simplemente no se agacha.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local JumpPoses = require(script.Parent.JumpPoses)

-- Motor6D o AnimationConstraint: lo único que usamos es su propiedad Transform
type Joint = Instance

type Rig = {
	root: Joint,
	waist: Joint?,
	hips: { Joint },
	knees: { Joint },
	ankles: { Joint },
	shoulders: { Joint }, -- opcionales: si faltan, el agachado funciona igual sin brazos
	elbows: { Joint },
	neck: Joint?,
	wrists: { Joint },
	upperLength: number,
	lowerLength: number,
	hipOffset: number, -- cuánto más abajo que el centro de giro de la pelvis están las caderas
}

type Phase = "none" | "crouch" | "jump" | "fall" | "land"

type Motion = {
	phase: Phase,
	startedAt: number,
	from: JumpPoses.Pose, -- pose que había al empezar la fase
	pose: JumpPoses.Pose, -- última pose mostrada
	charge: number,
	wasCharging: boolean,
	airTime: number?, -- duración estimada del salto
	launchY: number,
	fallSpeed: number, -- velocidad de caída del último cuadro en el aire
	strength: number, -- fuerza del aterrizaje
	walkingFor: number, -- segundos caminando desde que aterrizó
	weight: number, -- 0 = manda la animación de Roblox, 1 = manda la nuestra
}

local PoseAnimator = {}

local LANDING_STEPS = 6 -- tramos en que se divide la trayectoria para buscar dónde cae

local localPlayer = Players.LocalPlayer
local localCharge = 0
local localCharging = false
local localAirborne = false
local localGesture: string? = nil -- gesto de cinemática del jugador local ("helmet", "celebrate")
local gestureStart = 0

local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any
local retryAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local motions: { [Model]: Motion } = setmetatable({}, { __mode = "k" }) :: any
local windWeight: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local windPhase: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local posed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function findMotor(character: Model, name: string): Joint?
	for _, descendant in character:GetDescendants() do
		if descendant.Name == name and (descendant:IsA("AnimationConstraint") or descendant:IsA("Motor6D")) then
			return descendant
		end
	end
	return nil
end

-- Rotación del sistema de coordenadas propio de cada articulación (C0 o Attachment0).
-- Roblox no orienta todas igual (los hombros pueden estar en espejo), así que las poses se
-- escriben en coordenadas del personaje (X = derecha, Y = arriba, -Z = adelante) y se convierten.
local jointFrames: { [Joint]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

local function jointFrame(joint: Joint): CFrame
	local cached = jointFrames[joint]
	if cached then
		return cached
	end
	local frame = CFrame.new()
	if joint:IsA("Motor6D") then
		frame = joint.C0.Rotation
	elseif joint:IsA("AnimationConstraint") then
		local attachment = joint.Attachment0
		if attachment then
			frame = attachment.CFrame.Rotation
		end
	end
	jointFrames[joint] = frame
	return frame
end

-- `cframe` está en coordenadas del personaje. Con weight < 1 se mezcla con lo que puso el Animator.
local function setTransform(joint: Joint, cframe: CFrame, weight: number?)
	local frame = jointFrame(joint)
	local anyJoint: any = joint
	local target = frame:Inverse() * cframe * frame
	if weight and weight < 1 then
		target = anyJoint.Transform:Lerp(target, weight)
	end
	anyJoint.Transform = target
end

-- Posición (en el espacio local de `part`) del centro de una articulación que toca esa parte
local function jointPositionIn(joint: Joint, part: BasePart): Vector3?
	if joint:IsA("Motor6D") then
		if joint.Part0 == part then
			return joint.C0.Position
		elseif joint.Part1 == part then
			return joint.C1.Position
		end
	elseif joint:IsA("AnimationConstraint") then
		for _, attachment in { joint.Attachment0, joint.Attachment1 } do
			if attachment and attachment.Parent == part then
				return attachment.Position
			end
		end
	end
	return nil
end

-- Largo real de un segmento: distancia entre las dos articulaciones de la parte.
-- El tamaño de la parte no sirve: en avatares bloque las piezas se superponen.
local function segmentLength(part: BasePart, topJoint: Joint, bottomJoint: Joint): number
	local top = jointPositionIn(topJoint, part)
	local bottom = jointPositionIn(bottomJoint, part)
	if top and bottom then
		return (top - bottom).Magnitude
	end
	return part.Size.Y
end

local function optionalJoints(character: Model, names: { string }): { Joint }
	local found = {}
	for _, name in names do
		local joint = findMotor(character, name)
		if joint then
			table.insert(found, joint)
		end
	end
	return found
end

local function buildRig(character: Model): Rig?
	local root = findMotor(character, "Root")
	local leftHip = findMotor(character, "LeftHip")
	local rightHip = findMotor(character, "RightHip")
	local leftKnee = findMotor(character, "LeftKnee")
	local rightKnee = findMotor(character, "RightKnee")
	local leftAnkle = findMotor(character, "LeftAnkle")
	local rightAnkle = findMotor(character, "RightAnkle")
	local upperLeg = character:FindFirstChild("LeftUpperLeg")
	local lowerLeg = character:FindFirstChild("LeftLowerLeg")
	local lowerTorso = character:FindFirstChild("LowerTorso")
	if
		not (root and leftHip and rightHip and leftKnee and rightKnee and leftAnkle and rightAnkle)
		or not (upperLeg and upperLeg:IsA("BasePart") and lowerLeg and lowerLeg:IsA("BasePart"))
	then
		return nil
	end
	local hipOffset = 0
	if lowerTorso and lowerTorso:IsA("BasePart") then
		local pivot = jointPositionIn(root, lowerTorso)
		local hip = jointPositionIn(leftHip, lowerTorso)
		if pivot and hip then
			hipOffset = pivot.Y - hip.Y
		end
	end
	return {
		root = root,
		waist = findMotor(character, "Waist"),
		hips = { leftHip, rightHip },
		knees = { leftKnee, rightKnee },
		ankles = { leftAnkle, rightAnkle },
		shoulders = optionalJoints(character, { "LeftShoulder", "RightShoulder" }),
		elbows = optionalJoints(character, { "LeftElbow", "RightElbow" }),
		neck = findMotor(character, "Neck"),
		wrists = optionalJoints(character, { "LeftWrist", "RightWrist" }),
		hipOffset = hipOffset,
		upperLength = segmentLength(upperLeg, leftHip, leftKnee),
		lowerLength = segmentLength(lowerLeg, leftKnee, leftAnkle),
	}
end

local function getRig(character: Model, now: number): Rig?
	local rig = rigs[character]
	if rig then
		return rig
	end
	if (retryAt[character] or 0) > now then
		return nil
	end
	rig = buildRig(character)
	if rig then
		rigs[character] = rig
		print(
			string.format(
				"[Pose] avatar R15 listo para %s (muslo %.2f, pantorrilla %.2f)",
				character.Name,
				rig.upperLength,
				rig.lowerLength
			)
		)
	else
		if retryAt[character] == nil then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local rigType = if humanoid then humanoid.RigType.Name else "sin Humanoid"
			local missing = {}
			for _, name in { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" } do
				if not findMotor(character, name) then
					table.insert(missing, name)
				end
			end
			warn(
				`[Pose] no se puede agachar a {character.Name}: RigType={rigType}, faltan [{table.concat(missing, ", ")}]. Hace falta R15 (Game Settings > Avatar > R15, y Guardar).`
			)
		end
		retryAt[character] = now + 2
	end
	return rig
end

-- Ángulos (desde la vertical, positivo = adelante) del muslo y la pantorrilla para que el tobillo
-- quede `down` studs por debajo de la cadera y `forward` por delante
local function solveLeg(upper: number, lower: number, down: number, forward: number): (number, number)
	local reach = math.clamp(math.sqrt(down * down + forward * forward), 0.05, (upper + lower) * 0.9995)
	local direction = math.atan2(forward, down)
	local thigh = math.acos(math.clamp((upper * upper + reach * reach - lower * lower) / (2 * upper * reach), -1, 1))
	local shin = math.acos(math.clamp((lower * lower + reach * reach - upper * upper) / (2 * lower * reach), -1, 1))
	return direction + thigh, direction - shin
end

local function resetPose(rig: Rig)
	setTransform(rig.root, CFrame.new())
	if rig.waist then
		setTransform(rig.waist, CFrame.new())
	end
	for _, motor in rig.hips do
		setTransform(motor, CFrame.new())
	end
	for _, motor in rig.knees do
		setTransform(motor, CFrame.new())
	end
	for _, motor in rig.ankles do
		setTransform(motor, CFrame.new())
	end
	for _, motor in rig.shoulders do
		setTransform(motor, CFrame.new())
	end
	for _, motor in rig.elbows do
		setTransform(motor, CFrame.new())
	end
	for _, motor in rig.wrists do
		setTransform(motor, CFrame.new())
	end
	if rig.neck then
		setTransform(rig.neck, CFrame.new())
	end
end

local function rotateX(degrees: number): CFrame
	return CFrame.Angles(Config.CrouchBendSign * math.rad(degrees), 0, 0)
end

-- `wind` (0 a 1) mezcla la pose con el molinete; `weight` (0 a 1), con la animación de Roblox
local function applyPose(rig: Rig, pose: JumpPoses.Pose, shake: number, wind: number, phase: number, weight: number)
	local sign = Config.CrouchBendSign
	local legLength = rig.upperLength + rig.lowerLength

	-- La pelvis gira alrededor de las caderas, no de su centro: así los pies no se corren
	local pelvis = rotateX(-pose.leanHips)
	local hip = Vector3.new(0, -rig.hipOffset, 0)
	local shift = hip - pelvis * hip
	local offset = Vector3.new(0, pose.rootUp * legLength - shake, -pose.rootForward * legLength) + shift
	setTransform(rig.root, (CFrame.new(offset) * pelvis):Lerp(CFrame.new(), wind), weight)
	if rig.waist then
		setTransform(rig.waist, rotateX(-pose.leanTorso):Lerp(CFrame.new(), wind), weight)
	end
	if rig.neck then
		setTransform(rig.neck, rotateX(-pose.leanHead):Lerp(CFrame.new(), wind), weight)
	end

	for i = 1, 2 do
		local down = if i == 1 then pose.leftDown else pose.rightDown
		local forward = if i == 1 then pose.leftForward else pose.rightForward
		local thigh, shin = solveLeg(rig.upperLength, rig.lowerLength, down * legLength, forward * legLength)
		-- En la caída las piernas se agitan alternadas
		local swing = math.sin(phase * 0.7 + (i - 1) * math.pi)
		local hipWind = CFrame.Angles(sign * 0.35 * swing, 0, 0)
		local kneeWind = CFrame.Angles(-sign * (0.5 + 0.25 * swing), 0, 0)
		local hipPose = CFrame.Angles(sign * (thigh + math.rad(pose.leanHips)), 0, 0)
		setTransform(rig.hips[i], hipPose:Lerp(hipWind, wind), weight)
		setTransform(rig.knees[i], CFrame.Angles(sign * (shin - thigh), 0, 0):Lerp(kneeWind, wind), weight)
		local ankle = CFrame.Angles(sign * (math.rad(pose.toe) - shin), 0, 0)
		setTransform(rig.ankles[i], ankle:Lerp(CFrame.new(), wind), weight)
	end

	for i, motor in rig.shoulders do
		local side = if motor.Name == "LeftShoulder" then -1 else 1
		local arm = rotateX(pose.shoulder) * CFrame.Angles(0, 0, side * math.rad(pose.armOut))
		-- Ángulo negativo en X = la mano pasa por arriba hacia adelante (molinete de equilibrio)
		local turn = phase + (i - 1) * math.rad(Config.WindmillArmOffset)
		local windArm = CFrame.Angles(-sign * Config.WindmillDirection * turn, 0, 0)
		setTransform(motor, arm:Lerp(windArm, wind), weight)
	end
	for _, motor in rig.elbows do
		setTransform(motor, rotateX(pose.elbow):Lerp(CFrame.Angles(sign * 0.4, 0, 0), wind), weight)
	end
	for _, motor in rig.wrists do
		setTransform(motor, rotateX(pose.elbow * 0.25):Lerp(CFrame.new(), wind), weight)
	end
end

local function smooth(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Gestos de las cinemáticas: pisan brazos (y cintura) encima de la pose de base.
-- Ángulo positivo en X = el brazo sube por adelante. Brazos: índice 1 = izquierdo, 2 = derecho.
local function applyGesture(rig: Rig, name: string, t: number)
	local sign = Config.CrouchBendSign
	if name == "helmet" then
		-- Sube los dos brazos por arriba de la cabeza, los sostiene (ahí aparece el casco) y los baja
		local up = smooth(t / 0.5) * (1 - smooth((t - 1.4) / 0.5))
		local raise = math.rad(165) * up
		local bend = math.rad(70) * up
		for i, motor in rig.shoulders do
			local inward = if i == 1 then 1 else -1
			setTransform(motor, CFrame.Angles(sign * raise, 0, inward * math.rad(12) * up))
		end
		for _, motor in rig.elbows do
			setTransform(motor, CFrame.Angles(sign * bend, 0, 0))
		end
	elseif name == "celebrate" then
		-- Canchero: mano izquierda en la cintura, puño derecho arriba que bombea tres veces
		local inOut = smooth(t / 0.3) * (1 - smooth((t - 2.1) / 0.3))
		local pump = 0.5 + 0.5 * math.cos(math.clamp(t - 0.3, 0, 1.8) * math.pi * 2 / 0.6)
		for i, motor in rig.shoulders do
			if i == 1 then
				setTransform(motor, CFrame.Angles(sign * math.rad(-15), 0, math.rad(-35)):Lerp(CFrame.new(), 1 - inOut))
			else
				local raise = math.rad(150 + 20 * pump)
				setTransform(motor, CFrame.new():Lerp(CFrame.Angles(sign * raise, 0, math.rad(-10)), inOut))
			end
		end
		for i, motor in rig.elbows do
			local bend = if i == 1 then math.rad(95) else math.rad(15 + 75 * (1 - pump))
			setTransform(motor, CFrame.new():Lerp(CFrame.Angles(sign * bend, 0, 0), inOut))
		end
		if rig.waist then
			-- Se echa un poco para atrás y se balancea
			local sway = math.sin(t * 5) * 0.08
			setTransform(rig.waist, CFrame.new():Lerp(CFrame.Angles(-sign * 0.12, sway, 0), inOut))
		end
	end
end

local function targetCharge(player: Player, character: Model): number
	if player == localPlayer then
		return localCharge
	end
	local startedAt = character:GetAttribute("PoseStartedAt")
	if character:GetAttribute("Pose") == "charging" and typeof(startedAt) == "number" then
		return math.clamp((workspace:GetServerTimeNow() - startedAt) / Config.ChargeTime, 0, 1)
	end
	return 0
end

local function isAirborne(player: Player, character: Model): boolean
	if player == localPlayer then
		return localAirborne
	end
	return character:GetAttribute("Pose") == "airborne"
end

-- Segundos que faltan para tocar una torre siguiendo la trayectoria actual, o nil si no se ve ninguna
local function timeToLanding(character: Model, root: BasePart): number?
	local course = workspace:FindFirstChild("Course")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not course or not humanoid then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { course }
	local position = root.Position - Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
	local velocity = root.AssemblyLinearVelocity
	local gravity = Vector3.new(0, -workspace.Gravity, 0)
	local step = Config.LandingLookAhead / LANDING_STEPS
	for i = 1, LANDING_STEPS do
		local displacement = velocity * step + gravity * (step * step / 2)
		-- Mientras sube no puede aterrizar
		if displacement.Y < 0 then
			local hit = workspace:Raycast(position, displacement, params)
			if hit then
				if hit.Normal.Y < 0.7 then
					return nil -- va a chocar contra un costado
				end
				return step * (i - 1 + hit.Distance / displacement.Magnitude)
			end
		end
		position += displacement
		velocity += gravity * step
	end
	return nil
end

local function getMotion(character: Model): Motion
	local motion = motions[character]
	if not motion then
		motion = {
			phase = "none" :: Phase,
			startedAt = 0,
			from = JumpPoses.IDLE,
			pose = JumpPoses.IDLE,
			charge = 0,
			wasCharging = false,
			airTime = nil,
			launchY = 0,
			fallSpeed = 0,
			strength = 0,
			walkingFor = 0,
			weight = 0,
		}
		motions[character] = motion
	end
	return motion
end

local function enterPhase(motion: Motion, phase: Phase, now: number)
	motion.phase = phase
	motion.startedAt = now
	motion.from = motion.pose
end

-- Decide en qué fase del salto está el personaje y calcula la pose y el peso de este cuadro
local function updateMotion(motion: Motion, player: Player, character: Model, root: BasePart?, dt: number, now: number)
	local charge = targetCharge(player, character)
	local charging = if player == localPlayer
		then localCharging or localCharge > 0
		else character:GetAttribute("Pose") == "charging"
	local airborne = isAirborne(player, character)
	local velocity = if root then root.AssemblyLinearVelocity else Vector3.zero

	if airborne then
		if motion.phase ~= "jump" and motion.phase ~= "fall" then
			enterPhase(motion, if motion.wasCharging then "jump" else "fall", now)
			motion.airTime = nil
			motion.fallSpeed = 0
			motion.launchY = if root then root.Position.Y else 0
		end
		-- Baja de a poco: en el cuadro del golpe la física ya puede haberla puesto en 0
		motion.fallSpeed = math.max(-velocity.Y, motion.fallSpeed - 300 * dt, 0)
	elseif motion.phase == "jump" or motion.phase == "fall" then
		if motion.phase == "fall" then
			motion.pose = JumpPoses.IDLE
		end
		enterPhase(motion, "land", now)
		motion.strength = math.clamp(motion.fallSpeed / Config.LandingFullSpeed, Config.LandingMinStrength, 1)
	elseif charging and motion.phase ~= "crouch" then
		enterPhase(motion, "crouch", now)
	end
	motion.wasCharging = charging

	local elapsed = now - motion.startedAt
	if motion.phase == "crouch" then
		if charging then
			motion.charge = charge
		else
			-- Dejó de cargar sin saltar: se estira en CrouchStretchTime segundos
			motion.charge = math.max(0, motion.charge - dt / Config.CrouchStretchTime)
		end
		motion.pose = JumpPoses.lerp(motion.from, JumpPoses.crouch(motion.charge), smooth(elapsed / 0.15))
		motion.weight = if charging then math.min(1, motion.weight + dt / 0.1) else motion.weight
		if not charging and motion.charge <= 0 then
			enterPhase(motion, "none", now)
		end
	elseif motion.phase == "jump" then
		motion.weight = 1
		if root then
			local remaining = timeToLanding(character, root)
			if remaining then
				-- El control en el aire cambia un poco la llegada: se corrige de a poco, sin saltos
				local estimate = elapsed + remaining
				local previous = motion.airTime
				motion.airTime = if previous then previous + (estimate - previous) * math.min(1, dt * 20) else estimate
			end
			if root.Position.Y < motion.launchY - Config.FallLostDepth then
				enterPhase(motion, "fall", now) -- le erró a la torre: ahora sí, molinete
			end
		end
		if motion.phase == "jump" then
			motion.pose = JumpPoses.flight(motion.from, elapsed, motion.airTime)
		end
	elseif motion.phase == "fall" then
		motion.weight = 1
	elseif motion.phase == "land" then
		motion.pose = JumpPoses.landing(motion.from, elapsed, motion.strength)
		motion.weight = 1 - smooth((elapsed - 0.6) / (JumpPoses.LANDING_TIME - 0.6))
		-- Si se pone a caminar, muestra el golpe y enseguida le deja las piernas a la caminata
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local walking = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 2
			and (elapsed > Config.StumbleDuration or (humanoid ~= nil and humanoid.WalkSpeed > 0))
		if walking then
			motion.walkingFor = motion.walkingFor + dt
		end
		motion.weight = math.min(motion.weight, 1 - smooth((motion.walkingFor - 0.08) / 0.18))
		if elapsed >= JumpPoses.LANDING_TIME or motion.weight <= 0 then
			enterPhase(motion, "none", now)
		end
	end
	if motion.phase ~= "land" then
		motion.walkingFor = 0
	end
	if motion.phase == "none" then
		motion.pose = JumpPoses.IDLE
		motion.charge = 0
		motion.weight = 0
	end
end

local function onStep(dt: number)
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if not character then
			continue
		end
		local rootPart = character:FindFirstChild("HumanoidRootPart")
		local root = if rootPart and rootPart:IsA("BasePart") then rootPart else nil
		local motion = getMotion(character)
		updateMotion(motion, player, character, root, dt, now)

		-- Molinete: entra y sale suave; gira más rápido cuanto más rápido cae
		local wind = windWeight[character] or 0
		if motion.phase == "fall" then
			wind = math.min(1, wind + dt / Config.WindmillBlendIn)
		else
			wind = math.max(0, wind - dt / Config.WindmillBlendOut)
		end
		windWeight[character] = wind
		local phase = windPhase[character] or 0
		if wind > 0 then
			local fallSpeed = if root then -root.AssemblyLinearVelocity.Y else 0
			local speed = Config.WindmillBaseSpeed + Config.WindmillFallBoost * math.clamp(fallSpeed / 60, 0, 1)
			phase = (phase + speed * dt) % (math.pi * 2)
		else
			phase = 0
		end
		windPhase[character] = phase

		local gesture = if player == localPlayer then localGesture else nil
		if motion.weight > 0.001 or wind > 0.001 or gesture then
			local rig = getRig(character, now)
			if rig then
				local shake = 0
				if motion.phase == "crouch" and motion.charge >= Config.ChargeShakeThreshold then
					shake = Config.ChargeShakeAmplitude * math.sin(now * 70)
				end
				local weight = if gesture then 1 else math.max(motion.weight, wind)
				applyPose(rig, motion.pose, shake, wind, phase, weight)
				if gesture then
					applyGesture(rig, gesture, now - gestureStart)
				end
				posed[character] = true
			end
		elseif posed[character] then
			posed[character] = nil
			local rig = rigs[character]
			if rig then
				resetPose(rig)
			end
		end
	end
end

-- Carga del jugador local (0 a 1). Pasar 0 cuando no está cargando.
function PoseAnimator.setLocalCharge(charge: number)
	localCharge = math.clamp(charge, 0, 1)
end

-- Si el jugador local está cargando el salto. Si de ahí pasa al aire, es un salto y no una caída.
function PoseAnimator.setLocalCharging(charging: boolean)
	localCharging = charging
end

-- Si el jugador local está en el aire (salto o caída)
function PoseAnimator.setLocalAirborne(airborne: boolean)
	localAirborne = airborne
end

-- Gesto de cinemática del jugador local (nil = ninguno). El tiempo arranca al llamarla.
function PoseAnimator.setLocalGesture(name: string?)
	localGesture = name
	gestureStart = os.clock()
end

function PoseAnimator.start()
	-- El Animator escribe los Transform justo antes de PreSimulation; si los cambiamos acá,
	-- nuestra pose es la que usa la física y la que se dibuja. (En RenderStepped se pisaba.)
	RunService.PreSimulation:Connect(onStep)
end

return PoseAnimator
