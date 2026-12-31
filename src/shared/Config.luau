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
	-- Las poses y sus tiempos están en src/client/JumpPoses.luau
	CrouchStretchTime = 0.25, -- segundos que tarda en estirarse si deja de cargar sin saltar

	FallPoseDelay = 0.3, -- segundos cayendo (sin haber saltado) para empezar a manotear
	FallMissDepth = 2, -- studs por debajo de donde saltó: si no ve una torre donde caer, ya manotea
	CrouchBendSign = 1, -- poner -1 si las piernas se doblan para el lado equivocado
	ChargeShakeThreshold = 0.98, -- desde esta carga el personaje tiembla
	ChargeShakeAmplitude = 0.05, -- studs

	-- Aterrizaje
	LandingLookAhead = 0.6, -- segundos de trayectoria que se miran para preparar las piernas
	LandingFullSpeed = 72, -- studs/s de caída con los que la flexión es completa
	LandingMinStrength = 0.3, -- flexión mínima en los saltitos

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
	CloudDepth = 35, -- las nubes de cada jugador quedan esta cantidad de studs debajo de su torre actual
	CloudTop = 10, -- lo más alto que puede llegar la niebla por encima de su nivel
	CloudClearance = 8, -- studs libres, como mínimo, entre la niebla y la tapa de las próximas torres
	CloudLookAhead = 3, -- cuántas torres por delante se miran para que la niebla no las tape
	CloudKillMargin = 12, -- perdés si bajás esta cantidad de studs por debajo de tus nubes
	-- Caída al perder: más larga cuanto más alto (ver Fall.luau)
	-- Cada zona del cielo que subiste (una cada FallZoneTowers torres) agrega FallSecondsPerZone de caída
	HelmetFromTower = 74, -- al llegar acá (la torre antes de la estratósfera) se pone el casco
	HelmetCinematicDelay = 1.0, -- segundos: el casco aparece cuando en la cinemática tiene las manos arriba
	HelmetSizeRatio = 1.7, -- casco propio (assets/models/helmet): tamaño respecto de la cabeza
	HelmetHeightOffset = 0.05, -- y cuánto más arriba (fracción de su tamaño) queda respecto de la cara
	-- Giro del casco propio, en grados (probar de a 90: 90, 180, -90)
	HelmetPitch = 0, -- hacia adelante/atrás (si queda boca arriba o mirando al cielo)
	HelmetYaw = -90, -- hacia los costados (si el visor mira para otro lado)
	HelmetRoll = 0, -- de costado (si queda de cabeza o inclinado a un lado)
	FloatingFromTower = 100, -- desde acá (el espacio) las torres no tienen pilar: son rocas flotantes
	FallSecondsPerZone = 1.3,
	FallZoneTowers = 25,
	FallFullDepthTower = 100, -- desde el espacio la caída ya no se alarga más
	FallLostDepth = 14, -- si bajás esto por debajo de tu torre sin tocar nada, ya perdiste: arranca la caída
	FallTerminalSpeed = 110, -- studs/s: velocidad máxima de caída
	FallFovBoost = 18, -- grados de campo visual extra al caer desde muy alto
	CloudParticleRate = 0.6, -- partículas por segundo de cada emisor de niebla (bajar si el celular anda lento)

	-- Sonidos: IDs de Roblox ("rbxassetid://123..."). Vacío = sin sonido.
	-- Los archivos están en assets/sounds: subirlos con Asset Manager > Bulk Import y pegar los IDs.
	BonusSoundIds = {
		[2] = "rbxassetid://95368008842352",
		[3] = "rbxassetid://87891950354965",
		[4] = "rbxassetid://79327552976744",
		[5] = "rbxassetid://124515717174471",
	} :: { [number]: string },

	-- Puntos
	TowerEdgeMargin = 1.5, -- studs que el centro del personaje puede quedar afuera de la tapa, parado en el borde
	MaxSkip = 5, -- máximo de torres que cuenta un solo salto
	AnnounceMinTowers = 3, -- desde cuántas torres en un salto se avisa en el chat a todos

	-- Lobby (el tamaño y los portales salen del modelo: src/server/LobbyLayout.luau)
	LobbyDistance = 125, -- studs entre su centro y la torre 0: tiene que quedar fuera del alcance de un salto

	LobbyBoardOffset = Vector3.new(28.5, 0, 0.5), -- dónde va el cartel de récords (entre los dos pedestales)

	-- Carrera
	RaceMinPlayers = 2, -- anotados que hacen falta para que arranque
	RaceCountdown = 20, -- segundos desde que hay suficientes anotados hasta la largada
	RaceHoldTime = 3, -- segundos quietos en la largada (el 3, 2, 1)
	RaceDuration = 300, -- segundos de carrera, como máximo
	RaceFinishGrace = 30, -- y cuando llega el primero, los demás tienen esto para terminar
	RaceResultsTime = 8, -- segundos que se ven los resultados antes de volver al lobby
	RaceGoalTower = 50,
	RaceCheckpointEvery = 10, -- igual que RestEvery: el punto de control cae en las torres de descanso
	RaceDistance = 1000, -- studs entre la torre 0 del Clásico y la largada, para el lado del lobby

	-- Otros jugadores cerca, durante la partida
	NearbyTransparency = 0.7, -- 0 = se ven normales, 1 = invisibles
	NearbyFadeStart = 6, -- studs: más cerca que esto, transparencia completa
	NearbyFadeEnd = 14, -- y a partir de esto se ven normales

	-- Recorrido
	StartTowerSide = 12,
	TowersAhead = 15, -- torres que se mantienen creadas por delante de cada jugador
	TowersBehind = 3, -- y por detrás
	DifficultyMaxTower = 100, -- a partir de esta torre (la llegada al espacio) la dificultad no sube más
	MinTowerTop = 15,
	MaxTowerTop = 60,
	MinEdgeGap = 4, -- studs mínimos entre los bordes de dos torres seguidas
	ReachFraction = 0.85, -- cuánto del alcance máximo se usa como distancia máxima entre bordes
	StumbleSafeFraction = 0.8, -- por encima de esto hace falta carga máxima: la tapa debe ser más grande
	ClimbPerTower = 0.8, -- cuánto sube por torre la banda de alturas: el recorrido asciende de a poco
	MaxHeadingDegrees = 60, -- cuánto se puede desviar el recorrido respecto de la dirección inicial

	-- Dificultad: valores en la torre 0 (Easy) y en DifficultyMaxTower (Hard)
	-- Hueco entre bordes: va de MinEdgeGap a esta fracción del alcance máximo (que depende del desnivel)
	GapMaxEasy = 0.45,
	GapMaxHard = 0.85, -- no puede pasar de ReachFraction
	GapVariety = 0.3, -- cada hueco difiere del anterior al menos en esta fracción del rango posible
	HeightMinEasy = -2, -- desnivel respecto de la torre anterior, en studs
	HeightMaxEasy = 2,
	HeightMinHard = -12,
	HeightMaxHard = 10,
	SideEasy = 10, -- lado de la tapa
	SideHard = 6, -- ninguna tapa es más chica que esto
	LongJumpFrom = 0.4, -- si el hueco pasa de esta fracción del alcance, la tapa se agranda de a poco...
	LongJumpExtraSide = 1.5, -- ...hasta sumar estos studs de lado en el salto más largo (ReachFraction)
	RestEvery = 10, -- cada cuántas torres hay una de descanso
	RestExtraSide = 2, -- studs de lado que suma la torre de descanso (sin pasar de SideEasy)
	TurnEasy = 15, -- giro máximo entre torres, en grados
	TurnHard = 60,
}

return table.freeze(Config)
