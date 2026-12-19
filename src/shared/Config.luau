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

	-- Recorrido
	StartTowerSide = 12,
	TowersAhead = 15, -- torres que se mantienen creadas por delante de cada jugador
	TowersBehind = 3, -- y por detrás
	DifficultyMaxTower = 60, -- a partir de esta torre la dificultad no sube más
	MinTowerTop = 15,
	MaxTowerTop = 60,
	MinEdgeGap = 4, -- studs mínimos entre los bordes de dos torres seguidas
	ReachFraction = 0.85, -- cuánto del alcance máximo se usa como distancia máxima entre bordes
	StumbleSafeFraction = 0.8, -- por encima de esto hace falta carga máxima: la tapa debe ser más grande
	MaxHeadingDegrees = 60, -- cuánto se puede desviar el recorrido respecto de la dirección inicial

	-- Dificultad: valores en la torre 0 (Easy) y en DifficultyMaxTower (Hard)
	DistMinEasy = 14, -- distancia entre centros, en studs
	DistMaxEasy = 22,
	DistMinHard = 22,
	DistMaxHard = 48,
	HeightMinEasy = -2, -- desnivel respecto de la torre anterior, en studs
	HeightMaxEasy = 2,
	HeightMinHard = -12,
	HeightMaxHard = 10,
	SideEasy = 10, -- lado de la tapa
	SideHard = 4,
	TurnEasy = 15, -- giro máximo entre torres, en grados
	TurnHard = 60,
}

return table.freeze(Config)
