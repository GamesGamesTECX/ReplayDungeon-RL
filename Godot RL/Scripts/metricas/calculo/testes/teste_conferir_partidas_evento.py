import copy
import csv
import json
import os
import sys
import tempfile

from Scripts.metricas.calculo import conferir_partidas_evento as v

PERFIL_IDS = ["faixa_etaria", "frequencia_jogo", "jogou_antes"]
SEQUENCIA = ["[TRANS]Section_2", "[RISK]Section_10"]
HZ = 60
PASSO = 24
VISAO = [-1.0, 0.0, 0.0, -1.0, -1.0, 0.0]
MORTE_QUEDA_EMPURRADO = {"event": "death", "cause": "fall", "source": "spinner_double", "depth": 10, "trauma": 0.02,
                         "state": "FALLING", "pos_x": 25.5, "pos_z": -11.5, "hazard": VISAO,
                         "pushed_by": "spinner_double", "seconds_since_push": 0.1}
MORTE_INIMIGO = {"event": "death", "cause": "enemy", "source": "bat_circle", "depth": 7, "trauma": 0.0,
                 "state": "DEAD", "pos_x": 22.5, "pos_z": -7.5, "hazard": VISAO, "pushed_by": "",
                 "seconds_since_push": -1.0}


def passos_perfeitos():
    passos = []
    for tentativa, quadro in ((1, 30), (2, 6100), (3, 12100)):
        x, z = 22, -1
        for k in range(8):
            empurrao = tentativa == 1 and k == 4
            nx, nz = (x + 3, z) if empurrao else (x, z - 1)
            passos.append({"frame_start": quadro, "t_start": "%.3f" % (quadro / HZ), "frame_end": quadro + 5,
                           "t_end": "%.3f" % ((quadro + 5) / HZ), "attempt": tentativa, "lap": 0, "seq_index": 0,
                           "section": SEQUENCIA[0], "from_x": x, "from_z": z, "to_x": nx, "to_z": nz, "depth": -nz,
                           "pushed_by": "spinner_double" if empurrao else "",
                           "hazard_before": "0.0000;0.0000;1.0000;0.0000;-1.0000;0.0000",
                           "target_before": "" if empurrao else "0.0000", "spike_dt_to": "-1.0000"})
            x, z = nx, nz
            quadro += 30
    return passos


