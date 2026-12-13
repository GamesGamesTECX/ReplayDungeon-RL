extends RefCounted

const ROOT_FOLDER: String = "registros_do_evento"
const RUNS_FOLDER: String = "partidas"
const RUN_TYPE_FOLDERS: Dictionary = {1: "pesquisa", 2: "jogo_livre", 3: "agente"}
const SESSION_FILE: String = "resumo_da_partida.json"
const SAMPLES_FILE: String = "amostras_a_cada_0.4s.csv"
const EVENTS_FILE: String = "eventos_mortes_moedas_teclas.jsonl"
const STEPS_FILE: String = "passos_casa_a_casa.csv"
const DEATHS_FOLDER: String = "mortes_e_mapa_de_calor"
const DEATHS_FILE: String = "todas_as_mortes.csv"
const MAP_SHAPES_FOLDER: String = "formato_dos_mapas"
const HEATMAP_IMAGES_FOLDER: String = "imagens_mapa_de_calor"
const SUMMARIES_FOLDER: String = "mortes_por_secao_e_causa"
const README_FILE: String = "LEIA-ME.txt"
const README_LINES: Array[String] = [
	"Registros do ReplayDungeon no evento. Nada aqui identifica quem jogou.",
	"",
	"partidas/pesquisa/     uma pasta por participante da pesquisa (com o consentimento e as 3 respostas)",
	"partidas/jogo_livre/   uma pasta por partida do \"So jogar\" (cada Jogar no Game Over abre outra; sem perguntas)",
	"partidas/agente/       uma pasta por run do agente",
	"  pasta = data_hora_codigo; dentro:",
	"    resumo_da_partida.json              modo, codigo, respostas, inicio, fim e totais",
	"    amostras_a_cada_0.4s.csv            posicao, estado, moedas e habilidade a cada 0,4 s",
	"    eventos_mortes_moedas_teclas.jsonl  cada morte, moeda, bau, uso da habilidade, tecla e troca de secao",
	"    passos_casa_a_casa.csv              cada passo de uma casa para outra",
	"",
	"mortes_e_mapa_de_calor/",
	"  todas_as_mortes.csv                   uma linha por morte, de todas as partidas (coluna participante = codigo)",
	"  formato_dos_mapas/                    a forma de cada mapa jogado, para desenhar o mapa de calor",
	"  imagens_mapa_de_calor/                uma imagem por mapa, refeita no fim da pesquisa, na volta ao titulo e no F9",
	"  mortes_por_secao_e_causa/             contagem por secao e causa, uma tabela por mapa",
]


static func root() -> String:
	for candidate: String in _root_candidates():
		if DirAccess.make_dir_recursive_absolute(candidate) != OK:
			continue
		if _write_readme(candidate):
			return candidate
	return ""


static func run_folder(root_dir: String, run_mode: int) -> String:
	return root_dir.path_join(RUNS_FOLDER).path_join(RUN_TYPE_FOLDERS[run_mode])


static func deaths_folder(root_dir: String) -> String:
	return root_dir.path_join(DEATHS_FOLDER)


static func _root_candidates() -> Array[String]:
	var fallback: String = ProjectSettings.globalize_path("user://").path_join(ROOT_FOLDER)
	if OS.has_feature("template"):
		return [OS.get_executable_path().get_base_dir().path_join(ROOT_FOLDER), fallback]
	return [fallback]


static func _write_readme(root_dir: String) -> bool:
	var path: String = root_dir.path_join(README_FILE)
	if FileAccess.file_exists(path):
		var probe: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
		return probe != null
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("\n".join(PackedStringArray(README_LINES)) + "\n")
	file.close()
	return true
