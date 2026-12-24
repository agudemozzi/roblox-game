--!strict
-- Genera las torres del recorrido. Son funciones puras: no crean partes, solo calculan datos.
-- Así se pueden probar de forma aislada (ver `verify`).

local Config = require(script.Parent.Config)
local JumpPhysics = require(script.Parent.JumpPhysics)
local TowerShapes = require(script.Parent.TowerShapes)

export type TowerData = {
	index: number,
	center: Vector3, -- centro de la tapa (la superficie donde se aterriza)
	side: number, -- tamaño de la tapa: raíz de su área
	sides: number, -- cantidad de lados de la tapa (polígono regular)
	variant: number, -- cuál de los modelos se usa
	yaw: number, -- giro de la torre en radianes
	heading: number, -- dirección del recorrido en radianes (0 = hacia +Z)
	gap: number, -- hueco entre el borde de la torre anterior y el de esta, en studs
}

local TowerGenerator = {}

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function direction(heading: number): Vector3
	return Vector3.new(math.sin(heading), 0, math.cos(heading))
end

-- Distancia desde el centro de la tapa hasta su borde, en la dirección `dir` (horizontal)
local function edgeRadius(tower: TowerData, dir: Vector3): number
	return TowerShapes.radius(tower.side, tower.sides, tower.yaw, dir)
end

function TowerGenerator.first(): TowerData
	return {
		index = 0,
		center = Vector3.new(0, Config.TowerTopY, 0),
		side = Config.StartTowerSide,
		sides = TowerShapes.SIDES[1],
		variant = 1,
		yaw = 0,
		heading = 0,
		gap = 0,
	}
end

function TowerGenerator.nextTower(rng: Random, index: number, prev: TowerData): TowerData
	local d = math.clamp(index / Config.DifficultyMaxTower, 0, 1)

	-- Dirección
	local maxTurn = math.rad(lerp(Config.TurnEasy, Config.TurnHard, d))
	local maxHeading = math.rad(Config.MaxHeadingDegrees)
	local heading = math.clamp(prev.heading + rng:NextNumber(-maxTurn, maxTurn), -maxHeading, maxHeading)
	local dir = direction(heading)

	-- Altura: la banda de alturas sube un poco con cada torre (el recorrido asciende)
	local climb = index * Config.ClimbPerTower
	local heightDelta = Config.ClimbPerTower
		+ rng:NextNumber(
			lerp(Config.HeightMinEasy, Config.HeightMinHard, d),
			lerp(Config.HeightMaxEasy, Config.HeightMaxHard, d)
		)
	local topY = math.clamp(prev.center.Y + heightDelta, Config.MinTowerTop + climb, Config.MaxTowerTop + climb)
	heightDelta = topY - prev.center.Y
	local range = JumpPhysics.maxRange(Config.MaxLaunchSpeed, heightDelta)
	if not range then
		-- No se llega a esa altura ni con carga máxima: se deja a la misma altura
		heightDelta = 0
		topY = prev.center.Y
		range = JumpPhysics.maxRange(Config.MaxLaunchSpeed, 0) :: number
	end
	local reach: number = range

	-- Hueco entre bordes: se sortea entre el mínimo y una fracción del alcance que crece con la dificultad.
	-- Para que no se repita, se vuelve a sortear si queda muy parecido al hueco anterior.
	local minGap = Config.MinEdgeGap
	local maxGap =
		math.max(minGap, math.min(lerp(Config.GapMaxEasy, Config.GapMaxHard, d), Config.ReachFraction) * reach)
	local minChange = Config.GapVariety * (maxGap - minGap)
	local gap = rng:NextNumber(minGap, maxGap)
	for _ = 1, 4 do
		if index == 1 or math.abs(gap - prev.gap) >= minChange then
			break
		end
		gap = rng:NextNumber(minGap, maxGap)
	end

	-- Tapa: se achica con la dificultad, pero se agranda en los saltos largos y en las torres de descanso
	local side = lerp(Config.SideEasy, Config.SideHard, d)
	local longJump = (gap / reach - Config.LongJumpFrom) / (Config.ReachFraction - Config.LongJumpFrom)
	side += Config.LongJumpExtraSide * math.clamp(longJump, 0, 1)
	if index % Config.RestEvery == 0 then
		side += Config.RestExtraSide
	end
	side = math.min(side, Config.SideEasy)
	if gap > Config.StumbleSafeFraction * reach then
		-- Hace falta casi carga máxima, que trastabilla: la tapa tiene que dar lugar para eso
		side = math.max(side, Config.StumbleDistance + 2)
	end
	local variant = rng:NextInteger(1, #TowerShapes.SIDES)
	local sides = TowerShapes.SIDES[variant]
	local yaw = rng:NextNumber(0, 2 * math.pi)
	local distance = edgeRadius(prev, dir) + TowerShapes.radius(side, sides, yaw, -dir) + gap

	return {
		index = index,
		center = Vector3.new(prev.center.X, topY, prev.center.Z) + dir * distance,
		side = side,
		sides = sides,
		variant = variant,
		yaw = yaw,
		heading = heading,
		gap = gap,
	}
end

-- Genera `count` torres con una semilla y comprueba que todas se puedan alcanzar y no se superpongan.
-- Devuelve true, o false con la descripción del primer problema.
function TowerGenerator.verify(count: number, seed: number): (boolean, string?)
	local rng = Random.new(seed)
	local towers = { TowerGenerator.first() }
	for i = 1, count do
		local prev = towers[#towers]
		local tower = TowerGenerator.nextTower(rng, i, prev)

		local heightDelta = tower.center.Y - prev.center.Y
		local range = JumpPhysics.maxRange(Config.MaxLaunchSpeed, heightDelta)
		if not range then
			return false, `torre {i}: no se llega a esa altura (desnivel {heightDelta})`
		end

		local offset = tower.center - prev.center
		local flat = Vector3.new(offset.X, 0, offset.Z)
		local dir = flat.Unit
		local gap = flat.Magnitude - edgeRadius(prev, dir) - edgeRadius(tower, -dir)
		if gap > Config.ReachFraction * range + 0.01 then
			return false, `torre {i}: demasiado lejos (borde a borde {gap}, alcance {range})`
		end
		if gap < Config.MinEdgeGap - 0.01 then
			return false, `torre {i}: demasiado cerca ({gap})`
		end
		local climb = i * Config.ClimbPerTower
		if tower.center.Y < Config.MinTowerTop + climb - 0.01 or tower.center.Y > Config.MaxTowerTop + climb + 0.01 then
			return false, `torre {i}: altura fuera de rango ({tower.center.Y})`
		end

		-- No se puede superponer con las 4 anteriores (en vista desde arriba)
		for back = 1, 4 do
			local other = towers[#towers + 1 - back]
			if other then
				local ground = Vector3.new(1, 0, 1)
				if
					TowerShapes.overlap(
						TowerShapes.vertices(tower.center * ground, tower.side, tower.sides, tower.yaw),
						TowerShapes.vertices(other.center * ground, other.side, other.sides, other.yaw)
					)
				then
					return false, `torre {i}: se superpone con la torre {other.index}`
				end
			end
		end

		table.insert(towers, tower)
	end
	return true, nil
end

return TowerGenerator
