--!strict
-- El recorrido en el que está jugando este jugador: el de la Carrera o el del Clásico (también en el lobby).

local Players = game:GetService("Players")

local ActiveCourse = {}

local localPlayer = Players.LocalPlayer

function ActiveCourse.get(): Instance?
	return workspace:FindFirstChild(if localPlayer:GetAttribute("Mode") == "race" then "RaceCourse" else "Course")
end

-- Altura de la tapa de una torre, o nil si todavía no existe
function ActiveCourse.towerTopY(index: number): number?
	local course = ActiveCourse.get()
	local cap = course and course:FindFirstChild(`Tower{index}`)
	local topY = cap and cap:GetAttribute("TopY")
	return if typeof(topY) == "number" then topY else nil
end

return ActiveCourse
