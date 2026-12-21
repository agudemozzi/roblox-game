--!strict
-- Cuentas de la caída al perder. Las usan el servidor (para saber cuándo matar) y el cliente
-- (para los efectos), así los dos coinciden.
--
-- Cuanto más alto estás, más profunda es la caída: desde el espacio se cae varios segundos,
-- pasando por todas las zonas del cielo, hasta atravesar el mar de nubes.

local Config = require(script.Parent.Config)

local Fall = {}

-- Studs extra de caída según la torre actual (0 en las primeras torres)
-- Se calcula como tiempo: FallSecondsPerZone por cada zona del cielo, a la velocidad tope de caída.
-- Así, desde el espacio se tarda lo mismo en cruzar cada zona hasta llegar al día.
function Fall.extraDepth(towerIndex: number): number
	local zones = math.clamp(towerIndex, 0, Config.FallFullDepthTower) / Config.FallZoneTowers
	return zones * Config.FallSecondsPerZone * Config.FallTerminalSpeed
end

-- La profundidad extra más grande posible (desde el espacio)
function Fall.maxExtraDepth(): number
	return Fall.extraDepth(Config.FallFullDepthTower)
end

-- Altura a la que el jugador pierde, para una torre con la tapa a `topY`
function Fall.killY(topY: number, towerIndex: number): number
	return topY - Config.CloudDepth - Config.CloudKillMargin - Fall.extraDepth(towerIndex)
end

return Fall
