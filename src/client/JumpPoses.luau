--!strict
-- Poses del salto, traídas de Blender (Escritorio/animaciones-roblox/salto_generador.py).
-- Solo cuentas: este módulo no toca el juego. PoseAnimator aplica el resultado a las articulaciones.
--
-- Una pose es una lista de números ("canales"):
--   * ángulos en grados. lean* = inclinación hacia adelante; brazos y codos: positivo = hacia adelante
--   * distancias como fracción del largo de la pierna, así sirve para cualquier avatar R15
--   * las piernas se definen por dónde está el tobillo respecto de la cadera; las rodillas se calculan

local JumpPoses = {}

export type Pose = {
	leanHips: number,
	leanTorso: number,
	leanHead: number,
	shoulder: number,
	armOut: number, -- cuánto se separan los brazos del cuerpo
	elbow: number,
	leftForward: number, -- tobillo respecto de la cadera, hacia adelante
	rightForward: number,
	leftDown: number, -- y hacia abajo
	rightDown: number,
	rootUp: number, -- cuánto sube (o baja, si es negativo) la cadera
	rootForward: number,
	toe: number, -- negativo = punta del pie hacia abajo
}

export type Key = { time: number, pose: Pose }

local STAND = 0.995 -- parado, la pierna no queda del todo estirada
local CROUCH_DROP = 0.4 -- cuánto baja la cadera con carga máxima

-- Con los pies apoyados: la cadera baja `drop` y va `back` hacia atrás
local function planted(
	drop: number,
	back: number,
	hips: number,
	torso: number,
	head: number,
	shoulder: number,
	armOut: number,
	elbow: number
): Pose
	return {
		leanHips = hips,
		leanTorso = torso,
		leanHead = head,
		shoulder = shoulder,
		armOut = armOut,
		elbow = elbow,
		leftForward = back,
		rightForward = back,
		leftDown = STAND - drop,
		rightDown = STAND - drop,
		rootUp = -drop,
		rootForward = -back,
		toe = 0,
	}
end

local IDLE = planted(0, 0, 0, 0, 0, 0, 4, 10)

-- Agachado según la carga
local HALF = planted(0.2, 0.149, 18, 9, -14, -22, 8, 24)
local FULL = planted(CROUCH_DROP, 0.263, 36, 18, -38, -42, 12, 16)

-- En el aire
local TAKE_OFF: Pose = {
	leanHips = 17,
	leanTorso = 3,
	leanHead = -4,
	shoulder = 128,
	armOut = 8,
	elbow = 22,
	leftForward = -0.3,
	rightForward = -0.28,
	leftDown = 0.95,
	rightDown = 0.95,
	rootUp = 0,
	rootForward = 0,
	toe = -38,
}
local MID_AIR: Pose = {
	leanHips = 8,
	leanTorso = 2,
	leanHead = -4,
	shoulder = 140,
	armOut = 20,
	elbow = 30,
	leftForward = -0.36,
	rightForward = 0.2,
	leftDown = 0.8,
	rightDown = 0.86,
	rootUp = 0,
	rootForward = 0,
	toe = -22,
}
local PREPARE: Pose = {
	leanHips = 3,
	leanTorso = 8,
	leanHead = -8,
	shoulder = 78,
	armOut = 24,
	elbow = 22,
	leftForward = 0.16,
	rightForward = 0.24,
	leftDown = 0.94,
	rightDown = 0.94,
	rootUp = 0,
	rootForward = 0,
	toe = 8,
}
local TOUCH = planted(0.05, 0.08, 8, 6, -8, 66, 22, 22)

-- Aterrizaje
local IMPACT = planted(0.37, 0.24, 30, 14, -30, 46, 20, 30)
local ABSORB = planted(0.35, 0.229, 28, 12, -28, 22, 16, 26)
local RECOVER = planted(0.09, 0.051, 9, 4, -8, 12, 9, 24)
local OVERSHOOT = planted(0, -0.011, -2, -2, 2, 10, 6, 14)

-- Tiempos en segundos
local TAKE_OFF_AT = 0.1
local MID_AIR_AT = 0.32
local PREPARE_BEFORE = 0.17 -- antes de tocar el piso
local REFERENCE_AIR_TIME = 0.74 -- con menos tiempo en el aire, todo se acelera en proporción

JumpPoses.IDLE = IDLE
JumpPoses.LANDING_TIME = 0.85

function JumpPoses.lerp(a: Pose, b: Pose, t: number): Pose
	local result: any = {}
	for channel, value in a :: any do
		result[channel] = value + ((b :: any)[channel] - value) * t
	end
	return result
