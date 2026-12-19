--!strict
-- Agachado procedural: cuanto más carga el salto, más se agacha el personaje.
--
-- Funciona con avatares R15 modificando el Transform de las articulaciones (sin assets de animación).
-- Las articulaciones pueden ser Motor6D (rig clásico) o AnimationConstraint (rig con la
-- "Avatar Joint Upgrade" de Roblox, que hoy es el default). Ambas tienen Transform.
-- Esos cambios no se replican, así que cada cliente anima a todos los personajes:
--   * el propio, con la carga local (setLocalCharge)
--   * los demás, con el atributo "ChargeStartedAt" que fija el servidor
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

local CrouchAnimator = {}

local localPlayer = Players.LocalPlayer
local localCharge = 0

local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any
local retryAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local displayed: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local posed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function findMotor(character: Model, name: string): Joint?
	for _, descendant in character:GetDescendants() do
		if descendant.Name == name and (descendant:IsA("AnimationConstraint") or descendant:IsA("Motor6D")) then
			return descendant
		end
	end
	return nil
end

local function setTransform(joint: Joint, cframe: CFrame)
	local anyJoint: any = joint
	anyJoint.Transform = cframe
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
				"[Crouch] avatar R15 listo para %s (muslo %.2f, pantorrilla %.2f)",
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
				`[Crouch] no se puede agachar a {character.Name}: RigType={rigType}, faltan [{table.concat(
					missing,
					", "
				)}]. Hace falta R15 (Game Settings > Avatar > R15, y Guardar).`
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

local function applyPose(rig: Rig, amount: number, now: number)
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
	for _, motor in rig.hips do
		setTransform(motor, CFrame.Angles(sign * a, 0, 0))
	end
	for _, motor in rig.knees do
		setTransform(motor, CFrame.Angles(-sign * (a + b), 0, 0))
	end
	for _, motor in rig.ankles do
		setTransform(motor, CFrame.Angles(sign * b, 0, 0))
	end
	-- Brazos hacia atrás con los codos doblados, como tomando impulso
	for _, motor in rig.shoulders do
		setTransform(motor, CFrame.Angles(-sign * math.rad(Config.CrouchArmSwing) * amount, 0, 0))
	end
	for _, motor in rig.elbows do
		setTransform(motor, CFrame.Angles(sign * math.rad(Config.CrouchElbowBend) * amount, 0, 0))
	end
end

local function targetCharge(player: Player, character: Model): number
	if player == localPlayer then
		return localCharge
	end
	local startedAt = character:GetAttribute("ChargeStartedAt")
	if typeof(startedAt) == "number" then
		return math.clamp((workspace:GetServerTimeNow() - startedAt) / Config.ChargeTime, 0, 1)
	end
	return 0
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

		if current > 0.001 then
			local rig = getRig(character, now)
			if rig then
				applyPose(rig, current, now)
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
function CrouchAnimator.setLocalCharge(charge: number)
	localCharge = math.clamp(charge, 0, 1)
end

function CrouchAnimator.start()
	-- El Animator escribe los Transform justo antes de PreSimulation; si los cambiamos acá,
	-- nuestra pose es la que usa la física y la que se dibuja. (En RenderStepped se pisaba.)
	RunService.PreSimulation:Connect(onStep)
end

return CrouchAnimator
