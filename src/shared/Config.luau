--!strict
-- Valores de configuración compartidos entre servidor y cliente.
-- Cambiá acá los números del juego en vez de tenerlos dispersos por el código.

local Config = {
	-- Monedas con las que arranca un jugador nuevo
	StartingCoins = 0,

	-- Cada cuántos segundos el servidor da monedas por estar conectado
	PassiveIncomeInterval = 10,

	-- Cuántas monedas da cada intervalo
	PassiveIncomeAmount = 1,
}

return table.freeze(Config)
