extends Node3D

enum VisionMode { SINGLE, ENTER, KILL, TIME, GAIN, POLICY, OFF }

const VisionChannelsScript = preload("res://environment/grid/vision/VisionChannels.gd")
const MODE_NAMES: Array[String] = ["single", "enter", "kill", "time", "gain", "policy", "off"]
const MODE_KEY: Key = KEY_C
const MODE_LABEL_HEIGHT: float = 2.2
const CHANNEL_ALPHA: float = 0.55
const TIME_STOPS: Array[Color] = [Color(0.498, 0.0, 0.0), Color(0.937, 0.396, 0.282), Color(0.992, 0.831, 0.62), Color(1.0, 1.0, 1.0)]
const POLICY_ACTION_ABILITY: int = 5
const POLICY_COLOR: Color = Color(0.0, 0.85, 1.0)
const POLICY_CHOSEN_COLOR: Color = Color(1.0, 0.75, 0.0)
const POLICY_MIN_ALPHA: float = 0.1
const POLICY_MAX_ALPHA: float = 0.8
const POLICY_FADE_FLOOR: float = 0.05
const POLICY_LABEL_HEIGHT: float = 0.7
const POLICY_ORIGIN_COLOR: Color = Color(1.0, 1.0, 1.0, 0.6)
const POLICY_ORIGIN_SIZE: Vector3 = Vector3(1.0, 0.04, 1.0)
const POLICY_ORIGIN_HEIGHT: float = 0.03
const POLICY_PAUSE_KEY: Key = KEY_P
const POLICY_STEP_KEY: Key = KEY_N
const POLICY_HELP: String = "P pausa | N próxima decisão"
const POLICY_HELP_PAUSED: String = "PAUSADO | P continua | N próxima decisão"
const POLICY_RESTART_LINE: String = "--- recomeçou ---"
const POLICY_ACTION_NAMES: Array[String] = ["cima", "baixo", "esquerda", "direita", "esperar", "onda"]
const POLICY_FONT: FontFile = preload("res://assets/fonts/m6x11.ttf")
const POLICY_FONT_SIZE: int = 22
const POLICY_LOG_SIZE: int = 8
const POLICY_MARGIN: float = 14.0
const POLICY_ROW_NAME_WIDTH: float = 130.0
const POLICY_BAR_WIDTH: float = 90.0
const POLICY_BAR_HEIGHT: float = 12.0

@export var lateral: int = 3
@export var forward: int = 9
@export var back: int = 5

var highlight_meshes: Array[MeshInstance3D] = []
var platform_gradient_materials: Array[StandardMaterial3D] = []
var time_materials: Array[StandardMaterial3D] = []
var safe_material: StandardMaterial3D
var danger_material: StandardMaterial3D
var void_material: StandardMaterial3D
var falling_material: StandardMaterial3D
var delay_material: StandardMaterial3D
var partial_golem_material: StandardMaterial3D
var stuck_golem_material: StandardMaterial3D
var platform_early_material: StandardMaterial3D
var platform_late_material: StandardMaterial3D
var shooter_early_material: StandardMaterial3D
var shooter_late_material: StandardMaterial3D
var web_material: StandardMaterial3D
var hidden_spike_material: StandardMaterial3D
var moving_warning_material: StandardMaterial3D
var reward_material: StandardMaterial3D
var chest_material: StandardMaterial3D
var blocked_material: StandardMaterial3D
var pushable_material: StandardMaterial3D
var platform_material: StandardMaterial3D
var kill_material: StandardMaterial3D
var route_material: StandardMaterial3D
var gain_material: StandardMaterial3D
var loss_material: StandardMaterial3D
var mode: VisionMode = VisionMode.SINGLE
var mode_label: Label3D
var policy_meshes: Array[MeshInstance3D] = []
var policy_materials: Array[StandardMaterial3D] = []
var policy_labels: Array[Label3D] = []
var policy_origin_mesh: MeshInstance3D
var policy_origin_material: StandardMaterial3D
var policy_probabilities: PackedFloat64Array = PackedFloat64Array()
var policy_action: int = -1
var policy_origin: Vector2i = Vector2i.ZERO
var policy_panel: CanvasLayer
var policy_rows: Array[Label] = []
var policy_bars: Array[ColorRect] = []
var policy_log_label: Label
var policy_log: Array[String] = []
var policy_decision_step: int = 0
var policy_last_step: int = -1
var policy_paused: bool = false
var policy_step_pending: bool = false
var policy_driver: Node = null
var policy_controller: Node = null

