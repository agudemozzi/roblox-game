--!strict
-- Funciones puras de la física del salto. No tocan el juego, solo hacen cuentas.

local Config = require(script.Parent.Config)

local JumpPhysics = {}

local function launchAngle(): number
	return math.rad(Config.LaunchAngleDegrees)
end

-- Convierte la carga (0 a 1) en velocidad de lanzamiento.
function JumpPhysics.chargeToSpeed(charge: number): number
	local c = math.clamp(charge, 0, 1)
	return Config.MinLaunchSpeed + (Config.MaxLaunchSpeed - Config.MinLaunchSpeed) * c
end

-- Velocidad inicial (vector) para una carga y una dirección horizontal dadas.
function JumpPhysics.launchVelocity(charge: number, direction: Vector3): Vector3
	local speed = JumpPhysics.chargeToSpeed(charge)
	local theta = launchAngle()
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude < 1e-4 then
		flat = -Vector3.zAxis
	else
		flat = flat.Unit
	end
	return flat * (speed * math.cos(theta)) + Vector3.yAxis * (speed * math.sin(theta))
end

-- Alcance horizontal teórico para una velocidad dada y un desnivel
-- (positivo si el destino está más alto). Devuelve nil si no llega a esa altura.
function JumpPhysics.maxRange(speed: number, heightDelta: number): number?
	local g = workspace.Gravity
	local theta = launchAngle()
	local vy = speed * math.sin(theta)
	local vx = speed * math.cos(theta)
	local disc = vy * vy - 2 * g * heightDelta
	if disc < 0 then
		return nil
	end
	local flightTime = (vy + math.sqrt(disc)) / g
	return vx * flightTime
end

return JumpPhysics