end

-- Curva suave que pasa por todas las poses sin pasarse de largo (Hermite monótona)
local function curve(keys: { Key }, channel: string, i: number, t: number): number
	local function value(k: number): number
		return (keys[k].pose :: any)[channel]
	end
	local function width(k: number): number
		return keys[k + 1].time - keys[k].time
	end
	local function slope(k: number): number
		return (value(k + 1) - value(k)) / width(k)
	end
	local function tangent(k: number): number
		if k == 1 or k == #keys then
			return 0
		end
		local before, after = slope(k - 1), slope(k)
		if before * after <= 0 then
			return 0
		end
		local w1 = 2 * width(k) + width(k - 1)
		local w2 = width(k) + 2 * width(k - 1)
		return (w1 + w2) / (w1 / before + w2 / after)
	end
	local h = width(i)
	local t2, t3 = t * t, t * t * t
	return (2 * t3 - 3 * t2 + 1) * value(i)
		+ (t3 - 2 * t2 + t) * h * tangent(i)
		+ (-2 * t3 + 3 * t2) * value(i + 1)
		+ (t3 - t2) * h * tangent(i + 1)
end

local function sample(keys: { Key }, time: number): Pose
	if time <= keys[1].time then
		return keys[1].pose
	end
	if time >= keys[#keys].time then
		return keys[#keys].pose
	end
	local i = 1
	while keys[i + 1].time <= time do
		i += 1
	end
	local t = (time - keys[i].time) / (keys[i + 1].time - keys[i].time)
	local result: any = {}
	for channel in IDLE :: any do
		result[channel] = curve(keys, channel, i, t)
	end
	return result
end

local CHARGE_KEYS: { Key } = {
	{ time = 0, pose = IDLE },
	{ time = 0.5, pose = HALF },
	{ time = 1, pose = FULL },
}

-- Agachado para una carga de 0 a 1. La cadera baja parejo con la carga: es la pista de la fuerza.
function JumpPoses.crouch(charge: number): Pose
	local pose = table.clone(sample(CHARGE_KEYS, charge))
	local drop = CROUCH_DROP * charge
	pose.leftDown = STAND - drop
	pose.rightDown = STAND - drop
	pose.rootUp = -drop
	return pose
end

-- En el aire, `time` segundos después de soltar desde la pose `from`.
-- `airTime` es cuánto va a durar el salto en total; si todavía no se sabe dónde cae, nil.
function JumpPoses.flight(from: Pose, time: number, airTime: number?): Pose
	local scale = if airTime then math.clamp(airTime / REFERENCE_AIR_TIME, 0.2, 1) else 1
	local size = 0.25 + 0.75 * scale -- en los saltitos los gestos también son más chicos
	local keys: { Key } = {
		{ time = 0, pose = from },
		{ time = TAKE_OFF_AT * scale, pose = JumpPoses.lerp(IDLE, TAKE_OFF, size) },
		{ time = MID_AIR_AT * scale, pose = JumpPoses.lerp(IDLE, MID_AIR, size) },
	}
	if airTime then
		local total = math.max(airTime, REFERENCE_AIR_TIME * scale)
		-- En saltos largos, sostiene la pose del aire hasta que falta poco para llegar
		local hold = total - (REFERENCE_AIR_TIME - MID_AIR_AT) * scale
		if hold > MID_AIR_AT * scale + 0.01 then
			table.insert(keys, { time = hold, pose = JumpPoses.lerp(IDLE, MID_AIR, size) })
		end
		table.insert(keys, { time = total - PREPARE_BEFORE * scale, pose = JumpPoses.lerp(IDLE, PREPARE, size) })
		table.insert(keys, { time = total, pose = JumpPoses.lerp(IDLE, TOUCH, size) })
	end
	return sample(keys, time)
end

-- Aterrizaje, `time` segundos después de tocar el piso. `strength` (0 a 1) = qué tan fuerte cayó.
function JumpPoses.landing(from: Pose, time: number, strength: number): Pose
	return sample({
		{ time = 0, pose = from },
		{ time = 0.12, pose = JumpPoses.lerp(IDLE, IMPACT, strength) },
		{ time = 0.2, pose = JumpPoses.lerp(IDLE, ABSORB, strength) },
		{ time = 0.42, pose = JumpPoses.lerp(IDLE, RECOVER, strength) },
		{ time = 0.6, pose = JumpPoses.lerp(IDLE, OVERSHOOT, strength) },
		{ time = JumpPoses.LANDING_TIME, pose = IDLE },
	}, time)
end

return JumpPoses
