extends Label

func _process(_delta: float) -> void:
	text = "???" if Store.is_locked(Store.CURRENT_CHARACTER) else Store.CURRENT_CHARACTER
