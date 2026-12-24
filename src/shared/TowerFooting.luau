--!strict
-- ¿El personaje está parado sobre la tapa de una torre? Lo usan el cliente (para avisar en qué torre
-- está) y el servidor (para validarlo), así los dos coinciden también en los bordes.

local Config = require(script.Parent.Config)
local TowerShapes = require(script.Parent.TowerShapes)

local TowerFooting = {}

local MIN_HEIGHT = -1 -- studs del centro del personaje respecto de la tapa
local MAX_HEIGHT = 6

-- `offset`: centro del personaje menos el centro de la tapa (a la altura de la superficie).
-- Devuelve nil si está parado sobre la tapa, o el motivo por el que no.
function TowerFooting.problem(offset: Vector3, side: number, sides: number, yaw: number): string?
	-- Con los pies en el borde, el centro del personaje queda un poco afuera de la tapa
	if TowerShapes.distanceOutside(offset, side, sides, yaw) > Config.TowerEdgeMargin then
		return string.format("fuera de la tapa (dx=%.1f dz=%.1f)", offset.X, offset.Z)
	end
	if offset.Y < MIN_HEIGHT or offset.Y > MAX_HEIGHT then
		return string.format("altura incorrecta (dy=%.1f)", offset.Y)
	end
	return nil
end

return TowerFooting
