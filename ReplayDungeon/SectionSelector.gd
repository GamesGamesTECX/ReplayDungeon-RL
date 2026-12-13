extends Node
class_name SectionSelector

const RISCO:		String = "risco"
const RUSH:			String = "rush"
const ESCOLHA:		String = "escolha"
const ATRASO:		String = "atraso"
const BIFURCACAO:	String = "bifurcacao"
const RECOMPENSA:	String = "recompensa"
const TRANSICAO:	String = "transicao"

const TIER_HIGH:	int = 0
const TIER_MID:		int = 1
const TIER_RELIEF:	int = 2
const TIERS:		Array = [TIER_HIGH, TIER_MID, TIER_RELIEF]
const TIER_NAMES:	Array = ["alta", "intermediaria", "alivio"]
const TIER_CATEGORIES: Dictionary = {
	TIER_HIGH:		[RISCO, RUSH],
	TIER_MID:		[BIFURCACAO, ESCOLHA, ATRASO],
	TIER_RELIEF:	[RECOMPENSA, TRANSICAO],
}

const SHARE_START: Dictionary = {TIER_HIGH: 0.15, TIER_MID: 0.40, TIER_RELIEF: 0.45}
const SHARE_END:   Dictionary = {TIER_HIGH: 0.50, TIER_MID: 0.30, TIER_RELIEF: 0.20}

const WARMUP_SECTIONS:	int = 2
const RAMP_RATE:		float = 5.0
const RAMP_SECTIONS:	int = 30

const NO_HIGH_BEFORE:		int = 2
const MAX_HIGH_STREAK:		int = 2
const MAX_WITHOUT_RELIEF:	int = 5
const TRACKING_JITTER:		float = 1.5

const REPEAT_PENALTY:	float = 0.05
const WINDOW_PENALTY:	float = 0.4
const WINDOW_SIZE:		int   = 4

const TENSION_VALUE: Dictionary = {
	RISCO:		 3,
	RUSH:		 3,
	BIFURCACAO:	 2,
	ESCOLHA:	 1,
	ATRASO:		 0,
	TRANSICAO:	-2,
	RECOMPENSA:	-3
}

var sections_played:	int			= 0
var expected_count:		Dictionary	= {}
var picked_count:		Dictionary	= {}
var high_streak:		int			= 0
var since_relief:		int			= 0
var last_category:		String		= ""
var last_tier:			int			= -1
var recent_history:		Array		= []
var tension_level:		int			= 0
const SEED_SALT: int = 1000003
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init() -> void:
	reset()


func choose_and_register_category() -> String:
	var tier: int = _choose_tier()
	var category: String = _choose_in_tier(tier)
	_register(tier, category)
	return category

func seed_with(seed_value: int) -> void:
	rng.seed = seed_value + SEED_SALT


func reset() -> void:
	sections_played = 0
	for tier in TIERS:
		expected_count[tier] = 0.0
		picked_count[tier] = 0
	high_streak = 0
	since_relief = 0
	last_category = ""
	last_tier = -1
	recent_history.clear()
	tension_level = 0

func progress(n: int = -1) -> float:
	if n < 0:
		n = sections_played
	if n <= WARMUP_SECTIONS:
		return 0.0
	var span: float = log(1.0 + float(RAMP_SECTIONS - WARMUP_SECTIONS) / RAMP_RATE)
	return minf(log(1.0 + float(n - WARMUP_SECTIONS) / RAMP_RATE) / span, 1.0)

func target_shares(n: int = -1) -> Dictionary:
	if n < 0:
		n = sections_played
	var p: float = progress(n)
	var shares: Dictionary = {}
	for tier in TIERS:
		shares[tier] = lerpf(SHARE_START[tier], SHARE_END[tier], p)

	if n < NO_HIGH_BEFORE:
		var rest: float = shares[TIER_MID] + shares[TIER_RELIEF]
		shares[TIER_MID] /= rest
		shares[TIER_RELIEF] /= rest
		shares[TIER_HIGH] = 0.0
	return shares


func debug_state() -> String:
	var shares: Dictionary = target_shares()
	return "played=%d prog=%.2f alvo(alta/inter/alivio)=%.2f/%.2f/%.2f deficit_alta=%.2f tension=%d last=%s" % [
		sections_played, progress(), shares[TIER_HIGH], shares[TIER_MID], shares[TIER_RELIEF],
		expected_count[TIER_HIGH] - picked_count[TIER_HIGH], tension_level, last_category
	]

func _choose_tier() -> int:
	if sections_played == 0:
		for tier in TIERS:
			expected_count[tier] = rng.randf() - 0.5

	var shares: Dictionary = target_shares()
	for tier in TIERS:
		expected_count[tier] += shares[tier]

	var allowed: Array = TIERS.duplicate()
	if sections_played < NO_HIGH_BEFORE or high_streak >= MAX_HIGH_STREAK:
		allowed.erase(TIER_HIGH)
	if since_relief >= MAX_WITHOUT_RELIEF:
		allowed = [TIER_RELIEF]

	var best: int = allowed[0]
	var best_score: float = -INF
	for tier in allowed:
		var score: float = expected_count[tier] - picked_count[tier] + TRACKING_JITTER * rng.randf()
		if score > best_score:
			best_score = score
			best = tier
	return best


func _choose_in_tier(tier: int) -> String:
	var weights: Dictionary = {}
	var total: float = 0.0
	for category in TIER_CATEGORIES[tier]:
		var w: float = 1.0
		if category == last_category:
			w *= REPEAT_PENALTY
		for past in recent_history:
			if past == category:
				w *= WINDOW_PENALTY
		weights[category] = w
		total += w

	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for category in weights:
		acc += weights[category]
		if roll <= acc:
			return category
	return TIER_CATEGORIES[tier][TIER_CATEGORIES[tier].size() - 1]


func _register(tier: int, category: String) -> void:
	picked_count[tier] += 1
	high_streak = high_streak + 1 if tier == TIER_HIGH else 0
	since_relief = 0 if tier == TIER_RELIEF else since_relief + 1

	recent_history.append(category)
	if recent_history.size() > WINDOW_SIZE:
		recent_history.pop_front()

	tension_level = 0
	for past in recent_history:
		tension_level += TENSION_VALUE.get(past, 0)
	tension_level = clampi(tension_level, -5, 10)

	last_category = category
	last_tier = tier
	sections_played += 1
