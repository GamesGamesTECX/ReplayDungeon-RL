extends RefCounted


const PATH: String = "user://map_settings.cfg"
const SECTION: String = "mapas"

enum Mode { SCENE = -1, MANUAL = 0, PROCEDURAL = 1 }

const SEED_DIGITS: int = 6
const SEED_MAX: int = 999999
const DEFAULT_SEED: int = 51257

static var mode: int = Mode.SCENE
static var fixed_seed: int = DEFAULT_SEED
static var random_seed: bool = false
static var last_seed: int = -1
static var _loaded: bool = false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	mode = int(cfg.get_value(SECTION, "mode", Mode.SCENE))
	fixed_seed = clampi(int(cfg.get_value(SECTION, "fixed_seed", DEFAULT_SEED)), 0, SEED_MAX)
	random_seed = bool(cfg.get_value(SECTION, "random_seed", false))
	last_seed = int(cfg.get_value(SECTION, "last_seed", -1))


static func save() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value(SECTION, "mode", mode)
	cfg.set_value(SECTION, "fixed_seed", fixed_seed)
	cfg.set_value(SECTION, "random_seed", random_seed)
	cfg.set_value(SECTION, "last_seed", last_seed)
	var err: Error = cfg.save(PATH)
	if err != OK:
		push_warning("[mapas] nao consegui salvar %s (erro %d)" % [PATH, err])


static func set_mode(new_mode: int) -> void:
	ensure_loaded()
	mode = new_mode
	save()


static func set_fixed_seed(value: int) -> void:
	ensure_loaded()
	fixed_seed = clampi(value, 0, SEED_MAX)
	save()


static func set_random_seed(enabled: bool) -> void:
	ensure_loaded()
	random_seed = enabled
	save()


static func next_run() -> Dictionary:
	ensure_loaded()
	if mode == Mode.SCENE:
		return {}
	var procedural: bool = mode == Mode.PROCEDURAL
	var chosen_seed: int = fixed_seed
	if procedural:
		if random_seed:
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.randomize()
			chosen_seed = rng.randi_range(0, SEED_MAX)
		last_seed = chosen_seed
		save()
	return {"use_procedural": procedural, "seed": chosen_seed}
