extends AIController3D
class_name AgentRLController


const ACTION_COUNT: int = 6
const ACTION_WAIT: int = 4
const ACTION_ABILITY: int = 5
const ACTION_NAMES: Array[String] = ["UP", "DOWN", "LEFT", "RIGHT", "WAIT", "ABILITY"]

const VISION_LATERAL: int = 3
const VISION_FORWARD: int = 9
const VISION_BEHIND: int = 5
const VISION_WIDTH: int = VISION_LATERAL * 2 + 1
const VISION_DEPTH: int = VISION_FORWARD + VISION_BEHIND + 1
const VISION_SIZE: int = VISION_WIDTH * VISION_DEPTH
const ENVIRONMENT_OBS_SIZE: int = VISION_SIZE + 3
const GOLEM_PUSH_OBS_SIZE: int = 4
const SWEEP_OBS_SIZE: int = 5
const ABILITY_OBS_SIZE: int = 2
const VisionChannelsScript = preload("res://environment/grid/vision/VisionChannels.gd")
const CHANNELS_OBS_SIZE: int = VISION_SIZE * VisionChannelsScript.CHANNELS

const VISION_SELF: int = VISION_FORWARD * VISION_WIDTH + VISION_LATERAL
const VISION_FRONT: int = (VISION_FORWARD - 1) * VISION_WIDTH + VISION_LATERAL
const VISION_FRONT2: int = (VISION_FORWARD - 2) * VISION_WIDTH + VISION_LATERAL
const VISION_LEFT: int = VISION_FORWARD * VISION_WIDTH + VISION_LATERAL - 1
const VISION_RIGHT: int = VISION_FORWARD * VISION_WIDTH + VISION_LATERAL + 1
const VISION_BACK: int = (VISION_FORWARD + 1) * VISION_WIDTH + VISION_LATERAL
const ACTION_VISION_INDEX: Array[int] = [VISION_FRONT, VISION_BACK, VISION_LEFT, VISION_RIGHT]
const PROBE_VISION_INDEX: Array[int] = [VISION_SELF, VISION_FRONT, VISION_FRONT2, VISION_LEFT, VISION_RIGHT, VISION_BACK]
const PROBE_GRID_OFFSET: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, -2), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]

const DEPTH_REWARD: float = 0.5
const CELL_NOVELTY_REWARD: float = 0.1
const COIN_REWARD: float = 5.0
const DEATH_PENALTY: float = 10.0
const ABILITY_USE_REWARD: float = 1.0
const WEB_CAPTURE_PENALTY: float = 1.0
const WEB_ARROW_REWARD: float = 0.15
const WEB_ARROW_PENALTY: float = 0.08
const WEB_IGNORED: int = 0
const WEB_HIT: int = 1
const WEB_MISS: int = 2
const TRAUMA_PENALTY_COEF: float = 10.0
const COIN_SHAPING_COEF: float = 0.0
const TIME_COST: float = 0.03
const LETHAL_STEP_PENALTY: float = 1.0
const VOID_STEP_PENALTY: float = 8.0
const LETHAL_THRESHOLD: float = -0.75
const VOID_THRESHOLD: float = -0.95
const PHASE_STEP_BAND_IMMINENT: float = -0.46
const PHASE_STEP_RISK_ONSET: float = -0.34
const PHASE_STEP_PENALTY_MAX: float = 1.0


@export var use_vision_channels: bool = false

@onready var player: Player = get_parent()

var is_end_signaled: bool = false
var is_resetting: bool = false
var max_depth: float = 0.0
var visited_cells: Dictionary = {}
var episode_reward: float = 0.0
var episode_died: bool = false
var episode_completed: bool = false
var last_action: int = -1
var last_action_name: String = "-"
var last_vision: Array[float] = []
var is_wait_free: bool = false
var has_pushed_golem: bool = false
var last_trauma: float = 0.0
var last_coin_lateral: float = -1.0
var was_web_trapped: bool = false
var last_step_penalty: float = 0.0
var last_step_target: float = 0.0
var last_web_submission: int = 0
var coin_just_collected: bool = false
var last_coin_total: int = 0
var pushed_depth: float = 0.0
var is_wave_unclaimed: bool = false
var ability_useful_uses: int = 0


func _ready() -> void:
	super._ready()
	player.state_changed.connect(_on_player_state_changed)
	if player.has_signal("coin_collected"):
		player.coin_collected.connect(_on_coin_collected)
	player.player_moved.connect(_on_player_moved)
	if player.has_signal("golem_pushed"):
		player.golem_pushed.connect(_on_golem_pushed)
	_reset_depth()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_handle_timeout()
	_self_service_episode_end()
	if not done:
		_apply_trauma_penalty()
		_apply_web_capture_penalty()
		_apply_coin_shaping()
	if needs_reset and is_end_signaled and not done and not is_resetting:
		await _handle_reset()


