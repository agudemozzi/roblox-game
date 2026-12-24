--!strict
-- La forma de las tapas: polígonos regulares. El área siempre es lado², igual que el cuadrado de antes,
-- así la dificultad no cambia. Las usan el generador, el chequeo de aterrizaje y el armado de las torres,
-- para que lo que se ve como piso sea lo mismo que cuenta como piso.
--
-- Sin giro (yaw = 0), un vértice apunta hacia +X: así vienen los modelos de assets/models/towers.

local TowerShapes = {}

-- Cantidad de lados de cada variante de modelo (Grande1, Grande2, Grande3, etc.)
TowerShapes.SIDES = table.freeze({ 12, 10, 8 })

-- Radio hasta los vértices
function TowerShapes.circumradius(side: number, sides: number): number
	return side * math.sqrt(2 / (sides * math.sin(2 * math.pi / sides)))
end

local function apothem(side: number, sides: number): number
	return TowerShapes.circumradius(side, sides) * math.cos(math.pi / sides)
end

-- Distancia del centro al borde en la dirección `dir` (horizontal)
function TowerShapes.radius(side: number, sides: number, yaw: number, dir: Vector3): number
	local localDir = CFrame.Angles(0, yaw, 0):VectorToObjectSpace(dir)
	local sector = 2 * math.pi / sides
	local angle = math.atan2(localDir.Z, localDir.X) % sector
	return apothem(side, sides) / math.cos(angle - sector / 2)
end

-- Cuánto queda `offset` (desde el centro de la tapa) afuera del borde. Negativo si está adentro.
function TowerShapes.distanceOutside(offset: Vector3, side: number, sides: number, yaw: number): number
	local point = CFrame.Angles(0, yaw, 0):VectorToObjectSpace(offset)
	local sector = 2 * math.pi / sides
	local furthest = -math.huge
	for i = 0, sides - 1 do
		local angle = (i + 0.5) * sector
		furthest = math.max(furthest, point.X * math.cos(angle) + point.Z * math.sin(angle))
	end
	return furthest - apothem(side, sides)
end

function TowerShapes.vertices(center: Vector3, side: number, sides: number, yaw: number): { Vector3 }
	local rotation = CFrame.Angles(0, yaw, 0)
	local radius = TowerShapes.circumradius(side, sides)
	local points = {}
	for i = 0, sides - 1 do
		local angle = i * 2 * math.pi / sides
		table.insert(
			points,
			center + rotation:VectorToWorldSpace(Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius)
		)
	end
	return points
end

-- ¿Se superponen dos polígonos convexos vistos desde arriba? (teorema del eje separador)
function TowerShapes.overlap(a: { Vector3 }, b: { Vector3 }): boolean
	for _, polygon in { a, b } do
		for i, point in polygon do
			local edge = polygon[i % #polygon + 1] - point
			local axis = Vector3.new(-edge.Z, 0, edge.X)
			local minA, maxA, minB, maxB = math.huge, -math.huge, math.huge, -math.huge
			for _, vertex in a do
				local d = axis:Dot(vertex)
				minA, maxA = math.min(minA, d), math.max(maxA, d)
			end
			for _, vertex in b do
				local d = axis:Dot(vertex)
				minB, maxB = math.min(minB, d), math.max(maxB, d)
			end
			if maxA <= minB or maxB <= minA then
				return false
			end
		end
	end
	return true
end

return TowerShapes
