extends Node

signal character_changed(character_name: String, character_resource: Resource)
signal item_purchased(item_name: String)

var CHARACTERS: Dictionary = {
	"Robot": preload("res://entities/player/characters/Robot/Robot.tres"),
	"Blaze": preload("res://entities/player/characters/Blaze/Blaze.tres")
}

const LOCKED: Array[String] = ["Blaze"]

var CURRENT_CHARACTER: String
var INDEX: int = 0


func is_locked(character_name: String) -> bool:
	return LOCKED.has(character_name)


func select(character_name: String) -> void:
	var names: Array = CHARACTERS.keys()
	INDEX = maxi(names.find(character_name), 0)
	CURRENT_CHARACTER = names[INDEX]

func load_to_current_character() -> void:
	CURRENT_CHARACTER = CHARACTERS.keys()[INDEX]
	var character_resource: Resource = CHARACTERS[CURRENT_CHARACTER]
	character_changed.emit(CURRENT_CHARACTER, character_resource)
	
func navigate_left() -> void:
	INDEX -= 1
	if INDEX < 0:
		INDEX = CHARACTERS.size() - 1
	load_to_current_character()

func navigate_right() -> void:
	INDEX += 1
	if INDEX >= CHARACTERS.size():
		INDEX = 0
	load_to_current_character()
