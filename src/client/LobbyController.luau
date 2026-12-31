--!strict
-- Lado del cliente del lobby: mueve al personaje cuando entra a un portal y muestra el botón para volver
-- (en el joystick, Y). Volver termina la partida, así que hay que tocarlo dos veces.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CinematicPlayer = require(script.Parent.CinematicPlayer)
local JumpController = require(script.Parent.JumpController)
local ScoreboardController = require(script.Parent.ScoreboardController)

local LobbyController = {}

local CONFIRM_TIME = 2.5 -- segundos para el segundo toque
local BUTTON_TEXT = "Lobby"
local CONFIRM_TEXT = "¿Salir?"

local localPlayer = Players.LocalPlayer

function LobbyController.start()
	local returnRemote = Remotes.get("ReturnToLobby")
	local confirmToken = 0
	local confirming = false
	local button: TextButton

	local function stopConfirming()
		confirmToken += 1
		confirming = false
		button.Text = BUTTON_TEXT
	end

	local function press()
		if localPlayer:GetAttribute("Mode") == "lobby" then
			return
		end
		if confirming then
			stopConfirming()
			returnRemote:FireServer()
			return
		end
		confirming = true
		confirmToken += 1
		local token = confirmToken
		button.Text = CONFIRM_TEXT
		task.delay(CONFIRM_TIME, function()
			if token == confirmToken then
				stopConfirming()
			end
		end)
	end

	button = ScoreboardController.addButton("Lobby", BUTTON_TEXT, 84, press)

	local function onModeChanged()
		button.Visible = localPlayer:GetAttribute("Mode") ~= "lobby"
		stopConfirming()
	end
	localPlayer:GetAttributeChangedSignal("Mode"):Connect(onModeChanged)
	onModeChanged()

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.KeyCode == Enum.KeyCode.ButtonY and not processed then
			press()
		end
	end)

	-- Al volver al lobby, la cámara arranca detrás del personaje para que se vean los portales. En la carrera
	-- también, tanto en la largada como en los puntos de control: así ya se mira hacia la torre siguiente.
	-- La primera vez no hace falta: la acomoda la intro.
	localPlayer.CharacterAdded:Connect(function(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		RunService.RenderStepped:Wait() -- que la cámara de Roblox ya esté siguiendo al personaje nuevo
		RunService.RenderStepped:Wait()
		local camera = workspace.CurrentCamera
		if
			not root
			or not root:IsA("BasePart")
			or not camera
			or localPlayer:GetAttribute("Mode") == "classic"
			or CinematicPlayer.isPlaying()
		then
			return
		end
		local focus = root.Position + Vector3.new(0, 1.5, 0)
		camera.CFrame = CFrame.lookAt(focus - root.CFrame.LookVector * 12 + Vector3.new(0, 3, 0), focus)
	end)

	Remotes.get("Teleport").OnClientEvent:Connect(function(target: unknown)
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if typeof(target) ~= "CFrame" or not character or not root or not root:IsA("BasePart") then
			return
		end
		character:PivotTo(target)
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		JumpController.reset()
	end)
end

return LobbyController
