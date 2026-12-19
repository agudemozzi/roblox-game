--!strict
-- Punto de entrada del cliente (corre en la computadora o el celular de cada jugador).

local PoseAnimator = require(script.Parent.PoseAnimator)
local CloudController = require(script.Parent.CloudController)
local EnvironmentController = require(script.Parent.EnvironmentController)
local HudController = require(script.Parent.HudController)
local JumpController = require(script.Parent.JumpController)

PoseAnimator.start()
HudController.start()
CloudController.start()
EnvironmentController.start()
JumpController.start()

print("[Client] Listo")
