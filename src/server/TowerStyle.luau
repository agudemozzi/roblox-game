--!strict
-- Aspecto de las torres. Todo lo que crea este módulo es decoración: no tiene colisión ni se
-- detecta con rayos, así no cambia dónde se aterriza (eso lo decide la tapa, que arma CourseService).
--
-- Cada zona del cielo tiene su tema (pasto y piedra de día, tonos secos al atardecer, nieve,
-- hielo, roca del espacio con cristales). Cerca del cambio de zona se mezclan un poco al azar,
-- así la transición no es una línea recta.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)

type TowerData = TowerGenerator.TowerData

export type Theme = {
	topMaterial: Enum.Material,
	topColor: Color3,
	soilMaterial: Enum.Material,
	soilColor: Color3,
	stoneMaterial: Enum.Material,
	stoneColor: Color3,
	rockMaterial: Enum.Material,
	rockColor: Color3,
	crystalColor: Color3?,
}

local TowerStyle = {}

local ZONE_TOWERS = 25 -- una zona cada 25 torres (igual que el cielo)
local ZONE_JITTER = 3 -- cerca del cambio de zona, cada torre puede tomar el tema vecino
local PILLAR_LENGTH = 900 -- el pilar se pierde muy por debajo de las nubes: nunca se le ve la base
local ROCK_DEPTH = 45 -- las rocas pegadas al pilar llegan hasta acá abajo (después ya hay nubes)

local THEMES: { Theme } = {
	{ -- Día: pasto verde y piedra clara
		topMaterial = Enum.Material.Grass,
		topColor = Color3.fromRGB(86, 128, 58),
		soilMaterial = Enum.Material.Ground,
		soilColor = Color3.fromRGB(102, 78, 56),
		stoneMaterial = Enum.Material.Rock,
		stoneColor = Color3.fromRGB(128, 122, 112),
		rockMaterial = Enum.Material.Slate,
		rockColor = Color3.fromRGB(112, 108, 100),
	},
	{ -- Atardecer: pasto seco y piedra arenisca
		topMaterial = Enum.Material.Grass,
		topColor = Color3.fromRGB(150, 138, 72),
		soilMaterial = Enum.Material.Ground,
		soilColor = Color3.fromRGB(122, 82, 58),
		stoneMaterial = Enum.Material.Sandstone,
		stoneColor = Color3.fromRGB(168, 124, 92),
		rockMaterial = Enum.Material.Sandstone,
		rockColor = Color3.fromRGB(150, 108, 80),
	},
	{ -- Anochecer: nieve sobre piedra fría
		topMaterial = Enum.Material.Snow,
		topColor = Color3.fromRGB(226, 232, 240),
		soilMaterial = Enum.Material.Slate,
		soilColor = Color3.fromRGB(96, 100, 112),
		stoneMaterial = Enum.Material.Slate,
		stoneColor = Color3.fromRGB(88, 92, 106),
		rockMaterial = Enum.Material.Rock,
		rockColor = Color3.fromRGB(104, 108, 120),
	},
	{ -- Estratósfera: hielo y roca oscura
		topMaterial = Enum.Material.Glacier,
		topColor = Color3.fromRGB(168, 204, 230),
		soilMaterial = Enum.Material.Ice,
		soilColor = Color3.fromRGB(140, 180, 214),
		stoneMaterial = Enum.Material.Basalt,
		stoneColor = Color3.fromRGB(62, 66, 86),
		rockMaterial = Enum.Material.Glacier,
		rockColor = Color3.fromRGB(150, 190, 222),
	},
	{ -- Espacio: roca flotante con cristales que brillan
		topMaterial = Enum.Material.Basalt,
		topColor = Color3.fromRGB(96, 90, 108),
		soilMaterial = Enum.Material.Basalt,
		soilColor = Color3.fromRGB(70, 64, 82),
		stoneMaterial = Enum.Material.Basalt,
		stoneColor = Color3.fromRGB(70, 66, 82),
		rockMaterial = Enum.Material.Slate,
		rockColor = Color3.fromRGB(84, 78, 98),
		crystalColor = Color3.fromRGB(120, 210, 255),
	},
}

