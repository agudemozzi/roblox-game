--!strict
-- Crea de nuevo al personaje, que aparece en el RespawnLocation del jugador. Se usa para cambiarlo de lugar
-- sin que arrastre el salto, la caída ni el casco de la partida anterior.

local Respawn = {}

local loading: { [Player]: boolean } = {}

function Respawn.isLoading(player: Player): boolean
	return loading[player] == true
end

-- Vuelve cuando el personaje nuevo está listo
function Respawn.now(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if loading[player] or not humanoid or humanoid.Health <= 0 then
		return -- ya está por reaparecer
	end
	loading[player] = true
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	loading[player] = nil
	if not ok then
		warn(`[Respawn] {player.Name} no pudo reaparecer: {err}`)
	end
end

return Respawn
