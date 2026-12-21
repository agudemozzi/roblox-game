--!strict
-- Casco de astronauta (burbuja de vidrio). Se lo pone el jugador al llegar a la torre anterior a la
-- estratósfera. Lo pone el servidor, así lo ven todos. Al morir el personaje se crea de nuevo sin casco.
--
-- Es un accesorio enganchado al centro de la cara: Roblox lo ubica solo en cualquier avatar y se
-- adapta al tamaño de la cabeza. Mientras lo lleva, se ocultan el pelo y los sombreros para que no
-- atraviesen el vidrio.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)

local HelmetService = {}

local HELMET_NAME = "SpaceHelmet"
local HIDDEN_TYPES = {
	[Enum.AccessoryType.Hat] = true,
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Face] = true,
}

local function makeHelmet(head: BasePart): Accessory
	local diameter = math.max(head.Size.X, head.Size.Y, head.Size.Z) * 1.75

	local accessory = Instance.new("Accessory")
	accessory.Name = HELMET_NAME

	local glass = Instance.new("Part")
	glass.Name = "Handle"
	glass.Shape = Enum.PartType.Ball
	glass.Size = Vector3.one * diameter
	glass.Material = Enum.Material.Glass
	glass.Color = Color3.fromRGB(200, 230, 255)
	glass.Transparency = 0.65
	glass.Reflectance = 0.15
	glass.CanCollide = false
	glass.CanQuery = false
	glass.CanTouch = false
	glass.Massless = true
	glass.CastShadow = false
	glass.Parent = accessory

	local attachment = Instance.new("Attachment")
	attachment.Name = "FaceCenterAttachment"
	attachment.Parent = glass

	-- Aro metálico en el cuello
	local ring = Instance.new("Part")
	ring.Name = "Ring"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(diameter * 0.12, diameter * 0.72, diameter * 0.72)
	ring.CFrame = glass.CFrame * CFrame.new(0, -diameter * 0.42, 0) * CFrame.Angles(0, 0, math.rad(90))
	ring.Material = Enum.Material.DiamondPlate
	ring.Color = Color3.fromRGB(210, 212, 220)
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Massless = true
	ring.Parent = accessory
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = glass
	weld.Part1 = ring
	weld.Parent = ring

	return accessory
end

local function hideHeadAccessories(character: Model)
	for _, child in character:GetChildren() do
		if child:IsA("Accessory") and child.Name ~= HELMET_NAME and HIDDEN_TYPES[child.AccessoryType] then
			local handle = child:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				handle.Transparency = 1
				for _, descendant in handle:GetDescendants() do
					if descendant:IsA("Decal") then
						descendant.Transparency = 1
					end
				end
			end
		end
	end
end

-- Se llama cada vez que cambia la torre del jugador
function HelmetService.update(player: Player, tower: number)
	if tower < Config.HelmetFromTower then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	if not character or not humanoid or humanoid.Health <= 0 or not head or not head:IsA("BasePart") then
		return
	end
	if character:FindFirstChild(HELMET_NAME) then
		return
	end

	local helmet = makeHelmet(head)
	local glass = helmet:FindFirstChild("Handle") :: Part
	local ring = helmet:FindFirstChild("Ring") :: Part
	local fullGlass = glass.Size
	local fullRing = ring.Size
	local ok, err = pcall(function()
		humanoid:AddAccessory(helmet)
	end)
	if not ok then
		warn(`[Helmet] no se pudo poner el casco: {err}`)
		helmet:Destroy()
		return
	end
	hideHeadAccessories(character)

	-- Aparece creciendo, con un pequeño rebote
	glass.Size = fullGlass * 0.2
	ring.Size = fullRing * 0.2
	local info = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(glass, info, { Size = fullGlass }):Play()
	TweenService:Create(ring, info, { Size = fullRing }):Play()
end

return HelmetService
