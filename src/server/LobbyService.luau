--!strict
-- El lobby: una plataforma de piedra detrás de la torre 0, donde aparecen los jugadores al entrar.
-- Tiene un portal por modo de juego. Está en el mismo servidor que los recorridos, así que se pasa de uno
-- a otro sin pantalla de carga. Queda demasiado lejos de la torre 0 como para llegar saltando.
--
-- El modelo se hace con assets/models/lobby/kit_lobby.py y en el juego queda en ServerStorage.LobbyAssets.
-- Las mallas son solo decoración: lo que se pisa y lo que frena son partes invisibles, con las medidas de
-- LobbyLayout. A la izquierda va el cartel de récords; la derecha queda libre para la tienda.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local LobbyLayout = require(script.Parent.LobbyLayout)
local LobbyStyle = require(script.Parent.LobbyStyle)

export type PortalMode = "classic" | "race"

local LobbyService = {}

local FLOOR_THICKNESS = 4
local PORTAL_DEPTH = 1.5 -- a cuántos studs del plano del portal se activa
local PORTAL_HEIGHT = LobbyLayout.PortalSpring + LobbyLayout.PortalWidth / 2
local RACE_PORTAL_DEPTH = 3 -- el de carrera no se atraviesa: alcanza con pararse adelante
local SIGN_HEIGHT = 14.6 -- del cartel, sobre la base del portal
local SWIRL_HEIGHT = 4.9 -- centro del remolino, sobre la base del portal
-- Mallas que giran en cada cliente (LobbyEffects) y a qué velocidad, en radianes por segundo
local SPIN = { EnergiaA = 0.5, EnergiaB = 0.85 }

-- En el modelo, el arco de la derecha viene tapiado y con las runas apagadas. Es el de la Carrera: no se ponen
-- las piedras del medio, se encienden las runas y se copia el remolino del otro, en naranja.
local SEALED_STONES = { Sello1 = true, Sello2 = true }
local RACE_COLORS = {
	RunasApagadas = Color3.fromRGB(255, 170, 60),
	EnergiaFondo = Color3.fromRGB(190, 60, 20),
	EnergiaA = Color3.fromRGB(240, 120, 30),
	EnergiaB = Color3.fromRGB(255, 205, 90),
}

local origin = CFrame.new(0, Config.TowerTopY, -Config.LobbyDistance)
local spawnLocation: SpawnLocation? = nil

local function invisiblePart(name: string, size: Vector3, frame: CFrame, solid: boolean): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Transparency = 1
	part.CanCollide = solid
	part.CanQuery = solid
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Slate -- define el sonido de los pasos
	part.Size = size
	part.CFrame = frame
	return part
end

local function placeSwirl(part: BasePart, portal: CFrame, offset: CFrame, speed: number)
	local center = origin * portal * CFrame.new(0, SWIRL_HEIGHT, 0)
	part.CFrame = center * offset
	part:SetAttribute("SpinSpeed", speed)
	part:SetAttribute("SpinCenter", center)
end

local function buildModel(parent: Instance)
	local template = ServerStorage:FindFirstChild("LobbyAssets")
	if not template then
		warn("[Lobby] falta ServerStorage.LobbyAssets (assets/models/lobby/LobbyAssets.rbxm): solo hay piso")
		return
	end
	local towerLooks = (ServerStorage:WaitForChild("TowerAssets") :: any).Appearances.Zona1

	for _, source in template:GetDescendants() do
		local look = LobbyStyle[source.Name]
		if not source:IsA("BasePart") or not look or SEALED_STONES[source.Name] then
			continue
		end
		local part = source:Clone()
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = look.shadow == true
		part.Color = look.color
		part.Material = look.material
		if source.Name == "Cuerpo" or source.Name == "Fuste" then
			towerLooks.Pared:Clone().Parent = part
		end

		local raceColor = RACE_COLORS[source.Name]
		if source.Name == "RunasApagadas" then
			part.Color = raceColor
			part.Material = Enum.Material.Neon
		end

		local spin = SPIN[source.Name]
		if spin then
			-- El remolino se modela apoyado en el origen: va al centro de cada portal
			placeSwirl(part, LobbyLayout.ActivePortal, source.CFrame, spin)
			local copy = part:Clone()
			copy.Color = raceColor
			placeSwirl(copy, LobbyLayout.SealedPortal, source.CFrame, spin)
			copy.Parent = parent
		else
			part.CFrame = origin * source.CFrame
			if source.Name == "EnergiaFondo" then
				local copy = part:Clone()
				copy.Color = raceColor
				copy.CFrame = origin * LobbyLayout.SealedPortal * LobbyLayout.ActivePortal:ToObjectSpace(source.CFrame)
				copy.Parent = parent
			end
		end
		part.Parent = parent
	end
