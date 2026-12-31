--!strict
-- Punto de entrada del cliente (corre en la computadora o el celular de cada jugador).
-- Cada sistema arranca por separado: si uno falla (por ejemplo, un modelo de nube roto),
-- los demás siguen funcionando y el error queda en la salida.

local JumpController = require(script.Parent.JumpController)
local PoseAnimator = require(script.Parent.PoseAnimator)
local HudController = require(script.Parent.HudController)
local ScoreboardController = require(script.Parent.ScoreboardController)
local LobbyController = require(script.Parent.LobbyController)
local RaceHud = require(script.Parent.RaceHud)
local LobbyEffects = require(script.Parent.LobbyEffects)
local NearbyFade = require(script.Parent.NearbyFade)
local CloudController = require(script.Parent.CloudController)
local EnvironmentController = require(script.Parent.EnvironmentController)
local FallController = require(script.Parent.FallController)
local CinematicPlayer = require(script.Parent.CinematicPlayer)
local Cinematics = require(script.Parent.Cinematics)

local function startSafely(name: string, start: () -> ())
	task.spawn(function()
		local ok, err = pcall(start)
		if not ok then
			warn(`[Client] {name} no pudo arrancar: {err}`)
		end
	end)
end

startSafely("JumpController", JumpController.start)
startSafely("PoseAnimator", PoseAnimator.start)
startSafely("HudController", HudController.start)
startSafely("ScoreboardController", ScoreboardController.start)
startSafely("LobbyController", LobbyController.start)
startSafely("RaceHud", RaceHud.start)
startSafely("LobbyEffects", LobbyEffects.start)
startSafely("NearbyFade", NearbyFade.start)
startSafely("CloudController", CloudController.start)
startSafely("EnvironmentController", EnvironmentController.start)
startSafely("FallController", FallController.start)
startSafely("CinematicPlayer", CinematicPlayer.start)
startSafely("Cinematics", Cinematics.start)

print("[Client] Listo")