func _ready() -> void:
	safe_material = _make_material(Color(0.0, 1.0, 0.0, 0.3))
	danger_material = _make_material(Color(1.0, 0.5, 0.0, 0.5))
	delay_material = _make_material(Color(0.0, 0.0, 1.0, 0.4))
	partial_golem_material = _make_material(Color(1.0, 0.2, 0.7, 0.5))
	stuck_golem_material = _make_material(Color(0.45, 0.45, 0.45, 0.6))
	platform_early_material = _make_material(Color(0.9, 0.75, 0.1, 0.5))
	platform_late_material = _make_material(Color(0.7, 0.1, 0.1, 0.6))
	shooter_early_material = _make_material(Color(1.0, 0.65, 0.35, 0.45))
	shooter_late_material = _make_material(Color(1.0, 0.3, 0.0, 0.6))
	web_material = _make_material(Color(0.6, 0.0, 0.8, 0.4))
	void_material = _make_material(Color(1.0, 0.0, 0.0, 0.4))
	falling_material = _make_material(Color(1.0, 1.0, 0.0, 0.4))
	hidden_spike_material = _make_material(Color(0.0, 0.9, 1.0, 0.45))
	moving_warning_material = _make_material(Color(1.0, 0.0, 1.0, 0.55))
	reward_material = _make_material(Color(1.0, 1.0, 1.0, 0.45))
	chest_material = _make_material(Color(0.55, 0.27, 0.07, 0.5))
	blocked_material = _make_material(Color(0.33, 0.33, 0.33, 0.6))
	pushable_material = _make_material(Color(0.5, 0.5, 0.25, 0.6))
	platform_material = _make_material(Color(0.78, 0.63, 0.4, 0.5))
	kill_material = _make_material(Color(0.84, 0.15, 0.16, 0.6))
	route_material = _make_material(Color(1.0, 0.4, 1.0, CHANNEL_ALPHA))
	gain_material = _make_material(Color(1.0, 0.75, 0.0, CHANNEL_ALPHA))
	loss_material = _make_material(Color(0.58, 0.4, 0.74, 0.5))

	var width: int = (lateral * 2) + 1
	var depth: int = forward + back + 1
	for i in range(width * depth):
		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(1.05, 1.05, 1.05)
		mesh_inst.mesh = box
		add_child(mesh_inst)
		highlight_meshes.append(mesh_inst)
		platform_gradient_materials.append(_make_material(platform_early_material.albedo_color))
		time_materials.append(_make_material(Color(1.0, 1.0, 1.0, CHANNEL_ALPHA)))
	mode_label = _make_mode_label()

	for _i in range(VisionTuning.ACTION_STEPS.size() + 1):
		var cell: MeshInstance3D = MeshInstance3D.new()
		var cell_box: BoxMesh = BoxMesh.new()
		cell_box.size = Vector3(1.05, 1.05, 1.05)
		cell.mesh = cell_box
		policy_materials.append(_make_material(POLICY_COLOR))
		cell.visible = false
		add_child(cell)
		policy_meshes.append(cell)
		policy_labels.append(_make_policy_label())
	policy_origin_mesh = MeshInstance3D.new()
	var origin_box: BoxMesh = BoxMesh.new()
	origin_box.size = POLICY_ORIGIN_SIZE
	policy_origin_mesh.mesh = origin_box
	policy_origin_mesh.visible = false
	add_child(policy_origin_mesh)
	policy_origin_material = _make_material(POLICY_ORIGIN_COLOR)
	_build_policy_panel()
	policy_controller = get_parent().get_node_or_null("AIController3D")
	var driver: Node = _find_driver()
	if driver != null and driver.has_signal("decided_with_probabilities"):
		policy_driver = driver
		driver.decided_with_probabilities.connect(_on_policy_decided)
		process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_delta: float) -> void:
	if mode == VisionMode.OFF:
		return
	var player: Node = get_parent()
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		return
	if mode == VisionMode.SINGLE:
		_draw_single(player)
	elif mode == VisionMode.POLICY:
		_draw_policy()
	else:
		_draw_channel(player)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == MODE_KEY:
		mode = ((mode + 1) % VisionMode.size()) as VisionMode
		visible = mode != VisionMode.OFF
		mode_label.visible = mode != VisionMode.SINGLE and mode != VisionMode.OFF
		mode_label.text = "vision: " + MODE_NAMES[mode]
		_hide_inactive_layer()
		if mode != VisionMode.POLICY:
			_set_policy_paused(false)
	elif mode == VisionMode.POLICY and policy_driver != null:
		if event.keycode == POLICY_PAUSE_KEY:
			_set_policy_paused(not policy_paused)
		elif event.keycode == POLICY_STEP_KEY and policy_paused:
			policy_step_pending = true
			get_tree().paused = false

