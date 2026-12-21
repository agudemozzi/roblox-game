--!strict
-- Reproduce escenas cortas de cámara (cinemáticas). Cada escena es una función `update(t, dt)` que
-- mueve la cámara y devuelve true cuando terminó. Mientras corre:
--   * la cámara la maneja la escena (CameraType Scriptable);
--   * aparecen franjas negras arriba y abajo, tipo película;
--   * un toque, clic, Espacio o el botón A la saltean;
--   * con `freeze`, el personaje no camina ni salta.
-- Al terminar, la cámara vuelve al jugador con una transición suave.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

local CinematicPlayer = {}

export type Scene = {
	update: (t: number, dt: number) -> boolean,
	onEnd: ((skipped: boolean) -> ())?,
	freeze: boolean?,
}

local BIND_NAME = "Cinematic"
local BAR_HEIGHT = 0.11 -- fracción de la pantalla que ocupa cada franja
local RETURN_TIME = 0.45 -- segundos de transición al devolver la cámara

local localPlayer = Players.LocalPlayer
local playing: Scene? = nil
local startedAt = 0
local skipRequested = false
local topBar: Frame
local bottomBar: Frame
local hint: TextLabel
local returnFrom: CFrame? = nil
local returnStart = 0

local function setBars(visible: boolean)
	if not topBar then
		return
	end
	local info = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local height = if visible then BAR_HEIGHT else 0
	TweenService:Create(topBar, info, { Size = UDim2.fromScale(1, height) }):Play()
	TweenService:Create(bottomBar, info, { Size = UDim2.fromScale(1, height) }):Play()
	TweenService:Create(hint, info, { TextTransparency = if visible then 0.35 else 1 }):Play()
end

local function humanoid(): Humanoid?
	local character = localPlayer.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function finish(skipped: boolean)
	local scene = playing
	if not scene then
		return
	end
	playing = nil
	RunService:UnbindFromRenderStep(BIND_NAME)
	setBars(false)

	local camera = workspace.CurrentCamera
	if camera then
		returnFrom = camera.CFrame
		returnStart = os.clock()
		camera.CameraType = Enum.CameraType.Custom
		local hum = humanoid()
		if hum then
			camera.CameraSubject = hum
		end
	end
	if scene.freeze then
		local hum = humanoid()
		if hum and hum.Health > 0 then
			hum.WalkSpeed = Config.WalkSpeed
			hum.AutoRotate = true
		end
	end
	local onEnd = scene.onEnd
	if onEnd then
		task.spawn(onEnd, skipped)
	end
end

-- ¿Hay una cinemática corriendo? (JumpController no deja cargar el salto)
function CinematicPlayer.isPlaying(): boolean
	return playing ~= nil
end

-- Arranca una escena. Si ya había una, se corta la anterior.
function CinematicPlayer.play(scene: Scene)
	if playing then
		finish(true)
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	playing = scene
	startedAt = os.clock()
	skipRequested = false
	returnFrom = nil
	camera.CameraType = Enum.CameraType.Scriptable
	setBars(true)

	if scene.freeze then
		local hum = humanoid()
		if hum then
			hum.WalkSpeed = 0
			hum.AutoRotate = false
		end
	end

	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		if playing ~= scene then
			return
		end
		local ok, done = pcall(scene.update, os.clock() - startedAt, dt)
		if not ok then
			warn(`[Cinematic] error en la escena: {done}`)
			finish(true)
		elseif skipRequested then
			finish(true)
		elseif done then
			finish(false)
		end
	end)
end

-- Corta la escena actual (por ejemplo, si el personaje murió)
function CinematicPlayer.stop()
	finish(true)
end

function CinematicPlayer.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Cinematic"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5
	local function bar(anchorY: number): Frame
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0, anchorY)
		frame.Position = UDim2.fromScale(0, anchorY)
		frame.Size = UDim2.fromScale(1, 0)
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.Parent = gui
		return frame
	end
	topBar = bar(0)
	bottomBar = bar(1)
	hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(1, 1)
	hint.Position = UDim2.new(1, -16, 1, -8)
	hint.Size = UDim2.fromScale(0.3, 0.04)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamMedium
	hint.TextColor3 = Color3.new(1, 1, 1)
	hint.TextScaled = true
	hint.TextXAlignment = Enum.TextXAlignment.Right
	hint.TextTransparency = 1
	hint.Text = if UserInputService.TouchEnabled then "Tocá para saltear" else "Clic o Espacio para saltear"
	hint.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	UserInputService.InputBegan:Connect(function(input: InputObject)
		if not playing then
			return
		end
		local kind = input.UserInputType
		if
			kind == Enum.UserInputType.Touch
			or kind == Enum.UserInputType.MouseButton1
			or input.KeyCode == Enum.KeyCode.Space
			or input.KeyCode == Enum.KeyCode.ButtonA
		then
			skipRequested = true
		end
	end)

	-- Transición suave de vuelta a la cámara normal
	RunService:BindToRenderStep("CinematicReturn", Enum.RenderPriority.Camera.Value + 2, function()
		local from = returnFrom
		local camera = workspace.CurrentCamera
		if not from or not camera then
			return
		end
		local t = (os.clock() - returnStart) / RETURN_TIME
		if t >= 1 then
			returnFrom = nil
			return
		end
		local eased = 1 - (1 - t) * (1 - t)
		camera.CFrame = from:Lerp(camera.CFrame, eased)
	end)

	localPlayer.CharacterAdded:Connect(function()
		CinematicPlayer.stop()
	end)
end

return CinematicPlayer
