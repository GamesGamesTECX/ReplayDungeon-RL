import csv
import json
import os
import sys
from collections import Counter

from Scripts import caminhos

RUN_FIELDS = ["frame", "t", "attempt", "lap", "seq_index", "pos_x", "pos_z", "state", "input"]
INFO_FIELDS = ["map_name", "section_id", "died", "death_cause", "death_source", "trauma", "coins", "pickups",
               "chests_opened", "completed", "distance", "pushed_depth", "ability_uses", "ability_useful",
               "ability_charge", "ability_wave", "hazard", "spike_dt", "can_move", "web", "prev_action",
               "step_penalty", "step_target", "web_arrow"]
COLUNAS = RUN_FIELDS + INFO_FIELDS
COLUNAS_PASSO = ["frame_start", "t_start", "frame_end", "t_end", "attempt", "lap", "seq_index", "section", "from_x",
                 "from_z", "to_x", "to_z", "depth", "pushed_by", "hazard_before", "target_before", "spike_dt_to"]
NOMES = {"sessao": ("resumo_da_partida.json", "session.json"),
         "amostras": ("amostras_a_cada_0.4s.csv", "samples.csv"),
         "eventos": ("eventos_mortes_moedas_teclas.jsonl", "events.jsonl"),
         "passos": ("passos_casa_a_casa.csv", "steps.csv")}
ARQUIVOS = [novo for novo, _ in NOMES.values()]
EMPURRAO_MAX_CELULAS = 3
SECOES_DE_ENTRADA = {"Base", "SpawnPad"}
ESTADOS_VIVO = {"IDLE", "MOVING", "WAITING"}
CAMPOS_MORTE = ("cause", "source", "depth", "trauma", "state", "pos_x", "pos_z", "hazard", "pushed_by",
                "seconds_since_push")
AMOSTRAS_MIN_VISAO_PARADA = 10
POSICOES_MIN_VISAO_PARADA = 3

COMPLETA = "COMPLETA"
FIM_DE_JOGO = "FIM DE JOGO"
ENCERRADA_ANTES = "ENCERRADA ANTES"
FECHADA_NO_MEIO = "FECHADA NO MEIO"
NAO_FECHOU = "NAO FECHOU"
ILEGIVEL = "ILEGIVEL"

PASTA_DO_EDITOR = os.path.join(os.environ.get("APPDATA", ""), "Godot", "app_userdata",
                               "ReplayDungeon (4.2) - RL Agent", "registros_do_evento")
PERFIL_JSON = str(caminhos.JOGO / "ui" / "event" / "texts" / "perfil.json")


def ids_do_perfil(caminho=PERFIL_JSON):
    try:
        with open(caminho, encoding="utf-8") as fh:
            return [p["id"] for p in json.load(fh)["perguntas"]]
    except (OSError, ValueError, KeyError):
        return []


def conferir_run(pasta, perfil_ids):
    r = {"nome": os.path.basename(os.path.normpath(pasta)), "modo": "?", "inicio": "?", "fim": ILEGIVEL,
         "segundos": None, "tentativas": None, "mortes": None, "defeitos": []}
    defeitos = r["defeitos"]
    nomes = nomes_da_pasta(pasta)
    faltando = [nomes[k] for k in NOMES if not os.path.isfile(os.path.join(pasta, nomes[k]))]
    if faltando:
        defeitos.append("arquivo faltando: " + ", ".join(faltando))
    sessao = _ler_sessao(pasta, nomes["sessao"], defeitos)
    amostras = _ler_csv(pasta, nomes["amostras"], COLUNAS, defeitos)
    eventos = _ler_eventos(pasta, nomes["eventos"], defeitos)
    passos = _ler_csv(pasta, nomes["passos"], COLUNAS_PASSO, defeitos)
    if sessao is None:
        return r
    r["nome"] = str(sessao.get("session_id") or r["nome"])
    r["modo"] = sessao.get("mode", "?")
    r["inicio"] = sessao.get("started_at", "?")
    r["fim"] = _como_terminou(sessao, eventos, defeitos)
    _conferir_participante(sessao, perfil_ids, defeitos)
    _conferir_sequencia(sessao, amostras, defeitos)
    _conferir_quadros(sessao, amostras, eventos, r["fim"], defeitos)
    _conferir_visao(amostras, defeitos)
    _conferir_eventos(sessao, eventos, r, defeitos)
    if os.path.isfile(os.path.join(pasta, nomes["passos"])):
        _conferir_passos(passos, amostras, sessao, r["fim"], defeitos)
    r["segundos"] = _segundos_jogados(sessao, amostras, r["fim"])
    return r


