--!strict
-- Hace girar el remolino del portal. Se anima en cada cliente, y solo mientras el jugador está en el lobby.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local LobbyEffects = {}

type Spinner = { part: BasePart, center: CFrame, offset: CFrame, speed: number }

local localPlayer = Players.LocalPlayer
local spinners: { Spinner } = {}

local function addSpinner(instance: Instance)
	local speed = instance:GetAttribute("SpinSpeed")
	local center = instance:GetAttribute("SpinCenter")
	if instance:IsA("BasePart") and typeof(speed) == "number" and typeof(center) == "CFrame" then
		table.insert(
			spinners,
			{ part = instance, center = center, offset = center:ToObjectSpace(instance.CFrame), speed = speed }
		)
	end
end

function LobbyEffects.start()
	local lobby = workspace:WaitForChild("Lobby", 30)
	if not lobby then
		return
	end
	lobby.ChildAdded:Connect(addSpinner)
	for _, child in lobby:GetChildren() do
		addSpinner(child)
	end

	RunService.RenderStepped:Connect(function()
		if localPlayer:GetAttribute("Mode") ~= "lobby" then
			return
		end
		local now = os.clock()
		for _, spinner in spinners do
			local angle = (now * spinner.speed) % (2 * math.pi)
			spinner.part.CFrame = spinner.center * CFrame.Angles(0, 0, angle) * spinner.offset
		end
	end)
end

return LobbyEffects
