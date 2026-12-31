--!strict
-- Crea en el mundo las torres que calcula TowerGenerator. Lo usan el recorrido del Clásico y el de la Carrera.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local TowerGenerator = require(ReplicatedStorage.Shared.TowerGenerator)
local TowerStyle = require(script.Parent.TowerStyle)

local TowerBuilder = {}

function TowerBuilder.build(parent: Instance, data: TowerGenerator.TowerData, seed: number): { BasePart }
	-- Misma semilla por torre: si se borra y se vuelve a crear, queda igual
	local styleRng = Random.new(seed * 7 + data.index)
	local zone = TowerStyle.zone(data.index, styleRng)
	-- La tapa es donde se aterriza: es la única pieza que se llama Tower<n> y lleva los atributos
	local pieces, cap = TowerStyle.build(parent, data, zone)
	cap.Name = `Tower{data.index}`
	cap:SetAttribute("Index", data.index)
	cap:SetAttribute("TopY", data.center.Y)
	cap:SetAttribute("Floating", data.index >= Config.FloatingFromTower)
	cap:SetAttribute("Side", data.side)
	cap:SetAttribute("Sides", data.sides)
	cap:SetAttribute("Yaw", data.yaw)
	cap.Parent = parent
	return pieces
end

-- Lugar invisible donde se reaparece, sobre una tapa y mirando hacia `facing` (horizontal)
function TowerBuilder.makeSpawn(parent: Instance, name: string, top: Vector3, facing: Vector3): SpawnLocation
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = name
	spawn.Anchored = true
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.CanTouch = false
	spawn.Transparency = 1
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.AllowTeamChangeOnTouch = false
	spawn.Size = Vector3.new(6, 0.2, 6)
	local position = top - Vector3.new(0, 0.1, 0)
	spawn.CFrame = CFrame.lookAt(position, position + facing)
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal.Transparency = 1
	end
	spawn.Parent = parent
	return spawn
end

return TowerBuilder
