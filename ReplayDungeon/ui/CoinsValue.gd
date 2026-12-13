extends Label

func _process(_delta: float) -> void:
	text = "Coins: " + str(Settings.load_coins_value())