func get_obs() -> Dictionary:
	var obs: Array[float] = []
	_append_environment_obs(obs)
	_append_web_obs(obs)
	_append_golem_obs(obs)
	_append_sweep_obs(obs)
	_append_ability_obs(obs)
	return {"obs": obs}


func set_action(action: Dictionary) -> void:
	if action.is_empty() or not is_instance_valid(player):
		return
	last_action = int(action["move"])
	last_action_name = ACTION_NAMES[last_action] if last_action < ACTION_COUNT else "?"
	is_wait_free = last_action == ACTION_WAIT and _is_lethal_adjacent() and not _is_floor_collapsing()
	last_web_submission = 0
	if is_instance_valid(player.active_web_puzzle):
		_submit_web_action(last_action)
		return
	if not player.can_move or player.current_state != Player.State.IDLE:
		return
	if last_action == ACTION_ABILITY:
		_use_ability()
		return
	var direction: Vector2 = _action_to_direction(last_action)
	if direction == Vector2.ZERO:
		return
	_apply_lethal_step_penalty(last_action)
	_request_move(direction)


func get_reward() -> float:
	return reward - _time_cost()


func get_info() -> Dictionary:
	var map_name: String = ""
	var section_id: int = 0
	if is_instance_valid(player) and is_instance_valid(player.grid_map):
		map_name = player.grid_map.get_current_map_name(player.position.z)
		section_id = player.grid_map.get_section_id_by_map_name(map_name)
	var info: Dictionary = {
		"map_name":    map_name,
		"section_id":  section_id,
		"died":        episode_died,
		"death_cause": _death_cause_string(),
		"death_source": player.death_source if is_instance_valid(player) else "none",
		"trauma":      player.trauma_value if is_instance_valid(player) else 0.0,
		"coins":       player.coins if is_instance_valid(player) else 0,
		"pickups":     player.pickups if is_instance_valid(player) else 0,
		"chests_opened": player.chests_opened if is_instance_valid(player) else 0,
		"completed":   episode_completed,
		"distance":    player.distance if is_instance_valid(player) else 0,
		"pushed_depth": pushed_depth,
		"ability_uses":   player.ability_uses if is_instance_valid(player) else 0,
		"ability_useful": ability_useful_uses,
		"ability_charge": player.ability_charge_ratio() if is_instance_valid(player) else 0.0,
		"ability_wave":   player.ability_wave_ratio() if is_instance_valid(player) else 0.0,
		"hazard":      _vision_probe(),
		"spike_dt":    _spike_phases(),
		"can_move":    is_instance_valid(player) and player.can_move,
		"web":         is_instance_valid(player) and is_instance_valid(player.active_web_puzzle),
		"prev_action": last_action,
		"step_penalty": last_step_penalty,
		"step_target":  last_step_target,
		"web_arrow":    last_web_submission
	}
	if use_vision_channels:
		info["vision_grid"] = last_vision
	return info


func get_action_space() -> Dictionary:
	return {
		"move": {
			"size": ACTION_COUNT,
			"action_type": "discrete"
		}
	}


func get_current_action_name() -> String:
	return last_action_name


func _on_golem_pushed() -> void:
	has_pushed_golem = true


func _use_ability() -> void:
	if player.use_ability():
		is_wave_unclaimed = true


func _on_player_moved(_direction: Vector2) -> void:
	if not is_instance_valid(player):
		return
	_reward_new_cell()
	_reward_wave_crossing()
	var depth: float = -player.position.z
	if depth <= max_depth:
		return
	var gained: float = depth - max_depth
	max_depth = depth
	if player.push_source != "":
		pushed_depth += gained
	_add_reward(DEPTH_REWARD * gained)


func _reward_wave_crossing() -> void:
	if not is_wave_unclaimed or not is_instance_valid(player.grid_map):
		return
	var cell: Vector2i = Vector2i(int(floor(player.position.x)), int(floor(player.position.z)))
	if not player.grid_map.get_suppressed_cells().has(cell):
		return
	is_wave_unclaimed = false
	ability_useful_uses += 1
	_add_reward(ABILITY_USE_REWARD)


func _on_coin_collected(total_coins: int) -> void:
	var gained: int = maxi(total_coins - last_coin_total, 0)
	last_coin_total = total_coins
	if gained == 0:
		return
	_add_reward(COIN_REWARD * float(gained))
	coin_just_collected = true


func _on_player_state_changed(new_state: Player.State) -> void:
	if new_state != Player.State.DEAD:
		return
	episode_died = true
	_add_reward(-DEATH_PENALTY)
	done = true
	needs_reset = true
	is_end_signaled = true


