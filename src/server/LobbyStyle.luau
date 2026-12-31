--!strict
-- Color y material de cada malla del lobby (assets/models/lobby). El modelo se importa sin colores: cada
-- malla es de un solo material y se reconoce por su nombre.

type Look = { color: Color3, material: Enum.Material, shadow: boolean? }

local rgb = Color3.fromRGB
local Material = Enum.Material

local LobbyStyle: { [string]: Look } = {
	-- Piso
	Losa1 = { color = rgb(150, 150, 147), material = Material.Slate },
	Losa2 = { color = rgb(136, 137, 136), material = Material.Slate },
	Losa3 = { color = rgb(122, 124, 125), material = Material.Slate },
	Junta = { color = rgb(78, 80, 72), material = Material.Ground },
	EmblemaClaro = { color = rgb(158, 158, 153), material = Material.Slate },
	EmblemaMedio = { color = rgb(130, 131, 130), material = Material.Slate },
	EmblemaOscuro = { color = rgb(104, 106, 109), material = Material.Slate },
	Cesped1 = { color = rgb(88, 122, 56), material = Material.Grass },
	Cesped2 = { color = rgb(104, 142, 64), material = Material.Grass },
	-- Bloques: muros, portales, columnas, bancos
	Piedra1 = { color = rgb(142, 142, 139), material = Material.Slate, shadow = true },
	Piedra2 = { color = rgb(127, 128, 127), material = Material.Slate, shadow = true },
	Piedra3 = { color = rgb(112, 114, 116), material = Material.Slate, shadow = true },
	Sello1 = { color = rgb(98, 99, 102), material = Material.Slate },
	Sello2 = { color = rgb(84, 86, 90), material = Material.Slate },
	-- Plantas
	Pasto = { color = rgb(74, 116, 46), material = Material.SmoothPlastic },
	Hiedra1 = { color = rgb(84, 132, 52), material = Material.SmoothPlastic },
	Hiedra2 = { color = rgb(62, 106, 42), material = Material.SmoothPlastic },
	-- Portales
	RunasActivas = { color = rgb(80, 215, 255), material = Material.Neon },
	RunasApagadas = { color = rgb(120, 150, 158), material = Material.Slate },
	EnergiaFondo = { color = rgb(30, 90, 175), material = Material.Neon },
	EnergiaA = { color = rgb(50, 155, 225), material = Material.Neon },
	EnergiaB = { color = rgb(130, 225, 255), material = Material.Neon },
	-- Braseros
	Bronce = { color = rgb(120, 100, 82), material = Material.Metal },
	Hierro = { color = rgb(60, 56, 54), material = Material.Metal },
	Brasas = { color = rgb(255, 120, 30), material = Material.Neon },
	-- Pared de abajo: lleva la textura de las torres de la zona de día (ver LobbyService)
	Cuerpo = { color = rgb(255, 255, 255), material = Material.Slate, shadow = true },
	Fuste = { color = rgb(255, 255, 255), material = Material.Slate },
}

return LobbyStyle
