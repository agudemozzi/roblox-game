--!strict
-- El lobby: una plataforma de piedra detrás de la torre 0, donde aparecen los jugadores al entrar.
-- Tiene un portal por modo de juego. Está en el mismo servidor que los recorridos, así que se pasa de uno
-- a otro sin pantalla de carga. Queda demasiado lejos de la torre 0 como para llegar saltando.
--
-- El fondo de la plataforma (lado -Z) está libre a propósito: ahí van el cartel de récords y la tienda.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerShapes = require(ReplicatedStorage.Shared.TowerShapes)
local TowerStyle = require(script.Parent.TowerStyle)

export type PortalMode = "classic"

type PortalInfo = {
	title: string,
	subtitle: string,
	color: Color3,
	x: number, -- hacia qué costado está: mirando a los portales (+Z), +X queda a la izquierda
	mode: PortalMode?, -- nil: todavía no se puede entrar
}

local LobbyService = {}

local STONE_COLOR = Color3.fromRGB(128, 122, 112)
local PORTAL_WIDTH = 6 -- hueco por donde se pasa
local PORTAL_HEIGHT = 8
local PILLAR = 1.4 -- grosor de los pilares y del dintel
local PORTAL_DEPTH = 1.5 -- a cuántos studs del plano del portal se activa

local PORTALS: { PortalInfo } = {
	{
		title = "CLÁSICO",
		subtitle = "Llegá lo más lejos que puedas",
		color = Color3.fromRGB(90, 200, 255),
		x = 7,
		mode = "classic",
	},
	{
		title = "CARRERA",
		subtitle = "Próximamente",
		color = Color3.fromRGB(120, 120, 130),
		x = -7,
	},
}

local center = Vector3.new(0, Config.TowerTopY, -Config.LobbyDistance)
local spawnLocation: SpawnLocation? = nil
local entrances: { { frame: CFrame, mode: PortalMode } } = {}

local function stone(parent: Instance, size: Vector3, frame: CFrame)
	local part = Instance.new("Part")
	part.Name = "Piedra"
	part.Anchored = true
	part.Material = Enum.Material.Slate
	part.Color = STONE_COLOR
	part.Size = size
	part.CFrame = frame
	part.Parent = parent
end

local function makeText(parent: Instance, text: string, y: number, height: number, color: Color3)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0, y)
	label.Size = UDim2.fromScale(1, height)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = parent
end

local function makePortal(parent: Instance, info: PortalInfo)
	local model = Instance.new("Model")
	model.Name = `Portal_{info.title}`
	-- Apoyado en el piso, mirando hacia el centro de la plataforma
	local position = center + Vector3.new(info.x, 0, Config.LobbyPortalOffset)
	local base = CFrame.lookAt(position, Vector3.new(center.X, position.Y, center.Z))

	local pillarX = (PORTAL_WIDTH + PILLAR) / 2
	for _, x in { -pillarX, pillarX } do
		stone(model, Vector3.new(PILLAR, PORTAL_HEIGHT, PILLAR), base * CFrame.new(x, PORTAL_HEIGHT / 2, 0))
	end
	stone(
		model,
		Vector3.new(PORTAL_WIDTH + PILLAR * 2 + 0.8, PILLAR, PILLAR + 0.4),
		base * CFrame.new(0, PORTAL_HEIGHT + PILLAR / 2, 0)
	)

	local pane = Instance.new("Part")
	pane.Name = "Luz"
	pane.Anchored = true
	pane.CanCollide = info.mode == nil -- el que no está listo no deja pasar
	pane.CanTouch = false
	pane.CastShadow = false
	pane.Material = if info.mode then Enum.Material.Neon else Enum.Material.Slate
	pane.Color = info.color
	pane.Transparency = if info.mode then 0.45 else 0.3
	pane.Size = Vector3.new(PORTAL_WIDTH, PORTAL_HEIGHT, 0.3)
	pane.CFrame = base * CFrame.new(0, PORTAL_HEIGHT / 2, 0)
	pane.Parent = model
	if info.mode then
		local light = Instance.new("PointLight")
		light.Color = info.color
		light.Range = 14
		light.Brightness = 1.5
		light.Parent = pane
		table.insert(entrances, { frame = base, mode = info.mode })
	end

	local sign = Instance.new("BillboardGui")
	sign.Name = "Cartel"
	sign.Size = UDim2.fromScale(9, 2.6) -- en studs
	sign.StudsOffsetWorldSpace = Vector3.new(0, PORTAL_HEIGHT / 2 + PILLAR + 1.8, 0)
	sign.MaxDistance = 90
	makeText(sign, info.title, 0, 0.62, if info.mode then Color3.new(1, 1, 1) else Color3.fromRGB(190, 190, 195))
	makeText(sign, info.subtitle, 0.64, 0.34, Color3.fromRGB(255, 220, 90))
	sign.Parent = pane

	model.Parent = parent
end

function LobbyService.build()
	local folder = Instance.new("Folder")
	folder.Name = "Lobby"

	-- La misma ruina que las primeras torres, pero gigante
	local _, cap = TowerStyle.build(folder, {
		index = -1,
		center = center,
		side = Config.LobbySide,
		sides = TowerShapes.SIDES[1],
		variant = 1,
		yaw = 0,
		heading = 0,
		gap = 0,
	}, 1, true)
	cap.Name = "LobbyCap"
	cap:SetAttribute("TopY", center.Y)
	cap.Parent = folder

	for _, info in PORTALS do
		makePortal(folder, info)
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.CanTouch = false
	spawn.Transparency = 1
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(10, 0.2, 10)
	spawn.CFrame = CFrame.new(center - Vector3.new(0, 0.1, 4)) * CFrame.Angles(0, math.pi, 0) -- mirando a los portales
	spawn.Parent = folder
	spawnLocation = spawn

	folder.Parent = workspace
end

function LobbyService.getSpawn(): SpawnLocation?
	return spawnLocation
end

-- Modo del portal que está atravesando alguien parado en `position`, o nil
function LobbyService.portalAt(position: Vector3): PortalMode?
	for _, entrance in entrances do
		local point = entrance.frame:PointToObjectSpace(position)
		if
			math.abs(point.X) < PORTAL_WIDTH / 2
			and math.abs(point.Z) < PORTAL_DEPTH
			and point.Y > 0
			and point.Y < PORTAL_HEIGHT
		then
			return entrance.mode
		end
	end
	return nil
end

return LobbyService
