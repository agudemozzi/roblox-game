--!strict
-- Poses procedurales del personaje:
--   * agachado: cuanto más carga el salto, más se agacha (y tira los brazos atrás)
--   * estirón: al soltar, el cuerpo se estira de golpe
--   * molinete: en el aire gira los brazos en círculos y agita las piernas, como quien cae
--
-- Funciona con avatares R15 modificando el Transform de las articulaciones (sin assets de animación).
-- Las articulaciones pueden ser Motor6D (rig clásico) o AnimationConstraint (rig con la
-- "Avatar Joint Upgrade" de Roblox, que hoy es el default). Ambas tienen Transform.
-- Esos cambios no se replican, así que cada cliente anima a todos los personajes:
--   * el propio, con el estado local (setLocalCharge / setLocalAirborne)
--   * los demás, con los atributos "Pose" y "PoseStartedAt" que fija el servidor
-- Si el avatar no es R15, simplemente no se agacha.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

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
	upperLength: number,
	lowerLength: number,
}

local PoseAnimator = {}

local localPlayer = Players.LocalPlayer
local localCharge = 0
local localAirborne = false
local localGesture: string? = nil -- gesto de cinemática del jugador local ("helmet", "celebrate")
local gestureStart = 0

local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any
local retryAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local displayed: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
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

-- `cframe` está en coordenadas del personaje
local function setTransform(joint: Joint, cframe: CFrame)
	local frame = jointFrame(joint)
	local anyJoint: any = joint
	anyJoint.Transform = frame:Inverse() * cframe * frame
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
	if
		not (root and leftHip and rightHip and leftKnee and rightKnee and leftAnkle and rightAnkle)
		or not (upperLeg and upperLeg:IsA("BasePart") and lowerLeg and lowerLeg:IsA("BasePart"))
	then
		return nil
	end
	return {
		root = root,
		waist = findMotor(character, "Waist"),
		hips = { leftHip, rightHip },
		knees = { leftKnee, rightKnee },
		ankles = { leftAnkle, rightAnkle },
		shoulders = optionalJoints(character, { "LeftShoulder", "RightShoulder" }),
		elbows = optionalJoints(character, { "LeftElbow", "RightElbow" }),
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

-- Ángulos de las piernas para bajar la cadera `drop` studs con los pies en el mismo lugar.
-- a: cuánto se adelanta el muslo; b: cuánto se echa atrás la pantorrilla (ambos desde la vertical).
local function solveLegs(upper: number, lower: number, drop: number): (number, number)
	local target = upper + lower - drop
	local lo, hi = 0, math.rad(80)
	for _ = 1, 16 do
		local mid = (lo + hi) / 2
		local sinB = math.clamp(upper * math.sin(mid) / lower, -1, 1)
		local height = upper * math.cos(mid) + lower * math.cos(math.asin(sinB))
		if height > target then
			lo = mid
		else
			hi = mid
		end
	end
	local a = (lo + hi) / 2
	local b = math.asin(math.clamp(upper * math.sin(a) / lower, -1, 1))
	return a, b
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
end

-- Mezcla "nada" con `target` según el peso w (0 a 1), sin saltos al dar la vuelta completa
local function blend(target: CFrame, w: number): CFrame
	return CFrame.new():Lerp(target, w)
end

local function applyPose(rig: Rig, amount: number, wind: number, phase: number, now: number)
	-- Proporcional al largo de la pierna: así funciona igual con avatares de piernas cortas o largas
	local drop = Config.CrouchDepthRatio * (rig.upperLength + rig.lowerLength) * amount
	local shake = 0
	if amount >= Config.ChargeShakeThreshold then
		shake = Config.ChargeShakeAmplitude * math.sin(now * 70)
	end
	local a, b = solveLegs(rig.upperLength, rig.lowerLength, drop)
	local sign = Config.CrouchBendSign

	setTransform(rig.root, CFrame.new(0, -(drop + shake), 0))
	if rig.waist then
		setTransform(rig.waist, CFrame.Angles(-sign * Config.CrouchTorsoLean * amount, 0, 0))
	end
	for i, motor in rig.hips do
		-- En el aire las piernas se agitan alternadas
		local flail = 0.35 * math.sin(phase * 0.7 + (i - 1) * math.pi)
		setTransform(motor, CFrame.Angles(sign * a, 0, 0) * blend(CFrame.Angles(sign * flail, 0, 0), wind))
	end
	for i, motor in rig.knees do
		local bend = 0.5 + 0.25 * math.sin(phase * 0.7 + (i - 1) * math.pi)
		setTransform(motor, CFrame.Angles(-sign * (a + b), 0, 0) * blend(CFrame.Angles(-sign * bend, 0, 0), wind))
	end
	for _, motor in rig.ankles do
		setTransform(motor, CFrame.Angles(sign * b, 0, 0))
	end
	-- Agachado: brazos hacia atrás con los codos doblados. En el aire: molinete (brazos opuestos)
	for i, motor in rig.shoulders do
		local crouchArm = CFrame.Angles(-sign * math.rad(Config.CrouchArmSwing) * amount, 0, 0)
		local armOffset = (i - 1) * math.rad(Config.WindmillArmOffset)
		-- Ángulo negativo en X = la mano pasa por arriba hacia adelante (molinete de equilibrio)
		local windArm = CFrame.Angles(-sign * Config.WindmillDirection * (phase + armOffset), 0, 0)
		setTransform(motor, crouchArm * blend(windArm, wind))
	end
	for _, motor in rig.elbows do
		local crouchElbow = CFrame.Angles(sign * math.rad(Config.CrouchElbowBend) * amount, 0, 0)
		setTransform(motor, crouchElbow * blend(CFrame.Angles(sign * 0.4, 0, 0), wind))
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

local function onStep(dt: number)
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if not character then
			continue
		end

		local target = targetCharge(player, character)
		local current = displayed[character] or 0
		if target >= current then
			current = target
		else
			-- Al soltar, el cuerpo se estira de golpe en CrouchStretchTime segundos
			current = math.max(target, current - dt / Config.CrouchStretchTime)
		end
		displayed[character] = current

		-- Molinete: entra y sale suave; gira más rápido cuanto más rápido cae
		local wind = windWeight[character] or 0
		if isAirborne(player, character) then
			wind = math.min(1, wind + dt / Config.WindmillBlendIn)
		else
			wind = math.max(0, wind - dt / Config.WindmillBlendOut)
		end
		windWeight[character] = wind
		local phase = windPhase[character] or 0
		if wind > 0 then
			local root = character:FindFirstChild("HumanoidRootPart")
			local fallSpeed = if root and root:IsA("BasePart") then -root.AssemblyLinearVelocity.Y else 0
			local speed = Config.WindmillBaseSpeed + Config.WindmillFallBoost * math.clamp(fallSpeed / 60, 0, 1)
			phase = (phase + speed * dt) % (math.pi * 2)
		else
			phase = 0
		end
		windPhase[character] = phase

		local gesture = if player == localPlayer then localGesture else nil
		if current > 0.001 or wind > 0.001 or gesture then
			local rig = getRig(character, now)
			if rig then
				applyPose(rig, current, wind, phase, now)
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