func _set_policy_paused(paused: bool) -> void:
	policy_step_pending = false
	if paused == policy_paused:
		return
	policy_paused = paused
	get_tree().paused = paused
	_refresh_policy_log()

func _hide_inactive_layer() -> void:
	policy_panel.visible = mode == VisionMode.POLICY
	if mode == VisionMode.POLICY:
		for mesh: MeshInstance3D in highlight_meshes:
			mesh.visible = false
		return
	for i: int in policy_meshes.size():
		policy_meshes[i].visible = false
		policy_labels[i].visible = false
	policy_origin_mesh.visible = false

func _find_driver() -> Node:
	var scene_root: Node = get_parent().get_parent()
	return scene_root.get_node_or_null("AgentDriver") if scene_root != null else null

func _on_policy_decided(probabilities: PackedFloat64Array, action: int) -> void:
	var player: Node3D = get_parent()
	policy_probabilities = probabilities
	policy_action = action
	policy_origin = Vector2i(int(floor(player.position.x)), int(floor(player.position.z)))
	var steps_now: int = _policy_steps()
	if steps_now < policy_last_step:
		_append_policy_log(POLICY_RESTART_LINE)
	policy_last_step = steps_now
	policy_decision_step = steps_now
	_update_policy_panel(probabilities, action, steps_now)
	if policy_step_pending:
		policy_step_pending = false
		get_tree().paused = true

func _policy_steps() -> int:
	return int(policy_controller.n_steps) if policy_controller != null else 0

func _policy_fade() -> float:
	if policy_driver == null:
		return 1.0
	var elapsed: int = _policy_steps() - policy_decision_step
	if elapsed < 0:
		return POLICY_FADE_FLOOR
	return clampf(1.0 - float(elapsed) / maxf(float(policy_driver.action_repeat), 1.0), POLICY_FADE_FLOOR, 1.0)

func _append_policy_log(line: String) -> void:
	policy_log.append(line)
	if policy_log.size() > POLICY_LOG_SIZE:
		policy_log.pop_front()
	_refresh_policy_log()

func _refresh_policy_log() -> void:
	policy_log_label.text = (POLICY_HELP_PAUSED if policy_paused else POLICY_HELP) + "\n" + "\n".join(policy_log)

func _update_policy_panel(probabilities: PackedFloat64Array, action: int, steps_now: int) -> void:
	if probabilities.size() != policy_rows.size():
		return
	var favorite: int = 0
	for i: int in probabilities.size():
		if probabilities[i] > probabilities[favorite]:
			favorite = i
		var is_chosen: bool = i == action
		policy_rows[i].text = "%s %d%%" % [POLICY_ACTION_NAMES[i], roundi(probabilities[i] * 100.0)]
		policy_rows[i].modulate = POLICY_CHOSEN_COLOR if is_chosen else Color.WHITE
		policy_bars[i].custom_minimum_size.x = POLICY_BAR_WIDTH * probabilities[i]
		policy_bars[i].color = POLICY_CHOSEN_COLOR if is_chosen else POLICY_COLOR
	var seconds: String = ("%.1f" % (float(steps_now) / Engine.physics_ticks_per_second)).replace(".", ",")
	var line: String = "%s s  %s %d%%" % [seconds, POLICY_ACTION_NAMES[action], roundi(probabilities[action] * 100.0)]
	if action != favorite:
		line += "  (favorita: %s %d%%)" % [POLICY_ACTION_NAMES[favorite], roundi(probabilities[favorite] * 100.0)]
	_append_policy_log(line)

