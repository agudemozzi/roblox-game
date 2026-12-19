--!strict
-- Punto de entrada del cliente (corre en la computadora de cada jugador).

local Players = game:GetService("Players")

local player = Players.LocalPlayer

print(`[Client] Hola, {player.DisplayName}!`)
