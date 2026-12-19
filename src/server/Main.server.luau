--!strict
-- Punto de entrada del servidor.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CourseService = require(script.Parent.CourseService)

Players.RespawnTime = Config.RespawnTime
CourseService.build()

-- Si alguien cae a la lava, pierde: se lo "mata" y reaparece en la torre 0.
-- La altura se revisa en el servidor, no se confía en el cliente.
task.spawn(function()
	while true do
		task.wait(0.1)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid and root and root:IsA("BasePart") and humanoid.Health > 0 then
				if root.Position.Y < Config.LavaKillY then
					humanoid.Health = 0
				end
			end
		end
	end
end)

print("[Server] Juego iniciado")
