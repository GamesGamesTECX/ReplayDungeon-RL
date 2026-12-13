extends RefCounted
class_name FrameStack


var _per_frame: int = 0
var _n_stack: int = 0
var _buffer: PackedFloat64Array = PackedFloat64Array()


func _init(per_frame: int, n_stack: int) -> void:
	_per_frame = per_frame
	_n_stack = n_stack
	reset()


func reset() -> void:
	_buffer.resize(_per_frame * _n_stack)
	_buffer.fill(0.0)


func push(frame: Array) -> PackedFloat64Array:
	var total: int = _buffer.size()
	for i: int in total - _per_frame:
		_buffer[i] = _buffer[i + _per_frame]
	for j: int in _per_frame:
		_buffer[total - _per_frame + j] = float(frame[j])
	return _buffer