func _build_policy_panel() -> void:
	policy_panel = CanvasLayer.new()
	policy_panel.visible = false
	add_child(policy_panel)

	var table: VBoxContainer = VBoxContainer.new()
	table.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	table.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	table.offset_left = -POLICY_MARGIN
	table.offset_right = -POLICY_MARGIN
	table.offset_top = POLICY_MARGIN
	table.offset_bottom = POLICY_MARGIN
	policy_panel.add_child(table)
	for action_name: String in POLICY_ACTION_NAMES:
		var row: HBoxContainer = HBoxContainer.new()
		var row_label: Label = _make_policy_text(action_name)
		row_label.custom_minimum_size.x = POLICY_ROW_NAME_WIDTH
		var bar: ColorRect = ColorRect.new()
		bar.custom_minimum_size = Vector2(0.0, POLICY_BAR_HEIGHT)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(row_label)
		row.add_child(bar)
		table.add_child(row)
		policy_rows.append(row_label)
		policy_bars.append(bar)

	policy_log_label = _make_policy_text(POLICY_HELP)
	policy_log_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	policy_log_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	policy_log_label.offset_left = POLICY_MARGIN
	policy_log_label.offset_right = POLICY_MARGIN
	policy_log_label.offset_top = -POLICY_MARGIN
	policy_log_label.offset_bottom = -POLICY_MARGIN
	policy_panel.add_child(policy_log_label)

