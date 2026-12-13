extends RefCounted
class_name MapsCategories

enum MapSection { TRANSITION, REWARD, CHOICE, RUSH, BIFURCATION, DELAY, RISK }

const BY_MAP_NAME: Dictionary = {
	"Base": MapSection.TRANSITION,

	"[TRANS]Section_1": MapSection.TRANSITION,
	"[TRANS]Section_2": MapSection.TRANSITION,
	"[TRANS]Section_4": MapSection.TRANSITION,
	"[TRANS]Section_14": MapSection.TRANSITION,
	"[TRANS]Section_15": MapSection.TRANSITION,
	"[TRANS]Section_36": MapSection.TRANSITION,
	"[TRANS]Section_40": MapSection.TRANSITION,

	"[REWARD]Section_3": MapSection.REWARD,
	"[REWARD]Section_8": MapSection.REWARD,
	"[REWARD]Section_17": MapSection.REWARD,

	"[CHOICE]Section_9": MapSection.CHOICE,
	"[CHOICE]Section_12": MapSection.CHOICE,
	"[CHOICE]Section_41": MapSection.CHOICE,
	"[CHOICE]Section_50": MapSection.CHOICE,
	"[CHOICE]Section_51": MapSection.CHOICE,
	"[CHOICE]Section_57": MapSection.CHOICE,
	"[CHOICE]Section_60": MapSection.CHOICE,

	"[RUSH]Section_21": MapSection.RUSH,
	"[RUSH]Section_22": MapSection.RUSH,
	"[RUSH]Section_23": MapSection.RUSH,
	"[RUSH]Section_24": MapSection.RUSH,
	"[RUSH]Section_30": MapSection.RUSH,
	"[RUSH]Section_31": MapSection.RUSH,
	"[RUSH]Section_34": MapSection.RUSH,
	"[RUSH]Section_43": MapSection.RUSH,
	"[RUSH]Section_49": MapSection.RUSH,
	"[RUSH]Section_52": MapSection.RUSH,
	"[RUSH]Section_53": MapSection.RUSH,
	"[RUSH]Section_59": MapSection.RUSH,
	"[RUSH]Section_62": MapSection.RUSH,

	"[BIFUR]Section_5": MapSection.BIFURCATION,
	"[BIFUR]Section_6": MapSection.BIFURCATION,
	"[BIFUR]Section_13": MapSection.BIFURCATION,
	"[BIFUR]Section_26": MapSection.BIFURCATION,
	"[BIFUR]Section_27": MapSection.BIFURCATION,
	"[BIFUR]Section_28": MapSection.BIFURCATION,
	"[BIFUR]Section_29": MapSection.BIFURCATION,
	"[BIFUR]Section_35": MapSection.BIFURCATION,
	"[BIFUR]Section_61": MapSection.BIFURCATION,

	"[DELAY]Section_7": MapSection.DELAY,
	"[DELAY]Section_16": MapSection.DELAY,
	"[DELAY]Section_19": MapSection.DELAY,
	"[DELAY]Section_25": MapSection.DELAY,
	"[DELAY]Section_32": MapSection.DELAY,
	"[DELAY]Section_33": MapSection.DELAY,
	"[DELAY]Section_37": MapSection.DELAY,
	"[DELAY]Section_44": MapSection.DELAY,
	"[DELAY]Section_55": MapSection.DELAY,
	"[DELAY]Section_58": MapSection.DELAY,
	"[DELAY]Section_64": MapSection.DELAY,

	"[RISK]Section_10": MapSection.RISK,
	"[RISK]Section_11": MapSection.RISK,
	"[RISK]Section_18": MapSection.RISK,
	"[RISK]Section_20": MapSection.RISK,
	"[RISK]Section_42": MapSection.RISK,
	"[RISK]Section_45": MapSection.RISK,
	"[RISK]Section_46": MapSection.RISK,
	"[RISK]Section_48": MapSection.RISK,
	"[RISK]Section_56": MapSection.RISK
}

static func get_section_id(map_name: String) -> int:
	if BY_MAP_NAME.has(map_name):
		return BY_MAP_NAME[map_name]
	return MapSection.TRANSITION
