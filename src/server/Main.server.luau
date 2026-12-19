--!strict
-- Punto de entrada del servidor.
-- Crea la tabla de "leaderstats" (lo que se ve arriba a la derecha) y da monedas pasivas.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = Config.StartingCoins
	coins.Parent = leaderstats

	leaderstats.Parent = player
end

Players.PlayerAdded:Connect(onPlayerAdded)
-- Por si algún jugador entró antes de que corriera este script (pasa en Studio)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

-- Ingreso pasivo: cada cierto tiempo, todos los jugadores ganan monedas
task.spawn(function()
	while true do
		task.wait(Config.PassiveIncomeInterval)
		for _, player in Players:GetPlayers() do
			local leaderstats = player:FindFirstChild("leaderstats")
			local coins = leaderstats and leaderstats:FindFirstChild("Coins")
			if coins and coins:IsA("IntValue") then
				coins.Value += Config.PassiveIncomeAmount
			end
		end
	end
end)

print("[Server] Juego iniciado")