def nomes_da_pasta(pasta):
    novo, antigo = NOMES["sessao"]
    usa_antigo = os.path.isfile(os.path.join(pasta, antigo)) and not os.path.isfile(os.path.join(pasta, novo))
    return {k: v[1 if usa_antigo else 0] for k, v in NOMES.items()}


def _ler_sessao(pasta, nome, defeitos):
    caminho = os.path.join(pasta, nome)
    if not os.path.isfile(caminho):
        return None
    try:
        with open(caminho, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError) as erro:
        defeitos.append("session.json ilegivel: %s" % erro)
        return None


def _ler_csv(pasta, nome, colunas, defeitos):
    caminho = os.path.join(pasta, nome)
    if not os.path.isfile(caminho):
        return []
    with open(caminho, encoding="utf-8", newline="") as fh:
        linhas = list(csv.reader(fh))
    if not linhas:
        defeitos.append("%s vazio (nem cabecalho)" % nome)
        return []
    if linhas[0] != colunas:
        defeitos.append("%s: cabecalho diferente do esperado (%d colunas, esperado %d)"
                        % (nome, len(linhas[0]), len(colunas)))
        return []
    boas = []
    cortadas = []
    for numero, linha in enumerate(linhas[1:], start=2):
        if len(linha) == len(colunas):
            boas.append(dict(zip(colunas, linha)))
        else:
            cortadas.append(numero)
    if cortadas:
        defeitos.append("%s: %d linha(s) com numero de colunas errado (primeira: linha %d)"
                        % (nome, len(cortadas), cortadas[0]))
    return boas


def _ler_eventos(pasta, nome, defeitos):
    caminho = os.path.join(pasta, nome)
    if not os.path.isfile(caminho):
        return []
    eventos = []
    ilegiveis = []
    with open(caminho, encoding="utf-8") as fh:
        for numero, linha in enumerate(fh, start=1):
            if not linha.strip():
                continue
            try:
                eventos.append(json.loads(linha))
            except ValueError:
                ilegiveis.append(numero)
    if ilegiveis:
        defeitos.append("events.jsonl: %d linha(s) ilegivel(is) (primeira: linha %d)" % (len(ilegiveis), ilegiveis[0]))
    return eventos


def _como_terminou(sessao, eventos, defeitos):
    if sessao.get("status") != "ended":
        return NAO_FECHOU
    motivo = sessao.get("end_reason")
    ultimo = eventos[-1] if eventos else {}
    if ultimo.get("event") != "run_end":
        defeitos.append("session.json diz encerrada, mas events.jsonl nao termina em run_end")
    elif ultimo.get("reason") != motivo:
        defeitos.append("motivo do fim diferente: session.json '%s', events.jsonl '%s'" % (motivo, ultimo.get("reason")))
    if motivo == "time_up":
        return COMPLETA
    if motivo == "game_over":
        return FIM_DE_JOGO
    if motivo in ("aborted", "title"):
        return ENCERRADA_ANTES
    if motivo == "closed":
        return FECHADA_NO_MEIO
    defeitos.append("motivo do fim desconhecido: %r" % motivo)
    return ENCERRADA_ANTES


def _conferir_participante(sessao, perfil_ids, defeitos):
    modo = sessao.get("mode")
    if modo == "logged":
        if sessao.get("consent") is not True:
            defeitos.append("run de pessoa sem consentimento registrado")
        perfil = sessao.get("profile") or {}
        esperados = perfil_ids or list(perfil.keys())
        faltando = [i for i in esperados if not str(perfil.get(i, "")).strip()]
        if not perfil or faltando:
            defeitos.append("perfil incompleto: falta %s" % (", ".join(faltando) if faltando else "tudo"))
    elif modo == "agent":
        if len(str(sessao.get("policy_weights_sha256", ""))) != 64:
            defeitos.append("run do agente sem o sha256 dos pesos")
    elif modo == "free":
        if sessao.get("consent") is not False or sessao.get("profile"):
            defeitos.append("jogo livre com consentimento ou perfil gravado")
    else:
        defeitos.append("modo desconhecido: %r" % modo)


