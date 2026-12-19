--!strict
-- Interfaz del jugador. En la Fase 1 solo hay una barra de carga (sin marcas de distancia).

local Players = game:GetService("Players")

local HudController = {}

local gui = Instance.new("ScreenGui")
gui.Name = "Hud"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

local barBack = Instance.new("Frame")
barBack.Name = "ChargeBar"
barBack.AnchorPoint = Vector2.new(0.5, 1)
barBack.Position = UDim2.new(0.5, 0, 1, -80)
barBack.Size = UDim2.new(0.35, 0, 0, 18)
barBack.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
barBack.BackgroundTransparency = 0.3
barBack.BorderSizePixel = 0
barBack.Visible = false
barBack.Parent = gui

local backCorner = Instance.new("UICorner")
backCorner.CornerRadius = UDim.new(0, 9)
backCorner.Parent = barBack

local barFill = Instance.new("Frame")
barFill.Name = "Fill"
barFill.Size = UDim2.fromScale(0, 1)
barFill.BorderSizePixel = 0
barFill.Parent = barBack

local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(0, 9)
fillCorner.Parent = barFill

gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

-- Muestra la barra con la carga actual (0 a 1), o la oculta si recibe nil.
function HudController.setCharge(charge: number?)
	if charge == nil then
		barBack.Visible = false
		return
	end
	local c = math.clamp(charge, 0, 1)
	barBack.Visible = true
	barFill.Size = UDim2.fromScale(c, 1)
	barFill.BackgroundColor3 = Color3.fromHSV(0.33 * (1 - c), 0.85, 0.95)
end

return HudController
