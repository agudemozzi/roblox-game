--!strict
-- Valores de configuración compartidos entre servidor y cliente.
-- Todos los números del juego viven acá: se ajustan probando en Studio.

local Config = {
	-- Jugador
	WalkSpeed = 12, -- velocidad al caminar sobre la torre
	RespawnTime = 1.5, -- segundos hasta reaparecer después de caer

	-- Carga del salto
	ChargeTime = 1.0, -- segundos manteniendo apretado para llegar a carga máxima
	ChargeMaxSpeed = 1, -- studs/s: por encima de esto no se puede empezar a cargar
	ChargeTurnSpeed = 90, -- grados/s: giro en el lugar con A/D (o el joystick) mientras carga

	-- Agachado (pista visual de la carga)
	CrouchDepthRatio = 0.4, -- cuánto baja la cadera con carga máxima, como fracción del largo de la pierna
	CrouchTorsoLean = 0.25, -- radianes que se inclina el torso hacia adelante con carga máxima
	CrouchArmSwing = 60, -- grados que se tiran los brazos hacia atrás con carga máxima
	CrouchElbowBend = 35, -- grados que se doblan los codos con carga máxima
	CrouchStretchTime = 0.25, -- segundos que tarda en estirarse al soltar
	CrouchBendSign = 1, -- poner -1 si las piernas se doblan para el lado equivocado
	ChargeShakeThreshold = 0.98, -- desde esta carga el personaje tiembla
	ChargeShakeAmplitude = 0.05, -- studs

	-- Física del salto
	MinLaunchSpeed = 35,
	MaxLaunchSpeed = 110,
	LaunchAngleDegrees = 45,

	-- Control en el aire
	AirControlAccel = 30, -- studs/s^2 que empuja el input
	AirControlMaxDelta = 10, -- studs/s: tope del cambio total de velocidad horizontal por salto

	-- Trastabilleo al aterrizar con carga casi máxima
	StumbleThreshold = 0.95,
	StumbleDistance = 2.5, -- studs
	StumbleDuration = 0.35, -- segundos

	-- Mundo
	TowerTopY = 30,
	LavaSurfaceY = 0,
	LavaKillY = 4, -- si el HumanoidRootPart baja de esta altura, el jugador pierde

	-- Torres de prueba de la Fase 1 (distancia en studs desde el centro de la torre 0)
	StartTowerSide = 12,
	TestTowerSide = 8,
	TestTowerDistances = { 18, 30, 42, 54, 66 },
}

return table.freeze(Config)
