--!strict
-- Aspecto de las torres: ruinas de piedra hechas en Blender (assets/models/towers/TowerAssets.rbxm,
-- que en el juego queda en ServerStorage.TowerAssets). Cada zona del cielo cambia la textura y los
-- detalles: musgo de día, pasto seco al atardecer, nieve y carámbanos, hielo, y en el espacio ruinas
-- flotantes con cristales. Cerca del cambio de zona se mezclan un poco al azar.
--
-- Lo único con colisión son la tapa (donde se aterriza) y la columna de abajo. El resto es decoración.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)

type TowerData = TowerGenerator.TowerData

type Zone = {
	material: Enum.Material, -- de la tapa: define el sonido de los pasos
	plants: Color3?, -- color de la hiedra y las matas; nil si no hay
	ice: Color3?, -- color de los carámbanos; nil si no hay
}

local TowerStyle = {}

local ZONE_TOWERS = 25 -- una zona cada 25 torres (igual que el cielo)
local ZONE_JITTER = 3 -- cerca del cambio de zona, cada torre puede tomar el aspecto vecino
local BIG_SIDE = 7 -- tapas de este lado o más usan los modelos grandes
local HOLE_COLOR = Color3.fromRGB(34, 34, 40)
local CRYSTAL_COLOR = Color3.fromRGB(120, 210, 255)

local ZONES: { Zone } = {
	{ material = Enum.Material.Slate, plants = Color3.fromRGB(78, 118, 52) }, -- día
	{ material = Enum.Material.Slate, plants = Color3.fromRGB(150, 132, 66) }, -- atardecer
	{ material = Enum.Material.Snow, ice = Color3.fromRGB(220, 232, 246) }, -- anochecer
	{ material = Enum.Material.Glacier, ice = Color3.fromRGB(160, 205, 240) }, -- estratósfera
	{ material = Enum.Material.Basalt }, -- espacio
}

-- Zona de una torre (el rng hace que cerca del cambio de zona se mezclen)
function TowerStyle.zone(index: number, rng: Random): number
	local jittered = if index == 0 then 0 else index + rng:NextInteger(-ZONE_JITTER, ZONE_JITTER)
	local zone = math.clamp(math.floor(jittered / ZONE_TOWERS) + 1, 1, #ZONES)
	if index >= Config.FloatingFromTower then
		zone = #ZONES
	elseif zone == #ZONES then
		zone -= 1 -- las torres con pilar nunca usan el aspecto del espacio
	end
	return zone
end

local function modelName(data: TowerData): string
	local kind = if data.index >= Config.FloatingFromTower
		then "Flotante"
		elseif data.side >= BIG_SIDE then "Grande"
		else "Chica"
	return kind .. data.variant
end

-- Crea las piezas de una torre. Devuelve todas y, aparte, la tapa, que el llamador nombra y mete en
-- `parent` cuando terminó de ponerle sus atributos.
-- Con `uniform` también se agranda a lo alto: en una torre gigante (el lobby) las piedras quedarían estiradas.
function TowerStyle.build(
	parent: Instance,
	data: TowerData,
	zoneIndex: number,
	uniform: boolean?
): ({ BasePart }, BasePart)
	local assets = ServerStorage:WaitForChild("TowerAssets") :: Folder
	local template = (assets:FindFirstChild("Towers") :: Folder):FindFirstChild(modelName(data)) :: Model
	local looks = (assets:FindFirstChild("Appearances") :: Folder):FindFirstChild(`Zona{zoneIndex}`) :: Folder
	local wallLook = looks:FindFirstChild("Pared") :: SurfaceAppearance
	local topLook = looks:FindFirstChild("Tapa") :: SurfaceAppearance

	local zone = ZONES[zoneIndex]
	local scale = data.side / (template:GetAttribute("BaseSide") :: number)
	local scaleY = if uniform then scale else 1
	local origin = CFrame.new(data.center) * CFrame.Angles(0, data.yaw, 0)

	local pieces: { BasePart } = {}
	local cap: BasePart? = nil

	for _, source in template:GetChildren() do
		if not source:IsA("BasePart") then
			continue
		end
		local name = source.Name
		if (name == "Verde" and not zone.plants) or (name == "Hielo" and not zone.ice) then
			continue
		end

		local part = source:Clone()
		local offset = source.Position
		part.Size = source.Size * Vector3.new(scale, scaleY, scale)
		part.CFrame = origin
			* CFrame.new(offset.X * scale, offset.Y * scaleY, offset.Z * scale)
			* source.CFrame.Rotation
		part.CastShadow = name == "Cuerpo"

		if name == "Verde" and zone.plants then
			part.Color = zone.plants
		elseif name == "Hielo" and zone.ice then
			part.Color = zone.ice
			part.Material = Enum.Material.Glacier
		elseif name == "Huecos" then
			part.Color = HOLE_COLOR
		elseif name == "Cristales" then
			part.Color = CRYSTAL_COLOR
			part.Material = Enum.Material.Neon
		elseif name == "Corona" then
			topLook:Clone().Parent = part
		elseif name == "Cuerpo" or name == "Fuste" or name == "Cornisa" or name == "Cimiento" then
			wallLook:Clone().Parent = part
		end

		if name == "Tapa" then
			part.Material = zone.material
			cap = part
		else
			part.Name = `Tower{data.index}_{name}`
			part.Parent = parent
		end
		table.insert(pieces, part)
	end

	assert(cap, `el modelo {template.Name} no tiene Tapa`)
	return pieces, cap
end

return TowerStyle