func _make_policy_text(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_override("font", POLICY_FONT)
	label.add_theme_font_size_override("font_size", POLICY_FONT_SIZE)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	return label

func _draw_policy() -> void:
	if policy_probabilities.size() <= POLICY_ACTION_ABILITY:
		return
	var fade: float = _policy_fade()
	for i: int in policy_meshes.size():
		var step: Vector2i = VisionTuning.ACTION_STEPS[i] if i < VisionTuning.ACTION_STEPS.size() else Vector2i.ZERO
		var center: Vector3 = Vector3(policy_origin.x + step.x + 0.5, 0.0, policy_origin.y + step.y + 0.5)
		var probability: float = policy_probabilities[i]
		var color: Color = POLICY_CHOSEN_COLOR if i == policy_action else POLICY_COLOR
		color.a = lerpf(POLICY_MIN_ALPHA, POLICY_MAX_ALPHA, probability) * fade
		policy_materials[i].albedo_color = color
		policy_meshes[i].material_override = policy_materials[i]
		policy_meshes[i].global_position = center
		policy_meshes[i].visible = true
		var label_color: Color = POLICY_CHOSEN_COLOR if i == policy_action else Color.WHITE
		label_color.a = fade
		policy_labels[i].text = "%d%%" % roundi(probability * 100.0)
		policy_labels[i].modulate = label_color
		policy_labels[i].outline_modulate = Color(0.0, 0.0, 0.0, fade)
		policy_labels[i].global_position = center + Vector3(0.0, POLICY_LABEL_HEIGHT, 0.0)
		policy_labels[i].visible = true
	policy_origin_mesh.material_override = policy_origin_material
	policy_origin_mesh.global_position = Vector3(policy_origin.x + 0.5, POLICY_ORIGIN_HEIGHT, policy_origin.y + 0.5)
	policy_origin_mesh.visible = true

func _draw_single(player: Node) -> void:
	var px: int = int(floor(player.position.x))
	var pz: int = int(floor(player.position.z))
	var vision: Array[float] = player.grid_map.get_agent_vision(player.position, lateral, forward, back)
	if vision.size() != highlight_meshes.size():
		return

	var index: int = 0
	for dz in range(-forward, back + 1):
		for dx in range(-lateral, lateral + 1):
			_apply_cell_style(index, vision[index], px + dx, pz + dz)
			index += 1

func _draw_channel(player: Node) -> void:
	var cells: int = highlight_meshes.size()
	var channels: Array = player.grid_map.get_agent_vision_channels(player.position, lateral, forward, back)["channels"]
	if channels.size() != cells * VisionChannelsScript.CHANNELS:
		return
	var offset: int = (mode - VisionMode.ENTER) * cells
	var px: int = int(floor(player.position.x))
	var pz: int = int(floor(player.position.z))
	var index: int = 0
	for dz in range(-forward, back + 1):
		for dx in range(-lateral, lateral + 1):
			_apply_channel_style(index, channels[offset + index], px + dx, pz + dz)
			index += 1

func _make_material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	return material

func _make_mode_label() -> Label3D:
	var label: Label3D = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 48
	label.outline_size = 12
	label.position = Vector3(0.0, MODE_LABEL_HEIGHT, 0.0)
	label.visible = false
	add_child(label)
	return label

func _make_policy_label() -> Label3D:
	var label: Label3D = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 40
	label.outline_size = 10
	label.visible = false
	add_child(label)
	return label

func _apply_channel_style(index: int, value: float, world_x: int, world_z: int) -> void:
	var mesh: MeshInstance3D = highlight_meshes[index]
	var material: StandardMaterial3D = _channel_material(index, value)
	mesh.visible = material != null
	if material == null:
		return
	var is_void: bool = mode == VisionMode.ENTER and value == VisionChannelsScript.ENTER_VOID
	mesh.material_override = material
	mesh.global_position = Vector3(world_x + 0.5, -0.5 if is_void else 0.0, world_z + 0.5)
	mesh.scale = Vector3(1, 0.1, 1) if is_void else Vector3.ONE

func _channel_material(index: int, value: float) -> StandardMaterial3D:
	match mode:
		VisionMode.ENTER:
			if value <= VisionChannelsScript.ENTER_BLOCKED:
				return blocked_material
			if value == VisionChannelsScript.ENTER_PUSHABLE:
				return pushable_material
			if value == VisionChannelsScript.ENTER_VOID:
				return void_material
			return platform_material if value == VisionChannelsScript.ENTER_PLATFORM else safe_material
		VisionMode.KILL:
			if value >= VisionChannelsScript.KILL_NOW:
				return kill_material
			return route_material if value >= VisionChannelsScript.KILL_ROUTE else null
		VisionMode.TIME:
			if value >= 1.0:
				return null
			time_materials[index].albedo_color = _time_color(value)
			return time_materials[index]
		VisionMode.GAIN:
			if value > 0.0:
				return gain_material
			return loss_material if value < 0.0 else null
	return null

func _time_color(value: float) -> Color:
	var scaled: float = clampf(value, 0.0, 1.0) * (TIME_STOPS.size() - 1)
	var stop: int = mini(int(scaled), TIME_STOPS.size() - 2)
	var color: Color = TIME_STOPS[stop].lerp(TIME_STOPS[stop + 1], scaled - stop)
	color.a = CHANNEL_ALPHA
	return color

func _apply_cell_style(index: int, cell_value: float, world_x: int, world_z: int) -> void:
	var mesh: MeshInstance3D = highlight_meshes[index]
	mesh.visible = true
	if cell_value == -1.0:
		mesh.material_override = void_material
		mesh.global_position = Vector3(world_x + 0.5, -0.5, world_z + 0.5)
		mesh.scale = Vector3(1, 0.1, 1)
		return

	mesh.global_position = Vector3(world_x + 0.5, 0.0, world_z + 0.5)
	mesh.scale = Vector3.ONE
	if cell_value >= 0.75:
		mesh.material_override = reward_material
	elif cell_value >= 0.4:
		mesh.material_override = falling_material
	elif cell_value >= 0.37:
		mesh.material_override = delay_material
	elif cell_value >= 0.28:
		mesh.material_override = partial_golem_material
	elif cell_value >= 0.26:
		mesh.material_override = stuck_golem_material
	elif cell_value >= 0.1:
		mesh.material_override = chest_material
	elif cell_value >= -0.15:
		mesh.material_override = safe_material
	elif cell_value >= -0.32:
		mesh.material_override = web_material
	elif cell_value >= -0.335:
		mesh.material_override = moving_warning_material
	elif cell_value >= -0.48:
		mesh.material_override = hidden_spike_material
	elif cell_value >= -0.51:
		mesh.material_override = shooter_early_material
	elif cell_value >= -0.55:
		mesh.material_override = shooter_late_material
	elif cell_value >= -0.70:
		var t: float = clampf(inverse_lerp(VisionTuning.PLATFORM_FALLING_BAND.x, VisionTuning.PLATFORM_FALLING_BAND.y, cell_value), 0.0, 1.0)
		var material: StandardMaterial3D = platform_gradient_materials[index]
		material.albedo_color = platform_early_material.albedo_color.lerp(platform_late_material.albedo_color, t)
		mesh.material_override = material
	else:
		mesh.material_override = danger_material
