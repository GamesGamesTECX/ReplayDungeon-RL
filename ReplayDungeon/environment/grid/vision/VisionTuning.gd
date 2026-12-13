class_name VisionTuning

const SPIKE_ACTIVE_BAND: Vector2 = Vector2(-0.88, -0.76)
const SPIKE_HIDDEN_BAND: Vector2 = Vector2(-0.34, -0.46)
const PUSHER_EXTENDED_BAND: Vector2 = Vector2(-0.86, -0.80)
const PUSHER_RETRACTED_BAND: Vector2 = Vector2(-0.76, -0.79)
const SPINNER_ARM_BAND: Vector2 = Vector2(-0.86, -0.78)
const SWEEP_WARNING_BAND: Vector2 = Vector2(-0.34, -0.46)

const HAZARD_WARNING: float = -0.33
const HAZARD_FORECAST_STEPS: int = 5
const FORECAST_BAND_IMMINENT: float = -0.46
const FORECAST_BAND_FAR: float = -0.34
const HAZARD_IMMINENT: float = -0.8
const ROUTE_SAMPLE_STEP: float = 0.05
const LETHAL_CELL: float = -0.75
const GOLEM_ALL_FREE: float = 0.38
const GOLEM_NONE_FREE: float = 0.27
const PLATFORM_FALLING_BAND: Vector2 = Vector2(-0.56, -0.69)
const SHOOTER_BAND: Vector2 = Vector2(-0.49, -0.54)
const SUPPRESSED_SAFE: float = -0.12

const SWEEP_MARK_MIN: float = 0.2
const SWEEP_MARK_MAX: float = 1.0
const SPINNER_SWEEP_RADIUS: float = 2.24
const SPINNER_SWEEP_CELLS: int = 2
const SWEEP_ARC_DEG: float = 90.0
const HALF_TURN_DEG: float = 180.0
const SWEEP_EDGE_TOLERANCE_DEG: float = 5.0

const ACTION_STEPS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
const ACTION_DIRECTIONS: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
const DECISION_SECONDS: float = 0.4
const PROJECTILE_NAMES: Array[String] = ["FireBall", "FireBall2", "arrow"]
const PUSHER_ARM_REACH: int = 2
const FORECAST_MAX_TURNS: int = 4
const PROJECTILE_SWEEP_STEP: float = 0.02


static func telegraph_value(obj: Node, band: Vector2) -> float:
	var center: float = (band.x + band.y) * 0.5
	if not is_instance_valid(obj) or not obj.has_method("get_phase_progress"):
		return center
	var progress: float = obj.get_phase_progress()
	if progress < 0.0:
		return center
	return lerpf(band.x, band.y, progress)


static func suppressed_value(obj: Node, normal: float) -> float:
	if not (obj is Trap) or not obj.is_suppressed():
		return normal
	var progress: float = obj.suppression_progress()
	if progress < 0.0:
		return normal
	return lerpf(SUPPRESSED_SAFE, normal, progress)


static func restoring_state(trap: Node) -> int:
	if not ("trap_state" in trap):
		return -1
	if trap is Trap and trap.is_suppressed():
		return trap.suppressed_from
	return trap.trap_state
