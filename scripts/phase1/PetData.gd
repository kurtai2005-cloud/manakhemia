class_name PetData
extends Resource
## One community pet. Stats stay on the existing axes: satiety is 餓 inverted,
## mood is 舒服, stamina is 累 inverted. Hunter is stored and unused.

@export var id := ""
@export var pet_name := ""
@export var color_tint := Color.WHITE
@export var traits: PackedStringArray = PackedStringArray()
@export var role := "free"
@export var satiety := 70.0
@export var mood := 70.0
@export var stamina := 70.0
@export var parents_ids: PackedStringArray = PackedStringArray()
@export var age_stage := "幼年"
@export var generation := 1
@export var lane := 0.0


func trait_key() -> String:
	if traits.is_empty():
		return "lazy"
	return str(traits[0])


func hunger() -> int:
	return int(round(clampf(100.0 - satiety, 0.0, 100.0)))


func comfort() -> int:
	return int(round(clampf(mood, 0.0, 100.0)))


func tired() -> int:
	return int(round(clampf(100.0 - stamina, 0.0, 100.0)))
