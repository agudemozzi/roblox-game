--!strict
-- Genera las torres del recorrido. Son funciones puras: no crean partes, solo calculan datos.
-- Así se pueden probar de forma aislada (ver `verify`).

local Config = require(script.Parent.Config)
local JumpPhysics = require(script.Parent.JumpPhysics)

export type TowerData = {
	index: number,
	center: Vector3, -- centro de la tapa (la superficie donde se aterriza)
	side: number, -- lado de la tapa (cuadrada)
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

-- Distancia desde el centro de una tapa cuadrada hasta su borde, en la dirección `dir` (unitaria)
local function boxRadius(side: number, dir: Vector3): number
	return side / 2 / math.max(math.abs(dir.X), math.abs(dir.Z))
end

function TowerGenerator.first(): TowerData
	return {
		index = 0,
		center = Vector3.new(0, Config.TowerTopY, 0),
		side = Config.StartTowerSide,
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

	local side = lerp(Config.SideEasy, Config.SideHard, d)
	if gap > Config.StumbleSafeFraction * reach then
		-- Hace falta casi carga máxima, que trastabilla: la tapa tiene que dar lugar para eso
		side = math.max(side, Config.StumbleDistance + 2)
	end
	local distance = boxRadius(prev.side, dir) + boxRadius(side, dir) + gap

	return {
		index = index,
		center = Vector3.new(prev.center.X, topY, prev.center.Z) + dir * distance,
		side = side,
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
		local gap = flat.Magnitude - boxRadius(prev.side, dir) - boxRadius(tower.side, dir)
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
				local limit = (tower.side + other.side) / 2
				local dx = math.abs(tower.center.X - other.center.X)
				local dz = math.abs(tower.center.Z - other.center.Z)
				if dx < limit and dz < limit then
					return false, `torre {i}: se superpone con la torre {other.index}`
				end
			end
		end

		table.insert(towers, tower)
	end
	return true, nil
end

return TowerGenerator