func _apply_trauma_penalty() -> void:
	if not is_instance_valid(player):
		return
	if player.trauma_value > last_trauma:
		_add_reward(-(player.trauma_value - last_trauma) * TRAUMA_PENALTY_COEF)
	last_trauma = player.trauma_value


func _apply_web_capture_penalty() -> void:
	if not is_instance_valid(player):
		return
	var is_trapped: bool = is_instance_valid(player.active_web_puzzle)
	if is_trapped and not was_web_trapped:
		_add_reward(-WEB_CAPTURE_PENALTY)
	was_web_trapped = is_trapped


func _apply_coin_shaping() -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		return
	var lateral: float = player.grid_map.get_nearest_coin_lateral_offset(player.position)
	if not coin_just_collected and lateral >= 0.0 and last_coin_lateral >= 0.0:
		_add_reward(COIN_SHAPING_COEF * (last_coin_lateral - lateral))
	coin_just_collected = false
	last_coin_lateral = lateral


func _apply_lethal_step_penalty(action: int) -> void:
	last_step_penalty = 0.0
	last_step_target = 0.0
	if action < 0 or action >= ACTION_VISION_INDEX.size():
		return
	if last_vision.size() < VISION_SIZE:
		return
	var target: float = last_vision[ACTION_VISION_INDEX[action]]
	last_step_target = target
	if target <= PHASE_STEP_RISK_ONSET and target >= PHASE_STEP_BAND_IMMINENT:
		var span: float = PHASE_STEP_RISK_ONSET - PHASE_STEP_BAND_IMMINENT
		var progress: float = clampf((PHASE_STEP_RISK_ONSET - target) / span, 0.0, 1.0)
		last_step_penalty = PHASE_STEP_PENALTY_MAX * progress
		_add_reward(-last_step_penalty)
		return
	if target > LETHAL_THRESHOLD:
		return
	last_step_penalty = VOID_STEP_PENALTY if target <= VOID_THRESHOLD else LETHAL_STEP_PENALTY
	_add_reward(-last_step_penalty)


func _time_cost() -> float:
	if is_wait_free:
		return 0.0
	if has_pushed_golem:
		has_pushed_golem = false
		return 0.0
	return TIME_COST


func _add_reward(value: float) -> void:
	reward += value
	episode_reward += value


func _handle_timeout() -> void:
	if needs_reset and not done and not is_end_signaled:
		episode_completed = true
		done = true
		is_end_signaled = true


func _self_service_episode_end() -> void:
	if heuristic != "human":
		return
	if done and is_end_signaled:
		done = false


func _handle_reset() -> void:
	is_resetting = true
	if is_instance_valid(player):
		var main: Node = player.get_parent()
		if main.has_method("reset_for_agent"):
			await main.reset_for_agent()
	needs_reset = false
	done = false
	is_end_signaled = false
	is_resetting = false
	last_coin_total = 0
	reward = 0.0
	episode_reward = 0.0
	n_steps = 0
	episode_died = false
	episode_completed = false
	last_action = -1
	is_wait_free = false
	last_trauma = 0.0
	last_coin_lateral = -1.0
	was_web_trapped = false
	coin_just_collected = false
	pushed_depth = 0.0
	is_wave_unclaimed = false
	ability_useful_uses = 0
	has_pushed_golem = false
	last_step_penalty = 0.0
	last_step_target = 0.0
	last_web_submission = 0
	_reset_depth()


func _reward_new_cell() -> void:
	var cell: Vector2i = Vector2i(int(floor(player.position.x)), int(floor(player.position.z)))
	if visited_cells.has(cell):
		return
	visited_cells[cell] = true
	_add_reward(CELL_NOVELTY_REWARD)


func _reset_depth() -> void:
	visited_cells.clear()
	max_depth = -player.position.z if is_instance_valid(player) else 0.0


func _append_environment_obs(obs: Array[float]) -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		obs.append_array(_zero_array(_environment_obs_size()))
		return
	if use_vision_channels:
		_append_vision_channels(obs)
	else:
		last_vision = player.grid_map.get_agent_vision(player.position, VISION_LATERAL, VISION_FORWARD, VISION_BEHIND)
		obs.append_array(last_vision if last_vision.size() > 0 else _zero_array(VISION_SIZE))
	obs.append(player.trauma_value)
	obs.append(float(player.can_move))
	obs.append(float(last_vision.size() > VISION_SELF and last_vision[VISION_SELF] <= LETHAL_THRESHOLD))


func _append_vision_channels(obs: Array[float]) -> void:
	var reading: Dictionary = player.grid_map.get_agent_vision_channels(player.position, VISION_LATERAL, VISION_FORWARD, VISION_BEHIND)
	last_vision = reading["vision"]
	var channels: Array[float] = reading["channels"]
	obs.append_array(channels if channels.size() == CHANNELS_OBS_SIZE else _zero_array(CHANNELS_OBS_SIZE))