def _conferir_sequencia(sessao, amostras, defeitos):
    if sessao.get("mode") == "free":
        return
    sequencia = sessao.get("event_sequence") or []
    if not sequencia:
        defeitos.append("sequencia de secoes vazia: a run jogou secoes sorteadas (event_sequence no main_event.tscn)")
        return
    itens = sessao.get("items_per_section") or {}
    sem_catalogo = sorted(s for s in set(sequencia) if s not in itens)
    if sem_catalogo:
        defeitos.append("catalogo de itens sem as secoes: " + ", ".join(sem_catalogo))
    fora = Counter(a["map_name"] for a in amostras
                   if a["map_name"] and a["map_name"] not in sequencia and a["map_name"] not in SECOES_DE_ENTRADA)
    if fora:
        defeitos.append("%d amostra(s) em secao fora da sequencia: %s"
                        % (sum(fora.values()), ", ".join("%s (%d)" % par for par in fora.most_common(3))))


def _conferir_quadros(sessao, amostras, eventos, fim, defeitos):
    if not amostras:
        defeitos.append("samples.csv sem nenhuma amostra")
        return
    passo = int(sessao.get("sample_every_frames", 24))
    try:
        quadros = [int(a["frame"]) for a in amostras]
    except ValueError:
        defeitos.append("samples.csv: coluna frame com valor que nao e numero")
        return
    limite_regular = len(quadros) - 1 if fim != NAO_FECHOU else len(quadros)
    buracos = [(quadros[i - 1], quadros[i]) for i in range(1, limite_regular) if quadros[i] - quadros[i - 1] != passo]
    if quadros[0] != passo and len(quadros) > 1:
        buracos.insert(0, (0, quadros[0]))
    if fim != NAO_FECHOU and len(quadros) > 1 and not 0 <= quadros[-1] - quadros[-2] <= passo:
        buracos.append((quadros[-2], quadros[-1]))
    if buracos:
        defeitos.append("samples.csv: %d buraco(s) na sequencia de quadros (primeiro: quadro %d -> %d)"
                        % (len(buracos), buracos[0][0], buracos[0][1]))
    if fim == NAO_FECHOU:
        return
    quadros_sessao = int(sessao.get("frames", -1))
    fim_eventos = [e for e in eventos if e.get("event") == "run_end"]
    if quadros[-1] != quadros_sessao:
        defeitos.append("a ultima amostra (quadro %d) nao e o fim da run (quadro %d)" % (quadros[-1], quadros_sessao))
    if fim_eventos and int(fim_eventos[-1].get("frame", -1)) != quadros_sessao:
        defeitos.append("run_end no quadro %s, session.json diz %d" % (fim_eventos[-1].get("frame"), quadros_sessao))
    if fim == COMPLETA:
        esperado = int(sessao.get("run_seconds", 0)) * int(sessao.get("physics_hz", 60))
        if quadros_sessao != esperado:
            defeitos.append("run completa com %d quadros, esperado %d" % (quadros_sessao, esperado))
        if len(amostras) != esperado // passo:
            defeitos.append("run completa com %d amostras, esperado %d" % (len(amostras), esperado // passo))


def _conferir_visao(amostras, defeitos):
    vivas = [a for a in amostras if a["state"] in ESTADOS_VIVO]
    if not vivas:
        return
    vazias = sum(1 for a in vivas if a["hazard"] == "")
    if vazias:
        defeitos.append("visao em volta vazia em %d de %d amostras vivas (coluna hazard)" % (vazias, len(vivas)))
    cheias = [a for a in vivas if a["hazard"] != ""]
    posicoes = {(a["pos_x"], a["pos_z"]) for a in cheias}
    valores = {a["hazard"] for a in cheias}
    if len(cheias) >= AMOSTRAS_MIN_VISAO_PARADA and len(posicoes) >= POSICOES_MIN_VISAO_PARADA and len(valores) == 1:
        defeitos.append("visao em volta parada: o mesmo valor em %d amostras com o jogador em %d posicoes (visao velha)"
                        % (len(cheias), len(posicoes)))


def _conferir_eventos(sessao, eventos, r, defeitos):
    if not eventos:
        defeitos.append("events.jsonl sem nenhum evento")
        return
    if eventos[0].get("event") != "run_start":
        defeitos.append("events.jsonl nao comeca em run_start")
    tipos = [e.get("event") for e in eventos]
    numeros = [int(e.get("attempt", 0)) for e in eventos if e.get("event") == "attempt_start"]
    if numeros != list(range(1, len(numeros) + 1)):
        defeitos.append("tentativas fora de ordem: %s" % numeros[:10])
    r["tentativas"] = len(numeros)
    r["mortes"] = tipos.count("death")
    _conferir_recomeco(tipos, sessao.get("status") == "ended", defeitos)
    _conferir_registro_morte([e for e in eventos if e.get("event") == "death"], defeitos)
    totais = sessao.get("totals")
    if sessao.get("status") != "ended":
        return
    if not isinstance(totais, dict):
        defeitos.append("session.json encerrada sem os totais")
        return
    comparar = [("tentativas", totais.get("attempts"), len(numeros)),
                ("mortes", sum((totais.get("deaths") or {}).values()), r["mortes"]),
                ("saidas de secao", totais.get("section_exits"), tipos.count("section_exit"))]
    if "ability_useful_controller" in totais:
        comparar.append(("habilidade aproveitada", totais.get("ability_useful"), tipos.count("ability_useful")))
    for nome, no_total, nos_eventos in comparar:
        if no_total != nos_eventos:
            defeitos.append("%s: totais dizem %s, events.jsonl tem %d" % (nome, no_total, nos_eventos))
    if sessao.get("mode") == "agent" and "ability_useful_controller" in totais \
            and totais.get("ability_useful") != totais.get("ability_useful_controller"):
        defeitos.append("habilidade aproveitada: o log contou %s, o controlador do agente %s"
                        % (totais.get("ability_useful"), totais.get("ability_useful_controller")))


def _conferir_passos(passos, amostras, sessao, fim, defeitos):
    posicoes = {(a["pos_x"], a["pos_z"]) for a in amostras}
    if not passos:
        if len(posicoes) > 1:
            defeitos.append("steps.csv sem nenhum passo, mas as amostras mostram o jogador em %d posicoes" % len(posicoes))
        return
    try:
        celulas = [(int(p["attempt"]), int(p["from_x"]), int(p["from_z"]), int(p["to_x"]), int(p["to_z"]),
                    int(p["frame_start"]), int(p["frame_end"])) for p in passos]
    except ValueError:
        defeitos.append("steps.csv: coluna de numero com valor que nao e numero")
        return
    descontinuos = []
    distancia_errada = []
    for i, (tentativa, fx, fz, tx, tz, inicio, fim_passo) in enumerate(celulas):
        anda = abs(tx - fx) + abs(tz - fz)
        empurrado = passos[i]["pushed_by"] != ""
        if (not empurrado and anda != 1) or (empurrado and not 1 <= anda <= EMPURRAO_MAX_CELULAS):
            distancia_errada.append(i + 2)
        anterior = celulas[i - 1] if i > 0 else None
        if anterior and anterior[0] == tentativa and (anterior[3], anterior[4]) != (fx, fz):
            descontinuos.append(i + 2)
        if fim_passo < inicio or (anterior and inicio < anterior[5]):
            descontinuos.append(i + 2)
    if descontinuos:
        defeitos.append("steps.csv: %d passo(s) que nao comecam onde o anterior terminou ou fora de ordem "
                        "(primeira: linha %d)" % (len(descontinuos), descontinuos[0]))
    if distancia_errada:
        defeitos.append("steps.csv: %d passo(s) com distancia impossivel (proprio != 1 celula, empurrao > %d) "
                        "(primeira: linha %d)" % (len(distancia_errada), EMPURRAO_MAX_CELULAS, distancia_errada[0]))
    sem_visao = sum(1 for p in passos if len(p["hazard_before"].split(";")) != 6)
    if sem_visao:
        defeitos.append("steps.csv: %d passo(s) sem as 6 celulas em volta (hazard_before)" % sem_visao)
    if fim != NAO_FECHOU and celulas[-1][6] > int(sessao.get("frames", 1 << 30)):
        defeitos.append("steps.csv: passo terminando depois do fim da run")


def _conferir_registro_morte(mortes, defeitos):
    sem_campos = [m for m in mortes if any(c not in m for c in CAMPOS_MORTE)]
    if sem_campos:
        faltam = sorted({c for m in sem_campos for c in CAMPOS_MORTE if c not in m})
        defeitos.append("%d registro(s) de morte sem os campos: %s" % (len(sem_campos), ", ".join(faltam)))
    tardias = [m for m in mortes if m.get("cause") == "fall" and "state" in m and m["state"] != "FALLING"]
    if tardias:
        defeitos.append("%d morte(s) por queda gravada(s) depois da animacao (estado %s, quadro %s)"
                        % (len(tardias), tardias[0]["state"], tardias[0].get("frame")))


def _conferir_recomeco(tipos, fechou, defeitos):
    relevantes = [t for t in tipos if t in ("death", "attempt_start", "run_end")]
    sem_recomeco = 0
    for i, tipo in enumerate(relevantes):
        if tipo != "death":
            continue
        seguinte = relevantes[i + 1] if i + 1 < len(relevantes) else None
        if seguinte == "death" or (seguinte is None and fechou):
            sem_recomeco += 1
    if sem_recomeco:
        defeitos.append("%d morte(s) sem recomeco depois" % sem_recomeco)


def _segundos_jogados(sessao, amostras, fim):
    if fim != NAO_FECHOU and sessao.get("seconds_played") is not None:
        return float(sessao["seconds_played"])
    try:
        return float(amostras[-1]["t"]) if amostras else 0.0
    except ValueError:
        return None


def conferir_pasta_de_logs(raiz, perfil_ids):
    sessoes = set(NOMES["sessao"])
    pastas = [atual for atual, _, arquivos in os.walk(raiz) if sessoes & set(arquivos)]
    resultados = [conferir_run(p, perfil_ids) for p in pastas]
    return sorted(resultados, key=lambda r: (str(r["inicio"]), r["nome"]))


def imprimir(resultados, raiz):
    print("Pasta: %s" % raiz)
    print("%d run(s)\n" % len(resultados))
    for r in resultados:
        segundos = "?" if r["segundos"] is None else ("%d s" % round(r["segundos"]))
        if r["fim"] == NAO_FECHOU:
            segundos = "~" + segundos + " ate o corte"
        print("[%-15s] %-22s %-19s %-6s %-18s tentativas %-4s mortes %-4s %s"
              % (r["fim"], r["nome"], r["inicio"], r["modo"], segundos, r["tentativas"], r["mortes"],
                 "OK" if not r["defeitos"] else "%d defeito(s)" % len(r["defeitos"])))
        for defeito in r["defeitos"]:
            print("      - " + defeito)
    fins = Counter(r["fim"] for r in resultados)
    print("\nResumo: " + " | ".join("%s %d" % (f, fins.get(f, 0))
                                for f in (COMPLETA, FIM_DE_JOGO, ENCERRADA_ANTES, FECHADA_NO_MEIO, NAO_FECHOU,
                                          ILEGIVEL))
          + " | sem defeito %d" % sum(1 for r in resultados if not r["defeitos"]))


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    raiz = sys.argv[1] if len(sys.argv) > 1 else PASTA_DO_EDITOR
    if not os.path.isdir(raiz):
        print("Pasta nao encontrada: %s" % raiz)
        return 2
    perfil_ids = ids_do_perfil()
    if not perfil_ids:
        print("(aviso: perfil.json nao encontrado; o perfil e conferido so por estar preenchido)")
    imprimir(conferir_pasta_de_logs(raiz, perfil_ids), raiz)
    return 0


if __name__ == "__main__":
    sys.exit(main())