-- Tema de una torre (el rng hace que cerca del cambio de zona se mezclen)
function TowerStyle.theme(index: number, rng: Random): Theme
	local jittered = if index == 0 then 0 else index + rng:NextInteger(-ZONE_JITTER, ZONE_JITTER)
	local zone = math.clamp(math.floor(jittered / ZONE_TOWERS) + 1, 1, #THEMES)
	if index >= Config.FloatingFromTower then
		zone = #THEMES
	elseif zone == #THEMES then
		zone -= 1 -- las torres con pilar nunca usan el tema del espacio
	end
	return THEMES[zone]
end

local function decor(parent: Instance, pieces: { BasePart }, class: string?): Part
	local part = Instance.new((class or "Part") :: any) :: Part
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	table.insert(pieces, part)
	return part
end

-- Un poco de variación de color para que las piedras no sean todas idénticas
local function vary(color: Color3, rng: Random): Color3
	local f = rng:NextNumber(0.85, 1.12)
	return Color3.new(math.min(color.R * f, 1), math.min(color.G * f, 1), math.min(color.B * f, 1))
end

local function randomTilt(rng: Random): CFrame
	return CFrame.Angles(
		math.rad(rng:NextNumber(-25, 25)),
		rng:NextNumber(0, math.pi * 2),
		math.rad(rng:NextNumber(-25, 25))
	)
end

-- Rocas pegadas a los costados, entre `fromY` y `toY`, medio hundidas en la cara
local function addSideRocks(
	parent: Instance,
	pieces: { BasePart },
	data: TowerData,
	theme: Theme,
	rng: Random,
	width: number,
	fromY: number,
	toY: number,
	count: number
)
	local half = width / 2
	for _ = 1, count do
		local size =
			Vector3.new(width * rng:NextNumber(0.25, 0.5), rng:NextNumber(1.5, 4.5), width * rng:NextNumber(0.25, 0.5))
		local face = rng:NextInteger(1, 4)
		local along = rng:NextNumber(-half * 0.8, half * 0.8)
		local out = half + rng:NextNumber(-0.1, 0.25) * math.min(size.X, size.Z)
		local offset = if face == 1
			then Vector3.new(out, 0, along)
			elseif face == 2 then Vector3.new(-out, 0, along)
			elseif face == 3 then Vector3.new(along, 0, out)
			else Vector3.new(along, 0, -out)
		local y = rng:NextNumber(fromY, toY)

		local rock = decor(parent, pieces)
		rock.Name = `Tower{data.index}_Rock`
		rock.Size = size
		rock.CFrame = CFrame.new(data.center.X + offset.X, y, data.center.Z + offset.Z) * randomTilt(rng)
		rock.Material = theme.rockMaterial
		rock.Color = vary(theme.rockColor, rng)
		rock.CastShadow = false
	end
end

-- Cristales que brillan, saliendo en diagonal de los costados de una roca flotante
local function addCrystals(
	parent: Instance,
	pieces: { BasePart },
	data: TowerData,
	color: Color3,
	rng: Random,
	y: number
)
	local half = data.side / 2
	for _ = 1, rng:NextInteger(2, 4) do
		local angle = rng:NextNumber(0, math.pi * 2)
		local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local length = rng:NextNumber(1.5, 3.5)
		local base = data.center + dir * half * 0.7
		local crystal = decor(parent, pieces)
		crystal.Name = `Tower{data.index}_Crystal`
		crystal.Size = Vector3.new(0.5, length, 0.5)
		-- Apunta hacia afuera y hacia abajo
		local tilt = CFrame.lookAt(Vector3.zero, dir) * CFrame.Angles(math.rad(rng:NextNumber(-130, -100)), 0, 0)
		crystal.CFrame = CFrame.new(base.X, y + rng:NextNumber(-1.5, 0), base.Z) * tilt * CFrame.new(0, length / 2, 0)
		crystal.Material = Enum.Material.Neon
		crystal.Color = color
		crystal.CastShadow = false
	end
end

-- Crea todo lo que va debajo de la tapa. `capHeight` es el grosor de la tapa (que no se crea acá).
function TowerStyle.build(parent: Instance, data: TowerData, theme: Theme, rng: Random, capHeight: number): { BasePart }
	local pieces: { BasePart } = {}
	local topY = data.center.Y
	local underCap = topY - capHeight

	-- Borde de pasto (o nieve, hielo) que asoma apenas por el costado de la tapa
	local lip = decor(parent, pieces)
	lip.Name = `Tower{data.index}_Lip`
	lip.Size = Vector3.new(data.side + 0.5, 0.4, data.side + 0.5)
	lip.CFrame = CFrame.new(data.center.X, topY - 0.25, data.center.Z)
	lip.Material = theme.topMaterial
	lip.Color = theme.topColor

	-- Capa de tierra debajo del pasto
	local soil = decor(parent, pieces)
	soil.Name = `Tower{data.index}_Soil`
	soil.Size = Vector3.new(data.side + 0.3, 1.2, data.side + 0.3)
	soil.CFrame = CFrame.new(data.center.X, underCap - 0.6, data.center.Z)
	soil.CanCollide = true -- tapa el hueco entre la tapa y el pilar
	soil.Material = theme.soilMaterial
	soil.Color = theme.soilColor

	if data.index >= Config.FloatingFromTower then
		-- En el espacio: roca flotante que se va afinando hacia abajo
		local widths = { 1, 0.75, 0.45 }
		local heights = { 3, 3, 2.5 }
		local y = underCap - 1.2
		for i, factor in widths do
			local step = decor(parent, pieces)
			step.Name = `Tower{data.index}_Float{i}`
			step.Size = Vector3.new(data.side * factor, heights[i], data.side * factor)
			step.CFrame = CFrame.new(data.center.X, y - heights[i] / 2, data.center.Z)
				* CFrame.Angles(0, math.rad(rng:NextNumber(-20, 20)), 0)
			step.Material = theme.stoneMaterial
			step.Color = vary(theme.stoneColor, rng)
			y -= heights[i]
		end
		addSideRocks(parent, pieces, data, theme, rng, data.side * 0.8, y + 2, underCap - 1.5, rng:NextInteger(3, 5))
		local crystalColor = theme.crystalColor
		if crystalColor then
			addCrystals(parent, pieces, data, crystalColor, rng, underCap - 2)
		end
	else
		-- Pilar de piedra que baja hasta perderse en las nubes
		local bottomY = topY - PILLAR_LENGTH
		local height = underCap - 1.2 - bottomY
		local pillar = decor(parent, pieces)
		pillar.Name = `Tower{data.index}_Pillar`
		pillar.CanCollide = true -- si te chocás el costado, rebotás (no lo atravesás)
		pillar.Size = Vector3.new(data.side, height, data.side)
		pillar.CFrame = CFrame.new(data.center.X, bottomY + height / 2, data.center.Z)
		pillar.Material = theme.stoneMaterial
		pillar.Color = theme.stoneColor

		addSideRocks(
			parent,
			pieces,
			data,
			theme,
			rng,
			data.side,
			topY - ROCK_DEPTH,
			underCap - 2,
			rng:NextInteger(8, 12)
		)
	end

	return pieces
end

return TowerStyle