func _environment_obs_size() -> int:
	if use_vision_channels:
		return ENVIRONMENT_OBS_SIZE - VISION_SIZE + CHANNELS_OBS_SIZE
	return ENVIRONMENT_OBS_SIZE


func _append_web_obs(obs: Array[float]) -> void:
	var one_hot: Array[float] = [0.0, 0.0, 0.0, 0.0]
	if is_instance_valid(player) and is_instance_valid(player.active_web_puzzle) and player.active_web_puzzle.has_method("current_direction"):
		match player.active_web_puzzle.current_direction():
			"up":    one_hot[0] = 1.0
			"down":  one_hot[1] = 1.0
			"left":  one_hot[2] = 1.0
			"right": one_hot[3] = 1.0
	obs.append_array(one_hot)


func _append_golem_obs(obs: Array[float]) -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		obs.append_array(_zero_array(GOLEM_PUSH_OBS_SIZE))
		return
	var flags: Array[float] = player.grid_map.get_golem_push_flags(player.position)
	obs.append_array(flags if flags.size() == GOLEM_PUSH_OBS_SIZE else _zero_array(GOLEM_PUSH_OBS_SIZE))


func _append_sweep_obs(obs: Array[float]) -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		obs.append_array(_zero_array(SWEEP_OBS_SIZE))
		return
	var flags: Array[float] = player.grid_map.get_sweep_flags(player.position)
	obs.append_array(flags if flags.size() == SWEEP_OBS_SIZE else _zero_array(SWEEP_OBS_SIZE))


func _append_ability_obs(obs: Array[float]) -> void:
	if not is_instance_valid(player):
		obs.append_array(_zero_array(ABILITY_OBS_SIZE))
		return
	obs.append(player.ability_charge_ratio())
	obs.append(player.ability_wave_ratio())


func _request_move(direction: Vector2) -> void:
	var input_component: Node = player.get_node_or_null("InputComponent")
	if input_component:
		input_component.ai_request_move(direction)
		return
	player.move(direction)


func _submit_web_action(_action: int) -> void:
	last_web_submission = WEB_IGNORED
	var puzzle: Node = player.active_web_puzzle
	if not is_instance_valid(puzzle) or not puzzle.has_method("submit_direction"):
		return
	var required: String = puzzle.current_direction()
	if required == "":
		return
	puzzle.submit_direction(required)
	last_web_submission = WEB_HIT


func _action_to_direction(action: int) -> Vector2:
	match action:
		0: return Vector2.UP
		1: return Vector2.DOWN
		2: return Vector2.LEFT
		3: return Vector2.RIGHT
	return Vector2.ZERO


func _action_to_web_direction(action: int) -> String:
	match action:
		0: return "up"
		1: return "down"
		2: return "left"
		3: return "right"
	return ""


func _is_lethal_adjacent() -> bool:
	if last_vision.size() < VISION_SIZE:
		return false
	return (_is_waitable_hazard(last_vision[VISION_FRONT])
		or _is_waitable_hazard(last_vision[VISION_LEFT])
		or _is_waitable_hazard(last_vision[VISION_RIGHT]))


func _is_waitable_hazard(value: float) -> bool:
	return value <= LETHAL_THRESHOLD and value > VOID_THRESHOLD


func _is_floor_collapsing() -> bool:
	if last_vision.size() < VISION_SIZE:
		return false
	var own: float = last_vision[VISION_SELF]
	return own <= VOID_THRESHOLD or (own <= VisionTuning.PLATFORM_FALLING_BAND.x and own >= VisionTuning.PLATFORM_FALLING_BAND.y)


func _vision_probe() -> Array[float]:
	if last_vision.size() < VISION_SIZE:
		return []
	var probe: Array[float] = []
	for index: int in PROBE_VISION_INDEX:
		probe.append(last_vision[index])
	return probe


func _spike_phases() -> Array[float]:
	if not is_instance_valid(player) or not is_instance_valid(player.grid_map):
		return []
	if not player.grid_map.has_method("get_spike_phases"):
		return []
	var origin: Vector2i = Vector2i(int(floor(player.position.x)), int(floor(player.position.z)))
	var cells: Array[Vector2i] = []
	for offset: Vector2i in PROBE_GRID_OFFSET:
		cells.append(origin + offset)
	return player.grid_map.get_spike_phases(cells)


func _death_cause_string() -> String:
	if not is_instance_valid(player):
		return "none"
	match player.death_cause:
		Player.DeathCause.FALL:   return "fall"
		Player.DeathCause.TRAP:   return "trap"
		Player.DeathCause.ENEMY:  return "enemy"
		Player.DeathCause.TRAUMA: return "trauma"
		_:                        return "none"


func _zero_array(size: int) -> Array[float]:
	var array: Array[float] = []
	array.resize(size)
	array.fill(0.0)
	return array
