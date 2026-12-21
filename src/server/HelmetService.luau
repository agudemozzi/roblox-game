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

local function stripPart(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
end

-- Casco a partir de un modelo propio (ReplicatedStorage.HelmetAssets, de assets/models/helmet).
-- Acepta un Accessory tal cual, o una pieza / modelo que se convierte en accesorio y se escala a la cabeza.
local function makeHelmetFromAsset(template: Instance, head: BasePart): Accessory?
	local clone = template:Clone()
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BaseScript") or descendant:IsA("ModuleScript") then
			descendant:Destroy()
		end
	end

	if clone:IsA("Accessory") then
		clone.Name = HELMET_NAME
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				stripPart(descendant)
			end
		end
		return clone
	end

	-- Pieza suelta o modelo: la pieza más grande pasa a ser el Handle y el resto se suelda a ella
	local model: Model
	if clone:IsA("Model") then
		model = clone
	elseif clone:IsA("BasePart") then
		model = Instance.new("Model")
		clone.Parent = model
	else
		clone:Destroy()
		return nil
	end
	local parts: { BasePart } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end
	if #parts == 0 then
		model:Destroy()
		return nil
	end

	-- Escalar para que el casco mida un poco más que la cabeza
	local _, boxSize = model:GetBoundingBox()
	local target = math.max(head.Size.X, head.Size.Y, head.Size.Z) * Config.HelmetSizeRatio
	model:ScaleTo(model:GetScale() * target / math.max(boxSize.X, boxSize.Y, boxSize.Z, 0.01))
	local boxCFrame = model:GetBoundingBox()

	table.sort(parts, function(a, b)
		return a.Size.Magnitude > b.Size.Magnitude
	end)
	local handle = parts[1]
	local accessory = Instance.new("Accessory")
	accessory.Name = HELMET_NAME
	for _, part in parts do
		stripPart(part)
		for _, joint in part:GetChildren() do
			if joint:IsA("JointInstance") or joint:IsA("WeldConstraint") then
				joint:Destroy()
			end
		end
		if part ~= handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		end
	end
	for _, part in parts do
		part.Parent = accessory
	end
	handle.Name = "Handle"
	-- El centro del modelo queda en el centro de la cara (con el ajuste de altura de Config)
	local attachment = Instance.new("Attachment")
	attachment.Name = "FaceCenterAttachment"
	local point = boxCFrame.Position + Vector3.new(0, -Config.HelmetHeightOffset * target, 0)
	attachment.CFrame = handle.CFrame:ToObjectSpace(
		CFrame.new(point)
			* CFrame.Angles(math.rad(Config.HelmetPitch), math.rad(Config.HelmetYaw), math.rad(Config.HelmetRoll))
	)
	attachment.Parent = handle
	model:Destroy()
	return accessory
end

local function pickTemplate(): Instance?
	local folder = ReplicatedStorage:FindFirstChild("HelmetAssets")
	if not folder then
		return nil
	end
	for _, child in folder:GetChildren() do
		if child:IsA("Accessory") or child:IsA("Model") or child:IsA("BasePart") then
			return child
		end
	end
	return nil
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

local function putOn(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	if not character or not humanoid or humanoid.Health <= 0 or not head or not head:IsA("BasePart") then
		return
	end
	if character:FindFirstChild(HELMET_NAME) then
		return
	end

	local helmet: Accessory? = nil
	local template = pickTemplate()
	if template then
		local built, result = pcall(makeHelmetFromAsset, template, head)
		if built and result then
			helmet = result
		else
			warn(`[Helmet] no se pudo usar el modelo {template.Name}: {result}. Uso la burbuja.`)
		end
	end
	if not helmet then
		helmet = makeHelmet(head)
	end
	local finalHelmet = helmet :: Accessory

	-- Partes para la animación de aparición
	local sizes: { [BasePart]: Vector3 } = {}
	for _, descendant in finalHelmet:GetDescendants() do
		if descendant:IsA("BasePart") then
			sizes[descendant] = descendant.Size
		end
	end
	local ok, err = pcall(function()
		humanoid:AddAccessory(finalHelmet)
	end)
	if not ok then
		warn(`[Helmet] no se pudo poner el casco: {err}`)
		finalHelmet:Destroy()
		return
	end
	hideHeadAccessories(character)

	-- La burbuja aparece creciendo, con un pequeño rebote. (A los modelos propios no se les achica:
	-- si tienen varias piezas, se desarmaría mientras crece.)
	if finalHelmet:FindFirstChild("Ring") then
		local info = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		for part, full in sizes do
			part.Size = full * 0.2
			TweenService:Create(part, info, { Size = full }):Play()
		end
	end
end

-- Se llama cada vez que cambia la torre del jugador. Con `delay`, el casco aparece unos instantes
-- después: es el momento de la cinemática en que el personaje tiene las manos arriba.
function HelmetService.update(player: Player, tower: number, delay: number?)
	if tower < Config.HelmetFromTower then
		return
	end
	local character = player.Character
	if delay and delay > 0 then
		task.delay(delay, function()
			if player.Character == character then
				putOn(player)
			end
		end)
	else
		putOn(player)
	end
end

return HelmetService
