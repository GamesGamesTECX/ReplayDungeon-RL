extends RefCounted
class_name MLPPolicy


var obs_stacked: int = 0
var obs_per_frame: int = 0
var n_stack: int = 0
var actions: int = 0
var masks_ability_without_charge: bool = false
var is_loaded: bool = false

var _layers: Array = []


func load_from(path: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var data: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(data) != TYPE_DICTIONARY or not data.has("layers"):
		return false

	obs_stacked = int(data.get("obs_stacked", 0))
	obs_per_frame = int(data.get("obs_per_frame", 0))
	n_stack = int(data.get("n_stack", 0))
	actions = int(data.get("actions", 0))
	masks_ability_without_charge = bool(data.get("mask_ability_without_charge", false))

	_layers.clear()
	for layer: Dictionary in data["layers"]:
		_layers.append(_pack_layer(layer))
	is_loaded = _layers.size() == 3
	return is_loaded


func forward(obs: Array) -> PackedFloat64Array:
	var x: PackedFloat64Array = PackedFloat64Array(obs)
	x = _tanh_vec(_linear(x, _layers[0]))
	x = _tanh_vec(_linear(x, _layers[1]))
	return _linear(x, _layers[2])


func sample_action(logits: PackedFloat64Array, deterministic: bool) -> int:
	if deterministic:
		return _argmax(logits)
	return _sample_softmax(logits)


func softmax(logits: PackedFloat64Array) -> PackedFloat64Array:
	var top: float = logits[_argmax(logits)]
	var probs: PackedFloat64Array = PackedFloat64Array()
	probs.resize(logits.size())
	var total: float = 0.0
	for i: int in logits.size():
		probs[i] = exp(logits[i] - top)
		total += probs[i]
	for i: int in probs.size():
		probs[i] /= total
	return probs


func _linear(x: PackedFloat64Array, layer: Dictionary) -> PackedFloat64Array:
	var rows: Array = layer["w"]
	var bias: PackedFloat64Array = layer["b"]
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(bias.size())
	for o: int in bias.size():
		var row: PackedFloat64Array = rows[o]
		var acc: float = bias[o]
		for i: int in row.size():
			acc += row[i] * x[i]
		out[o] = acc
	return out


func _tanh_vec(x: PackedFloat64Array) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	out.resize(x.size())
	for i: int in x.size():
		out[i] = tanh(x[i])
	return out


func _argmax(logits: PackedFloat64Array) -> int:
	var best: int = 0
	for i: int in range(1, logits.size()):
		if logits[i] > logits[best]:
			best = i
	return best


func _sample_softmax(logits: PackedFloat64Array) -> int:
	var top: float = logits[_argmax(logits)]
	var probs: PackedFloat64Array = PackedFloat64Array()
	probs.resize(logits.size())
	var total: float = 0.0
	for i: int in logits.size():
		var e: float = exp(logits[i] - top)
		probs[i] = e
		total += e
	var target: float = randf() * total
	var cumulative: float = 0.0
	for i: int in logits.size():
		cumulative += probs[i]
		if target <= cumulative:
			return i
	return logits.size() - 1


func _pack_layer(layer: Dictionary) -> Dictionary:
	var rows: Array = []
	for row: Array in layer["weight"]:
		rows.append(PackedFloat64Array(row))
	return {"w": rows, "b": PackedFloat64Array(layer["bias"])}