def run_perfeita(modo="logged", run_seconds=300):
    quadros_total = run_seconds * HZ
    sessao = {
        "build_id": "teste", "session_id": "p_0123456789" if modo == "logged" else "agent_0123456789",
        "mode": modo, "status": "ended", "started_at": "2026-10-20 09:00:00",
        "consent": modo == "logged",
        "profile": {"faixa_etaria": "18 a 24", "frequencia_jogo": "Todos os dias", "jogou_antes": "Não"}
        if modo == "logged" else {},
        "event_sequence": list(SEQUENCIA), "run_seconds": run_seconds, "physics_hz": HZ,
        "sample_every_frames": PASSO,
        "items_per_section": {s: {"coins": 2, "chests": 1} for s in SEQUENCIA},
        "ended_at": "2026-10-20 09:05:00", "end_reason": "time_up", "frames": quadros_total,
        "seconds_played": float(run_seconds),
        "totals": {"attempts": 3, "deaths": {"fall": 1, "enemy": 1}, "section_exits": 2, "pickups": 0,
                   "chests_opened": 0, "ability_uses": 2, "ability_useful": 1,
                   "ability_useful_controller": 1 if modo == "agent" else 0, "max_distance": 0, "max_lap": 0},
    }
    if modo == "agent":
        sessao["policy_weights_sha256"] = "a" * 64
    amostras = []
    for quadro in range(PASSO, quadros_total + 1, PASSO):
        passo = quadro // PASSO
        secao = "Base" if passo < 10 else SEQUENCIA[(passo // 40) % len(SEQUENCIA)]
        linha = {c: "0" for c in v.COLUNAS}
        linha.update({"frame": str(quadro), "t": "%.3f" % (quadro / HZ), "attempt": "1", "lap": "0",
                      "seq_index": "0", "pos_x": "%.3f" % (21.5 + passo % 3), "pos_z": "%.3f" % (-passo % 50),
                      "state": "MOVING" if passo % 2 else "IDLE", "input": "UP", "map_name": secao,
                      "hazard": ";".join("%.4f" % ((passo + k) % 4 * 0.25) for k in range(6))})
        amostras.append(linha)
    eventos = [{"event": "run_start", "frame": 0}, {"event": "attempt_start", "frame": 0, "attempt": 1},
               {"event": "section_enter", "frame": 1}, {"event": "section_exit", "frame": 240},
               {"event": "ability_used", "frame": 3000}, {"event": "ability_useful", "frame": 3030},
               {"event": "ability_used", "frame": 4000},
               dict(MORTE_QUEDA_EMPURRADO, frame=6000), {"event": "attempt_start", "frame": 6090, "attempt": 2},
               {"event": "section_exit", "frame": 9000},
               dict(MORTE_INIMIGO, frame=12000), {"event": "attempt_start", "frame": 12090, "attempt": 3},
               {"event": "run_end", "frame": quadros_total, "reason": "time_up"}]
    return {"sessao": sessao, "amostras": amostras, "eventos": eventos, "passos": passos_perfeitos(), "sem": []}


def gravar(run, pasta):
    os.makedirs(pasta)
    if "session.json" not in run["sem"]:
        with open(os.path.join(pasta, "session.json"), "w", encoding="utf-8") as fh:
            if isinstance(run["sessao"], str):
                fh.write(run["sessao"])
            else:
                json.dump(run["sessao"], fh, ensure_ascii=False, indent=2)
    if "samples.csv" not in run["sem"]:
        with open(os.path.join(pasta, "samples.csv"), "w", encoding="utf-8", newline="") as fh:
            escritor = csv.writer(fh)
            escritor.writerow(v.COLUNAS)
            for a in run["amostras"]:
                escritor.writerow(a if isinstance(a, list) else [a[c] for c in v.COLUNAS])
    if "events.jsonl" not in run["sem"]:
        with open(os.path.join(pasta, "events.jsonl"), "w", encoding="utf-8") as fh:
            for e in run["eventos"]:
                fh.write((e if isinstance(e, str) else json.dumps(e)) + "\n")
    if "steps.csv" not in run["sem"]:
        with open(os.path.join(pasta, "steps.csv"), "w", encoding="utf-8", newline="") as fh:
            escritor = csv.writer(fh)
            escritor.writerow(v.COLUNAS_PASSO)
            for p in run["passos"]:
                escritor.writerow([p[c] for c in v.COLUNAS_PASSO])


def nao_fechou(r):
    s = r["sessao"]
    for chave in ("ended_at", "end_reason", "frames", "seconds_played", "totals"):
        s.pop(chave)
    s["status"] = "running"
    r["amostras"] = [a for a in r["amostras"] if int(a["frame"]) <= 7200]
    r["eventos"] = [e for e in r["eventos"] if e["frame"] <= 7200]
    r["passos"] = [p for p in r["passos"] if p["frame_end"] <= 7200]


def encerrada_antes(r):
    fim = 9010
    s = r["sessao"]
    s.update({"end_reason": "aborted", "frames": fim, "seconds_played": fim / HZ})
    s["totals"]["attempts"] = 2
    s["totals"]["deaths"] = {"fall": 1}
    r["amostras"] = [a for a in r["amostras"] if int(a["frame"]) < fim]
    final = dict(r["amostras"][-1], frame=str(fim), t="%.3f" % (fim / HZ))
    r["amostras"].append(final)
    r["eventos"] = [e for e in r["eventos"] if e["frame"] < fim] + [{"event": "run_end", "frame": fim, "reason": "aborted"}]
    r["passos"] = [p for p in r["passos"] if p["frame_end"] < fim]


def fechada_no_meio(r):
    encerrada_antes(r)
    r["sessao"]["end_reason"] = "closed"
    r["eventos"][-1]["reason"] = "closed"


def motivo_desconhecido(r):
    encerrada_antes(r)
    r["sessao"]["end_reason"] = "crashed"
    r["eventos"][-1]["reason"] = "crashed"


def linha_perdida(r):
    del r["amostras"][100]


def linha_cortada(r):
    r["amostras"][50] = [r["amostras"][50][c] for c in v.COLUNAS][:20]


def visao_vazia(r):
    for a in r["amostras"]:
        a["hazard"] = ""


def visao_parada(r):
    for a in r["amostras"]:
        a["hazard"] = "0.0000;1.0000;0.5000;0.0000;0.0000;0.0000"


def sequencia_vazia(r):
    r["sessao"]["event_sequence"] = []
    r["sessao"]["items_per_section"] = {}


def secao_fora(r):
    for a in r["amostras"][200:205]:
        a["map_name"] = "[RUSH]Section_59"


def evento_ilegivel(r):
    r["eventos"].insert(3, '{"event": "pickup", "frame": 1')


def morte_sem_recomeco(r):
    r["eventos"] = [e for e in r["eventos"] if not (e["event"] == "attempt_start" and e["frame"] == 6090)]
    for e in r["eventos"]:
        if e["event"] == "attempt_start" and e["frame"] == 12090:
            e["attempt"] = 2
    r["sessao"]["totals"]["attempts"] = 2


def totais_errados(r):
    r["sessao"]["totals"]["deaths"] = {"fall": 5}


def sem_eventos(r):
    r["sem"] = ["events.jsonl"]


def perfil_incompleto(r):
    del r["sessao"]["profile"]["jogou_antes"]


def sem_consentimento(r):
    r["sessao"]["consent"] = False


def sem_amostra_final(r):
    r["amostras"] = r["amostras"][:-10]


def sessao_ilegivel(r):
    r["sessao"] = '{"mode": "logged", "status": '


def aproveitamento_sem_evento(r):
    r["eventos"] = [e for e in r["eventos"] if e["event"] != "ability_useful"]


def agente_contas_divergem(r):
    r["sessao"]["totals"]["ability_useful_controller"] = 2


def queda_gravada_tarde(r):
    for e in r["eventos"]:
        if e["event"] == "death" and e["cause"] == "fall":
            e["state"] = "DEAD"


def morte_formato_antigo(r):
    for e in r["eventos"]:
        if e["event"] == "death":
            for campo in ("state", "pos_x", "pos_z", "hazard", "pushed_by", "seconds_since_push"):
                e.pop(campo)


def passo_perdido(r):
    del r["passos"][2]


def passo_proprio_de_2(r):
    r["passos"][1]["to_z"] -= 1


def sem_passos(r):
    r["sem"] = ["steps.csv"]


def passos_vazios(r):
    r["passos"] = []


def passo_sem_visao(r):
    r["passos"][3]["hazard_before"] = ""


def agente_sem_sha(r):
    r["sessao"]["policy_weights_sha256"] = ""


CASOS = [
    ("CONTROLE run perfeita de pessoa", "logged", None, v.COMPLETA, None),
    ("CONTROLE run perfeita do agente", "agent", None, v.COMPLETA, None),
    ("jogo fechado no meio", "logged", nao_fechou, v.NAO_FECHOU, None),
    ("Esc -> Encerrar", "logged", encerrada_antes, v.ENCERRADA_ANTES, None),
    ("janela fechada no X", "logged", fechada_no_meio, v.FECHADA_NO_MEIO, None),
    ("motivo do fim desconhecido", "logged", motivo_desconhecido, v.ENCERRADA_ANTES, "motivo do fim desconhecido"),
    ("amostra perdida", "logged", linha_perdida, v.COMPLETA, "buraco"),
    ("linha cortada", "logged", linha_cortada, v.COMPLETA, "numero de colunas errado"),
    ("visao em volta vazia", "logged", visao_vazia, v.COMPLETA, "visao em volta vazia"),
    ("visao em volta parada", "logged", visao_parada, v.COMPLETA, "visao em volta parada"),
    ("sequencia vazia", "logged", sequencia_vazia, v.COMPLETA, "sequencia de secoes vazia"),
    ("secao fora da sequencia", "logged", secao_fora, v.COMPLETA, "fora da sequencia"),
    ("evento ilegivel", "logged", evento_ilegivel, v.COMPLETA, "ilegivel"),
    ("morte sem recomeco", "logged", morte_sem_recomeco, v.COMPLETA, "sem recomeco"),
    ("totais errados", "logged", totais_errados, v.COMPLETA, "mortes: totais dizem 5"),
    ("events.jsonl faltando", "logged", sem_eventos, v.COMPLETA, "arquivo faltando: events.jsonl"),
    ("perfil incompleto", "logged", perfil_incompleto, v.COMPLETA, "perfil incompleto: falta jogou_antes"),
    ("sem consentimento", "logged", sem_consentimento, v.COMPLETA, "sem consentimento"),
    ("ultimas amostras perdidas", "logged", sem_amostra_final, v.COMPLETA, "nao e o fim da run"),
    ("session.json ilegivel", "logged", sessao_ilegivel, v.ILEGIVEL, "session.json ilegivel"),
    ("agente sem sha256 dos pesos", "agent", agente_sem_sha, v.COMPLETA, "sha256"),
    ("queda gravada no fim da animacao", "logged", queda_gravada_tarde, v.COMPLETA, "depois da animacao"),
    ("morte no formato antigo", "logged", morte_formato_antigo, v.COMPLETA, "registro(s) de morte sem os campos"),
    ("passo perdido", "logged", passo_perdido, v.COMPLETA, "nao comecam onde o anterior terminou"),
    ("passo proprio de 2 celulas", "logged", passo_proprio_de_2, v.COMPLETA, "distancia impossivel"),
    ("steps.csv faltando", "logged", sem_passos, v.COMPLETA, "arquivo faltando: steps.csv"),
    ("andou e nenhum passo gravado", "logged", passos_vazios, v.COMPLETA, "sem nenhum passo"),
    ("passo sem a visao em volta", "logged", passo_sem_visao, v.COMPLETA, "sem as 6 celulas"),
    ("aproveitamento sem o evento", "logged", aproveitamento_sem_evento, v.COMPLETA, "habilidade aproveitada: totais"),
    ("agente: log x controlador", "agent", agente_contas_divergem, v.COMPLETA, "o log contou 1, o controlador do agente 2"),
]


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    falhas = 0
    controle_ok = True
    with tempfile.TemporaryDirectory() as raiz:
        for i, (nome, modo, mudanca, fim_esperado, trecho) in enumerate(CASOS):
            run = run_perfeita(modo)
            if mudanca:
                mudanca(run)
            pasta = os.path.join(raiz, "caso_%02d" % i)
            gravar(copy.deepcopy(run), pasta)
            r = v.conferir_run(pasta, PERFIL_IDS)
            if trecho is None:
                ok = r["fim"] == fim_esperado and not r["defeitos"]
            else:
                ok = r["fim"] == fim_esperado and any(trecho in d for d in r["defeitos"])
            if not ok:
                falhas += 1
                controle_ok = controle_ok and not nome.startswith("CONTROLE")
            print("%s  %-32s fim=%-15s defeitos=%s" % ("ok   " if ok else "FALHA", nome, r["fim"], r["defeitos"]))
    print()
    if not controle_ok:
        print("REPROVADO: o CONTROLE falhou -- o defeito e do conferidor, nao das runs")
    print("APROVADO (%d casos)" % len(CASOS) if falhas == 0 else "REPROVADO (%d de %d casos falharam)" % (falhas, len(CASOS)))
    return 0 if falhas == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