end

local function buildCollisions(parent: Instance)
	-- El piso es un polígono regular: se arma con un rectángulo por cada par de lados opuestos
	local sides = LobbyLayout.Sides
	local width = 2 * LobbyLayout.Radius * math.sin(math.pi / sides)
	local length = 2 * LobbyLayout.Radius * math.cos(math.pi / sides)
	for i = 0, sides / 2 - 1 do
		local yaw = (i + 0.5) * 2 * math.pi / sides
		local floor = invisiblePart(
			if i == 0 then "LobbyCap" else "Piso",
			Vector3.new(length, FLOOR_THICKNESS, width),
			origin * CFrame.Angles(0, yaw, 0) * CFrame.new(0, -FLOOR_THICKNESS / 2, 0),
			true
		)
		floor:SetAttribute("TopY", origin.Y)
		floor.Parent = parent
	end
	for _, box in LobbyLayout.Boxes do
		local frame = CFrame.new(box.x, box.y, box.z) * CFrame.Angles(0, box.yaw, 0) * CFrame.Angles(box.pitch, 0, 0)
		invisiblePart("Colision", Vector3.new(box.w, box.h, box.d), origin * frame, true).Parent = parent
	end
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

local function makeSign(parent: Instance, portal: CFrame, title: string, subtitle: string, color: Color3)
	local anchor = invisiblePart("CartelPortal", Vector3.one, origin * portal * CFrame.new(0, SIGN_HEIGHT, 0), false)
	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromScale(11, 3.2) -- en studs
	sign.MaxDistance = 130
	makeText(sign, title, 0, 0.62, color)
	makeText(sign, subtitle, 0.64, 0.34, Color3.fromRGB(255, 220, 90))
	sign.Parent = anchor
	anchor.Parent = parent
end

local function makeLight(parent: Instance, frame: CFrame, color: Color3, range: number): Part
	local anchor = invisiblePart("Luz", Vector3.one, frame, false)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = 1.5
	light.Parent = anchor
	anchor.Parent = parent
	return anchor
end

function LobbyService.build()
	local folder = Instance.new("Folder")
	folder.Name = "Lobby"

	buildModel(folder)
	buildCollisions(folder)

	local active, sealed = LobbyLayout.ActivePortal, LobbyLayout.SealedPortal
	makeSign(folder, active, "CLÁSICO", "Llegá lo más lejos que puedas", Color3.new(1, 1, 1))
	makeSign(folder, sealed, "CARRERA", `El primero en llegar a la torre {Config.RaceGoalTower}`, Color3.new(1, 1, 1))
	makeLight(folder, origin * active * CFrame.new(0, SWIRL_HEIGHT, 2.5), Color3.fromRGB(90, 200, 255), 18)
	makeLight(folder, origin * sealed * CFrame.new(0, SWIRL_HEIGHT, 2.5), Color3.fromRGB(255, 150, 60), 18)

	for _, position in LobbyLayout.Braziers do
		local anchor = makeLight(folder, origin * CFrame.new(position), Color3.fromRGB(255, 160, 80), 16)
		local fire = Instance.new("Fire")
		fire.Size = 4
		fire.Heat = 7
		fire.Parent = anchor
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
	spawn.Size = Vector3.new(12, 0.2, 10)
	spawn.CFrame = origin * CFrame.new(0, -0.1, -9) * CFrame.Angles(0, math.pi, 0) -- mirando a los portales
	spawn.Parent = folder
	spawnLocation = spawn

	folder.Parent = workspace
end

function LobbyService.getSpawn(): SpawnLocation?
	return spawnLocation
end

local function inPortal(position: Vector3, portal: CFrame, depth: number): boolean
	local point = (origin * portal):PointToObjectSpace(position)
	return math.abs(point.X) < LobbyLayout.PortalWidth / 2
		and math.abs(point.Z) < depth
		and point.Y > 0
		and point.Y < PORTAL_HEIGHT
end

-- Modo del portal en el que está alguien parado en `position`, o nil
function LobbyService.portalAt(position: Vector3): PortalMode?
	if inPortal(position, LobbyLayout.ActivePortal, PORTAL_DEPTH) then
		return "classic"
	elseif inPortal(position, LobbyLayout.SealedPortal, RACE_PORTAL_DEPTH) then
		return "race"
	end
	return nil
end

return LobbyService
