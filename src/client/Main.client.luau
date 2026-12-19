--!strict
-- Punto de entrada del cliente (corre en la computadora o el celular de cada jugador).

local CrouchAnimator = require(script.Parent.CrouchAnimator)
local HudController = require(script.Parent.HudController)
local JumpController = require(script.Parent.JumpController)

CrouchAnimator.start()
HudController.start()
JumpController.start()

print("[Client] Listo")
