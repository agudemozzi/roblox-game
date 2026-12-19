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
