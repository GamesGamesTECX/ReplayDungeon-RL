import argparse
import json
import math
import os
import statistics
import time
from collections import Counter, defaultdict

from Scripts import caminhos

from stable_baselines3.common.vec_env import VecFrameStack

from Scripts.treino.mascara_habilidade import carregar_modelo, prever, probabilidades

from Scripts.treino.treinar import RUNNER_EXE
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv

from Scripts.metricas.calculo.aplicar_regua import (ABILITY, ACTIONS, BANDS, DECISION_SECONDS, DEST_OF_ACTION, GRID_SIZE,
                            SAFE_WINDOW, SPIKE_BAIXO_FOLGA, SPIKE_BAIXO_IMINENTE, SPIKE_BAIXO_MEIO, UP, WAIT,
                            build_record, cell_kind, grid_for_decision, sweep_from_stacked, telegrafo_avisou)

CHANNEL_VALUES = 4 * GRID_SIZE

VISIBLE_LETHAL = ("SPIKE_CIMA", "LETHAL", "SHOOTER", "PLAT_CAINDO")


def parse_args():
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--model_path", type=str, required=True)
    p.add_argument("--n_parallel", type=int, default=4)
    p.add_argument("--env_path", type=str, required=True,
                   help="binario do jogo: o do editor (padrao) ou o exportado congelado em que o modelo treinou")
    p.add_argument("--speedup", type=int, default=8)
    p.add_argument("--steps", type=int, default=20000, help="decisoes coletadas (soma dos envs)")
    p.add_argument("--n_stack", type=int, default=4)
    p.add_argument("--deterministic", action="store_true",
                   help="argmax da politica; default eh amostrar (igual ao treino)")
    p.add_argument("--viz", action="store_true")
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--out", type=str, default=None, help="json de saida (default: resultados/gravacao/gravar_registro_regua_<ts>_relatorio.json)")
    p.add_argument("--dump_raw", type=str, default=None, help="salva as decisoes cruas p/ reanalise sem re-rodar o env")
    p.add_argument("--from_raw", type=str, default=None, help="analisa um dump existente, sem abrir o Godot")
    p.add_argument("--probs", action="store_true", help="grava a probabilidade que a politica deu a cada acao")
    p.add_argument("--canais", type=int, default=0,
                   help="grava os 4 canais do candidato 2 nas ultimas N decisoes de cada vida (0 = nao grava)")
    p.add_argument("--procedural", action="store_true",
                   help="repassa --procedural ao jogo: secoes do gerador, uma semente do banco por episodio")
    return p.parse_args()


def newest_channels(vec, n_stack: int) -> list:
    per = len(vec) // max(n_stack, 1)
    frame = vec[len(vec) - per:]
    return [round(float(v), 3) for v in frame[:CHANNEL_VALUES]]


def collect(args):
    env = StableBaselinesGodotEnv(
        env_path=args.env_path,
        show_window=args.viz,
        seed=args.seed,
        n_parallel=args.n_parallel,
        speedup=args.speedup,
        **({"procedural": True} if args.procedural else {}),
    )
    if args.n_stack > 1:
        env = VecFrameStack(env, n_stack=args.n_stack)
    print(f"[DIAG] secoes: {'do gerador (banco de sementes)' if args.procedural else 'manuais'}")

    model_path = args.model_path
    if not os.path.exists(model_path) and os.path.exists(model_path + ".zip"):
        model_path += ".zip"
    assert os.path.exists(model_path), f"Modelo nao encontrado: {args.model_path}"
    print(f"[DIAG] modelo: {os.path.abspath(model_path)}")
    print(f"[DIAG] politica: {'deterministica' if args.deterministic else 'amostrada'}")
    model = carregar_modelo(model_path)

    n = env.num_envs
    trajectories = [[] for _ in range(n)]
    prev_infos = [None] * n
    with_channels = [[] for _ in range(n)]
    collected = 0
    started = time.time()

    obs = env.reset()
    try:
        while collected < args.steps:
            actions, _ = prever(model, obs, deterministic=args.deterministic)
            probs = probabilidades(model, obs) if args.probs else None
            channels = [newest_channels(obs["obs"][i], args.n_stack) for i in range(n)] if args.canais else None
            grids = [grid_for_decision(prev_infos[i], obs["obs"][i], args.n_stack) for i in range(n)]
            sweeps = [sweep_from_stacked(obs["obs"][i], args.n_stack) for i in range(n)]
            obs, _rewards, dones, infos = env.step(actions)
            for i in range(n):
                ctx = prev_infos[i]
                info = infos[i] if isinstance(infos[i], dict) else {}
                if ctx is not None:
                    act = int(actions[i][0]) if hasattr(actions[i], "__len__") else int(actions[i])
                    record = build_record(ctx, act, info, bool(dones[i]), grids[i], sweeps[i])
                    if probs is not None:
                        record["probs"] = [round(float(v), 4) for v in probs[i]]
                    if channels is not None:
                        record["canais"] = channels[i]
                        with_channels[i].append(record)
                        if len(with_channels[i]) > args.canais:
                            with_channels[i].pop(0).pop("canais", None)
                    trajectories[i].append(record)
                    collected += 1
                if dones[i]:
                    with_channels[i] = []
                prev_infos[i] = None if dones[i] else info
            if collected % 2000 < n:
                rate = collected / max(time.time() - started, 1e-6)
                print(f"[DIAG] {collected}/{args.steps} decisoes ({rate:.0f}/s)")
    except (KeyboardInterrupt, ConnectionError, ConnectionResetError) as e:
        print(f"[DIAG] coleta encerrada ({type(e).__name__}) com {collected} decisoes.")
    finally:
        try:
            env.close()
        except Exception:
            pass
    return trajectories


def pct(part: int, total: int) -> float:
    return 100.0 * part / total if total else 0.0


def analyze(trajectories):
    steps = [r for traj in trajectories for r in traj]
    live = [r for r in steps if r["can_move"] and not r["web"]]
    out = {"n_steps": len(steps), "n_live": len(live)}

    print(f"\n{'='*78}\nDECISOES: {len(steps)} total | {len(live)} efetivas (can_move, fora da web)")
    print(f"Ignoradas pelo env: {pct(len(steps)-len(live), len(steps)):.1f}% "
          f"(acao descartada, nao conta como escolha do agente)")

    print(f"\n{'-'*78}\n[A] ACAO x CELULA A FRENTE (a pergunta: o WAIT eh condicional ao perigo?)")
    print(f"{'frente':<14}{'n':>7}  " + "".join(f"{a:>8}" for a in ACTIONS))
    by_front = defaultdict(list)
    for r in live:
        by_front[r["front"]].append(r)
    table = {}
    for kind, rows in sorted(by_front.items(), key=lambda kv: -len(kv[1])):
        counts = Counter(r["action"] for r in rows)
        row = [pct(counts.get(a, 0), len(rows)) for a in range(len(ACTIONS))]
        table[kind] = {"n": len(rows), "acoes_pct": {ACTIONS[a]: round(row[a], 1) for a in range(len(ACTIONS))}}
        if len(rows) >= 20:
            print(f"{kind:<14}{len(rows):>7}  " + "".join(f"{v:>7.1f}%" for v in row))
    out["acao_por_frente"] = table

    wait_all = pct(sum(1 for r in live if r["action"] == WAIT), len(live))
    danger = [r for r in live if r["front"] in ("SPIKE_CIMA", "LETHAL", "PLAT_CAINDO")]
    safe = [r for r in live if r["front"] in ("CHAO", "MOEDA", "PLATAFORMA")]
    wait_danger = pct(sum(1 for r in danger if r["action"] == WAIT), len(danger))
    wait_safe = pct(sum(1 for r in safe if r["action"] == WAIT), len(safe))
    lift = wait_danger / wait_safe if wait_safe else float("nan")
    print(f"\nWAIT global {wait_all:.1f}% | com perigo letal a frente {wait_danger:.1f}% "
          f"(n={len(danger)}) | com chao livre {wait_safe:.1f}% (n={len(safe)})")
    print(f"RAZAO perigo/seguro = {lift:.2f}x  (1.0 = WAIT indiferente ao perigo)")
    out["wait"] = {"global_pct": round(wait_all, 2), "perigo_pct": round(wait_danger, 2),
                   "seguro_pct": round(wait_safe, 2), "razao": round(lift, 2) if lift == lift else None,
                   "n_perigo": len(danger), "n_seguro": len(safe)}

    print(f"\n{'-'*78}\n[B] TRAVESSIA DE SPIKE ABAIXADO (dt = segundos ate o spike subir)")
    hidden = [r for r in live if r["front"] == "SPIKE_BAIXO"]
    crossed = [r for r in hidden if r["action"] == UP]
    if hidden:
        base = statistics.mean(r["dt_front"] for r in hidden)
        print(f"Oportunidades: {len(hidden)} | avancou (UP) em {len(crossed)} ({pct(len(crossed), len(hidden)):.1f}%)")
        print(f"dt medio disponivel (baseline cego)      : {base:.2f}s")
        if crossed:
            got = statistics.mean(r["dt_front"] for r in crossed)
            risky = sum(1 for r in crossed if r["dt_front"] < SAFE_WINDOW)
            print(f"dt medio no momento em que ATRAVESSOU    : {got:.2f}s")
            print(f"DIFERENCA: {got - base:+.2f}s  (0 = escolha cega; positivo = espera a janela abrir)")
            print(f"Travessias com janela < {SAFE_WINDOW:.2f}s (nao da tempo de sair): "
                  f"{risky} ({pct(risky, len(crossed)):.1f}%)")
            out["travessia"] = {
                "n_oportunidades": len(hidden), "n_atravessou": len(crossed),
                "dt_baseline": round(base, 3), "dt_ao_atravessar": round(got, 3),
                "ganho_s": round(got - base, 3),
                "janela_curta_pct": round(pct(risky, len(crossed)), 1),
            }
    else:
        print("Sem amostras de spike abaixado a frente.")

    print(f"\n{'-'*78}\n[C] ESPERA NA FRENTE DE SPIKE LEVANTADO (dt = segundos ate ele abaixar)")
    runs = _wait_runs(trajectories)
    spike_runs = [r for r in runs if r["front_inicial"] == "SPIKE_CIMA"]
    all_up_front = [r for r in live if r["front"] == "SPIKE_CIMA"]
    if all_up_front:
        wait_up = sum(1 for r in all_up_front if r["action"] == WAIT)
        step_in = sum(1 for r in all_up_front if r["action"] == UP)
        print(f"Decisoes com spike LEVANTADO a frente: {len(all_up_front)} | "
              f"WAIT {pct(wait_up, len(all_up_front)):.1f}% | UP (entra nele) {pct(step_in, len(all_up_front)):.1f}%")
        out["frente_spike_cima"] = {"n": len(all_up_front),
                                    "wait_pct": round(pct(wait_up, len(all_up_front)), 1),
                                    "up_pct": round(pct(step_in, len(all_up_front)), 1)}
    print(f"Sequencias de WAIT: {len(runs)} | iniciadas com spike levantado a frente: {len(spike_runs)}")
    if runs:
        lens = [r["duracao"] for r in runs]
        print(f"Duracao das esperas: mediana {statistics.median(lens):.0f} decisoes, "
              f"max {max(lens)} | 1 decisao = {DECISION_SECONDS:.2f}s")
        inicio = Counter(r["front_inicial"] for r in runs)
        print("Onde comeca a esperar: " + " ".join(f"{k}:{pct(v, len(runs)):.0f}%"
                                                   for k, v in inicio.most_common(6)))
        out["esperas"] = {"n": len(runs), "mediana_decisoes": statistics.median(lens),
                          "por_contexto_inicial": dict(inicio)}
    if spike_runs:
        needed = [math.ceil(r["dt_inicial"] / DECISION_SECONDS) for r in spike_runs]
        held = [r["duracao"] for r in spike_runs]
        soltou_no_flip = sum(1 for r in spike_runs if r["front_final"] == "SPIKE_BAIXO")
        soltou_cedo = sum(1 for r in spike_runs if r["front_final"] == "SPIKE_CIMA")
        print(f"Esperou o necessario? mediana necessaria {statistics.median(needed):.0f} decisoes, "
              f"mediana esperada {statistics.median(held):.0f}")
        print(f"Soltou COM o spike ja abaixado: {pct(soltou_no_flip, len(spike_runs)):.1f}% | "
              f"soltou com ele AINDA levantado: {pct(soltou_cedo, len(spike_runs)):.1f}%")
        out["espera_em_spike"] = {
            "n": len(spike_runs),
            "mediana_necessaria": statistics.median(needed),
            "mediana_esperada": statistics.median(held),
            "soltou_apos_flip_pct": round(pct(soltou_no_flip, len(spike_runs)), 1),
            "soltou_antes_flip_pct": round(pct(soltou_cedo, len(spike_runs)), 1),
        }

    print(f"\n{'-'*78}\n[F] RISCO ASSUMIDO POR DECISAO (o mesmo comportamento de [D], sem depender de morrer)")
    risco = Counter()
    n_escolha = len(live)
    for r in live:
        destino = r[DEST_OF_ACTION[r["action"]]]
        if destino in VISIBLE_LETHAL:
            risco["letal_visivel"] += 1
        elif destino == "GAP":
            risco["buraco"] += 1
        elif destino == "AVISO":
            risco["celula_de_alerta"] += 1
    letal = risco["letal_visivel"]
    buraco = risco["buraco"]
    print(f"Decisoes com destino LETAL ja visivel na obs: {letal} ({pct(letal, n_escolha):.2f}%)")
    print(f"Decisoes com destino BURACO: {buraco} ({pct(buraco, n_escolha):.2f}%)")
    print(f"Decisoes com destino em celula de ALERTA (-0.4, legal mas vira perigo): "
          f"{risco['celula_de_alerta']} ({pct(risco['celula_de_alerta'], n_escolha):.2f}%)")
    out["risco_assumido"] = {
        "n_decisoes": n_escolha,
        "letal_visivel_pct": round(pct(letal, n_escolha), 3),
        "buraco_pct": round(pct(buraco, n_escolha), 3),
        "alerta_pct": round(pct(risco["celula_de_alerta"], n_escolha), 3),
        "letal_ou_buraco_pct": round(pct(letal + buraco, n_escolha), 3),
    }

    print(f"\n{'-'*78}\n[E] PORTAO DE TIMING (frente letal e laterais tambem letais/vazias: so da para esperar)")
    gates = [r for r in live if r["front"] in ("SPIKE_CIMA", "LETHAL")
             and r["left"] in ("SPIKE_CIMA", "LETHAL", "GAP", "SHOOTER")
             and r["right"] in ("SPIKE_CIMA", "LETHAL", "GAP", "SHOOTER")]
    if gates:
        counts = Counter(r["action"] for r in gates)
        print(f"Decisoes em portao: {len(gates)} | " + " ".join(
            f"{ACTIONS[a]}:{pct(counts.get(a, 0), len(gates)):.1f}%" for a in range(len(ACTIONS))))
        certo = pct(counts.get(WAIT, 0) + counts.get(1, 0), len(gates))
        print(f"Jogada correta (WAIT ou DOWN/recuar): {certo:.1f}% | "
              f"suicida (entrar no hazard): {pct(counts.get(UP, 0), len(gates)):.1f}% | "
              f"lateral inutil: {pct(counts.get(2, 0) + counts.get(3, 0), len(gates)):.1f}%")
        out["portao"] = {"n": len(gates),
                         "acoes_pct": {ACTIONS[a]: round(pct(counts.get(a, 0), len(gates)), 1) for a in range(len(ACTIONS))},
                         "correto_pct": round(certo, 1)}
    else:
        print("Sem amostras de portao fechado.")

    print(f"\n{'-'*78}\n[D] AUTOPSIA DAS MORTES (contexto no instante da decisao fatal)")
    deaths = [r for traj in trajectories for r in traj if r["done"] and r["died"]]
    causes = Counter(r["cause"] for r in deaths)
    print(f"Mortes: {len(deaths)} | " + " ".join(f"{k}:{v} ({pct(v, len(deaths)):.0f}%)"
                                                 for k, v in causes.most_common()))
    trap_deaths = [r for r in deaths if r["cause"] == "trap"]
    verdicts = Counter(_verdict(r) for r in trap_deaths)
    for verdict, count in verdicts.most_common():
        print(f"  {pct(count, len(trap_deaths)):>5.1f}%  {verdict}  (n={count})")
    out["mortes"] = {"n": len(deaths), "causas": dict(causes),
                     "trap_veredito": {k: v for k, v in verdicts.items()}}

    entrou = [r for r in trap_deaths
              if r[DEST_OF_ACTION[r["action"]]] == "SPIKE_CIMA" and r["dt_dest"] >= 0.0]
    print(f"\n{'-'*78}\n[K] AO ENTRAR NUM SPIKE LEVANTADO, QUANTO FALTAVA PARA ELE ABAIXAR?")
    if entrou:
        faixas = {"errou por 1 decisao (<0,4s)": 0, "faltava pouco (0,4 a 1,2s)": 0,
                  "desistiu de vez (>1,2s)": 0}
        for r in entrou:
            d = r["dt_dest"]
            if d < 0.4:
                faixas["errou por 1 decisao (<0,4s)"] += 1
            elif d < 1.2:
                faixas["faltava pouco (0,4 a 1,2s)"] += 1
            else:
                faixas["desistiu de vez (>1,2s)"] += 1
        for k, v in faixas.items():
            print(f"   {v:4d}  {pct(v, len(entrou)):5.1f}%  {k}")
        print(f"   dt mediano ao entrar: {statistics.median(r['dt_dest'] for r in entrou):.2f}s"
              f"  (n={len(entrou)})")
        out["entrou_no_spike"] = {"n": len(entrou),
                                  "faixas": faixas,
                                  "dt_mediano": round(statistics.median(r["dt_dest"] for r in entrou), 2)}
    else:
        print("   sem amostra (nenhuma morte entrando em spike levantado com dt legivel)")

    print(f"\n{'-'*78}\n[L] TRAUMA NO INSTANTE EM QUE ELE LARGA A ESPERA")
    largou_cedo: list = []
    largou_ok: list = []
    for traj in trajectories:
        for i in range(len(traj) - 1):
            r, nxt = traj[i], traj[i + 1]
            if r["action"] != WAIT or nxt["action"] == WAIT or not r["can_move"]:
                continue
            if r["front"] != "SPIKE_CIMA":
                continue
            (largou_cedo if nxt["front"] == "SPIKE_CIMA" else largou_ok).append(r["trauma"])
    def _stale(t: float) -> float:
        return 600.0 * (max(t, 0.0) ** 0.5)
    for nome, amostra in (("largou com o spike AINDA levantado", largou_cedo),
                          ("largou com ele ja abaixado", largou_ok)):
        if amostra:
            tm = statistics.median(amostra)
            print(f"   {nome:36s} n={len(amostra):4d}  trauma mediano {tm:.3f}"
                  f"  ~ stale {_stale(tm):.0f} frames ({_stale(tm)/24:.1f} decisoes)")
        else:
            print(f"   {nome:36s} sem amostra")
    if largou_cedo:
        out["trauma_ao_largar"] = {"n": len(largou_cedo),
                                   "trauma_mediano": round(statistics.median(largou_cedo), 4)}

    previsiveis = sum(v for k, v in verdicts.items() if k.startswith("EVITAVEL"))
    if trap_deaths:
        print(f"\nEVITAVEL com a obs atual: {pct(previsiveis, len(trap_deaths)):.1f}% das mortes por trap")
        cegas = sum(v for k, v in verdicts.items() if k.startswith("CEGO"))
        outras = len(trap_deaths) - previsiveis - cegas
        print(f"CEGO de verdade (telegrafo dizia que dava tempo): "
              f"{pct(cegas, len(trap_deaths)):.1f}%")
        print(f"HAZARD MOVEL / outro: {pct(outras, len(trap_deaths)):.1f}%")

    entrou_baixo = [r for r in trap_deaths
                    if r[DEST_OF_ACTION[r["action"]]] == "SPIKE_BAIXO" and r["dt_dest"] >= 0.0]
    print(f"\n{'-'*78}\n[M] AO ENTRAR NUM SPIKE ABAIXADO, ELE JA ESTAVA QUASE LEVANTANDO?")
    if entrou_baixo:
        avisou = [r for r in entrou_baixo if _telegrafo_avisou(r["val_dest"])]
        print(f"   entrou em spike abaixado e morreu: {len(entrou_baixo)}")
        print(f"   o telegrafo JA marcava iminente:   {len(avisou)} "
              f"({pct(len(avisou), len(entrou_baixo)):.1f}%)  <- evitavel, ele viu e entrou")
        print(f"   valor mediano da celula ao entrar: "
              f"{statistics.median(r['val_dest'] for r in entrou_baixo):.3f}"
              f"   (-0.34 = folga cheia, -0.46 = sobe agora)")
        print(f"   dt mediano ao entrar: "
              f"{statistics.median(r['dt_dest'] for r in entrou_baixo):.2f}s")
        out["entrou_spike_abaixado"] = {
            "n": len(entrou_baixo), "telegrafo_avisava": len(avisou),
            "val_mediano": round(statistics.median(r["val_dest"] for r in entrou_baixo), 3)}
    else:
        print("   sem amostra")
        out["mortes"]["evitavel_pct"] = round(pct(previsiveis, len(trap_deaths)), 1)
    print("")
    print("-" * 78)
    print("[G] O AVISO EMPURRA PARA O BURACO? (com aviso ao redor x sem - o 2o e o controle)")
    VIZINHOS = ("front", "left", "right", "back")
    com_aviso = [r for r in live if any(r[k] in ("AVISO", "SPIKE_BAIXO") for k in VIZINHOS)]
    sem_aviso = [r for r in live if not any(r[k] in ("AVISO", "SPIKE_BAIXO") for k in VIZINHOS)]

    def _buraco_pct(rows):
        if not rows:
            return 0.0
        return pct(sum(1 for r in rows if r[DEST_OF_ACTION[r["action"]]] == "GAP"), len(rows))

    b_com = _buraco_pct(com_aviso)
    b_sem = _buraco_pct(sem_aviso)
    razao = b_com / b_sem if b_sem else float("nan")
    print(f"destino BURACO com aviso ao redor  : {b_com:.2f}%  (n={len(com_aviso)})")
    print(f"destino BURACO sem aviso (CONTROLE): {b_sem:.2f}%  (n={len(sem_aviso)})")
    print(f"RAZAO = {razao:.2f}x   (1.0 = o aviso NAO empurra para o buraco)")
    out["aviso_empurra"] = {
        "buraco_com_aviso_pct": round(b_com, 3), "n_com_aviso": len(com_aviso),
        "buraco_sem_aviso_pct": round(b_sem, 3), "n_sem_aviso": len(sem_aviso),
        "razao": round(razao, 3) if razao == razao else None,
    }

    print("")
    print("-" * 78)
    print("[H] DE QUE O AGENTE CAI (death_cause diz so 'fall'; death_source diz qual)")
    quedas = Counter(r["source"] for r in steps if r["died"] and r["cause"] == "fall")
    total_q = sum(quedas.values())
    for src, qtd in quedas.most_common():
        print(f"   {str(src):<22} {qtd:5d}  {pct(qtd, total_q):5.1f}%")
    out["queda_por_fonte"] = {"n": total_q, "fontes": dict(quedas)}

    print("")
    print("-" * 78)
    print("[I] AO ESCOLHER O BURACO, QUE ALTERNATIVA EXISTIA?")
    SEGURO = ("CHAO", "MOEDA", "PLATAFORMA", "BAU")
    ARRISCADO = ("AVISO", "SPIKE_BAIXO", "WEB", "GOLEM")
    MOVIMENTOS = ("front", "back", "left", "right")

    escolheu_buraco = [r for r in live if r[DEST_OF_ACTION[r["action"]]] == "GAP"]
    n_b = len(escolheu_buraco)
    if n_b:
        com_seguro = [r for r in escolheu_buraco if any(r[k] in SEGURO for k in MOVIMENTOS)]
        so_arriscado = [r for r in escolheu_buraco
                        if r not in com_seguro and any(r[k] in ARRISCADO for k in MOVIMENTOS)]
        sem_saida = [r for r in escolheu_buraco
                     if not any(r[k] in SEGURO + ARRISCADO for k in MOVIMENTOS)]
        wait_ok = [r for r in sem_saida if r["self"] in SEGURO + ARRISCADO]
        print(f"decisoes que escolheram BURACO: {n_b}")
        print(f"  tinha movimento SEGURO disponivel   : {len(com_seguro):5d}  {pct(len(com_seguro), n_b):5.1f}%  <- erro EVITAVEL")
        print(f"  so tinha movimento ARRISCADO        : {len(so_arriscado):5d}  {pct(len(so_arriscado), n_b):5.1f}%")
        print(f"  nenhum movimento viavel (encurralado): {len(sem_saida):5d}  {pct(len(sem_saida), n_b):5.1f}%")
        print(f"     destes, WAIT era viavel          : {len(wait_ok):5d}  {pct(len(wait_ok), max(len(sem_saida),1)):5.1f}% dos encurralados")
        outros = [r for r in live if r[DEST_OF_ACTION[r["action"]]] != "GAP"]
        ctrl = pct(sum(1 for r in outros if any(r[k] in SEGURO for k in MOVIMENTOS)), len(outros)) if outros else 0.0
        print(f"  CONTROLE - mesma conta nas decisoes que NAO escolheram buraco: {ctrl:.1f}% tinham movimento seguro")
        out["buraco_alternativa"] = {
            "n": n_b,
            "com_movimento_seguro_pct": round(pct(len(com_seguro), n_b), 1),
            "so_arriscado_pct": round(pct(len(so_arriscado), n_b), 1),
            "encurralado_pct": round(pct(len(sem_saida), n_b), 1),
            "encurralado_com_wait_viavel": len(wait_ok),
            "controle_com_movimento_seguro_pct": round(ctrl, 1),
        }
    else:
        print("nenhuma decisao escolheu buraco nesta amostra")

    _buraco_por_direcao(trajectories, out)
    _buraco_por_secao(trajectories, out)
    _spike_oportunidades(live, out)

    print("")
    print("-" * 78)
    print("[J] DISTANCIA POR EPISODIO (medida, modelo congelado)")
    finais = [r for traj in trajectories for r in traj if r["done"]]
    dists = [r["distance"] for r in finais if r["distance"] is not None]
    if dists:
        dists_sorted = sorted(dists)
        mediana = dists_sorted[len(dists_sorted) // 2]
        mortos = [r["distance"] for r in finais if r["died"] and r["distance"] is not None]
        vivos = [r["distance"] for r in finais if not r["died"] and r["distance"] is not None]
        print(f"episodios encerrados: {len(finais)}  |  avg_dist = {sum(dists)/len(dists):.2f}"
              f"  |  mediana = {mediana:.1f}  |  max = {max(dists):.0f}")
        if mortos:
            print(f"   ao MORRER   n={len(mortos):4d}  avg_dist={sum(mortos)/len(mortos):.2f}")
        if vivos:
            print(f"   por TIMEOUT n={len(vivos):4d}  avg_dist={sum(vivos)/len(vivos):.2f}")
        out["distancia"] = {
            "n_episodios": len(finais),
            "avg_dist": round(sum(dists)/len(dists), 3),
            "mediana": round(float(mediana), 1),
            "max": round(float(max(dists)), 1),
            "avg_dist_ao_morrer": round(sum(mortos)/len(mortos), 3) if mortos else None,
            "n_timeout": len(vivos),
        }
    else:
        print("nenhum episodio encerrado com distance no info")

    _habilidade(trajectories, out)
    return out


def _habilidade(trajectories, out) -> None:
    print("")
    print("-" * 78)
    print("[K] HABILIDADE (v7): ela chegou a ser usada?")
    decisoes = [r for traj in trajectories for r in traj]
    finais = [r for r in decisoes if r["done"] and r["ep_ability_uses"] is not None]
    if not decisoes:
        print("sem decisoes")
        return
    apertos = [r for r in decisoes if r["action"] == ABILITY]
    sem_carga = [r for r in apertos if r["ability_charge"] < 1.0]
    pct_aperto = 100.0 * len(apertos) / len(decisoes)
    print(f"decisoes ABILITY: {len(apertos)} de {len(decisoes)} ({pct_aperto:.2f}%)"
          f"  |  delas SEM carga (viraram esperar): {len(sem_carga)}")
    if finais:
        usos = [r["ep_ability_uses"] for r in finais]
        uteis = [r["ep_ability_useful"] for r in finais]
        total_usos = sum(usos)
        total_uteis = sum(uteis)
        com_uso = sum(1 for u in usos if u > 0)
        util_pct = (100.0 * total_uteis / total_usos) if total_usos else 0.0
        print(f"usos por episodio: media {total_usos/len(usos):.2f}"
              f"  |  episodios com pelo menos 1 uso: {com_uso}/{len(usos)}"
              f"  ({100.0*com_uso/len(usos):.1f}%)")
        print(f"usos APROVEITADOS (o agente atravessou o que a onda abriu): {total_uteis}"
              f" de {total_usos}  ({util_pct:.1f}%)")
        if total_usos == 0:
            print(">> A HABILIDADE NAO FOI USADA NENHUMA VEZ. Nada mais nesta secao importa;")
            print(">> o primeiro diagnostico e medir se a carga chega a completar.")
        out["habilidade"] = {
            "decisoes_ability": len(apertos),
            "decisoes_ability_pct": round(pct_aperto, 3),
            "apertos_sem_carga": len(sem_carga),
            "usos_por_episodio": round(total_usos / len(usos), 3),
            "episodios_com_uso_pct": round(100.0 * com_uso / len(usos), 1),
            "usos_totais": total_usos,
            "usos_aproveitados": total_uteis,
            "usos_aproveitados_pct": round(util_pct, 1),
        }
    else:
        print("nenhum episodio encerrado com os contadores da habilidade no info")


CELULA_SEGURA = ("CHAO", "MOEDA", "PLATAFORMA", "BAU")
CELULA_ARRISCADA = ("AVISO", "SPIKE_BAIXO", "WEB", "GOLEM")
DIR_AVANCO = ("front", "left", "right")


def _tem_saida_boa(r: dict) -> bool:
    return any(r[k] in CELULA_SEGURA for k in DIR_AVANCO)


def _olhar_para_tras(traj: list, j: int, n: int = 3) -> tuple:
    bons = 0
    vistos = 0
    k = j - 1
    while k >= 0 and vistos < n:
        if traj[k]["done"]:
            break
        if _tem_saida_boa(traj[k]):
            bons += 1
        vistos += 1
        k -= 1
    return bons, vistos


def _buraco_por_direcao(trajectories: list, out: dict) -> None:
    boa, so_atras, so_arriscado, sem_saida = [], [], [], []
    lookback = {"tinha_e_perdeu": 0, "nunca_teve": 0, "sem_historico": 0}
    for traj in trajectories:
        for j, r in enumerate(traj):
            if not r["can_move"] or r["web"]:
                continue
            if r[DEST_OF_ACTION[r["action"]]] != "GAP":
                continue
            if _tem_saida_boa(r):
                boa.append(r)
            elif r["back"] in CELULA_SEGURA:
                so_atras.append(r)
            elif any(r[k] in CELULA_ARRISCADA for k in ("front", "back", "left", "right")):
                so_arriscado.append(r)
            else:
                sem_saida.append(r)
            bons, vistos = _olhar_para_tras(traj, j)
            if vistos == 0:
                lookback["sem_historico"] += 1
            elif bons > 0:
                lookback["tinha_e_perdeu"] += 1
            else:
                lookback["nunca_teve"] += 1
    n = len(boa) + len(so_atras) + len(so_arriscado) + len(sem_saida)
    print(f"\n{'-'*78}\n[N] ESCOLHEU BURACO: a alternativa era AVANCAR ou so RECUAR?")
    if not n:
        print("   nenhuma decisao escolheu buraco nesta amostra")
        return
    print(f"   decisoes que escolheram buraco: {n}")
    print(f"     saida boa (frente/lado, sem perder progresso): {len(boa):4d}  {pct(len(boa), n):5.1f}%  <- erro EVITAVEL de verdade")
    print(f"     so dava para RECUAR (custa progresso e trauma): {len(so_atras):4d}  {pct(len(so_atras), n):5.1f}%")
    print(f"     so sobrava opcao arriscada                    : {len(so_arriscado):4d}  {pct(len(so_arriscado), n):5.1f}%")
    print(f"     encurralado                                   : {len(sem_saida):4d}  {pct(len(sem_saida), n):5.1f}%")
    print(f"   nas 3 decisoes ANTERIORES a escolha do buraco:")
    print(f"     ja tinha saida boa antes e chegou ate aqui: {lookback['tinha_e_perdeu']:4d}  "
          f"{pct(lookback['tinha_e_perdeu'], n):5.1f}%  <- o erro comecou antes")
    print(f"     nunca teve saida boa no trecho            : {lookback['nunca_teve']:4d}  "
          f"{pct(lookback['nunca_teve'], n):5.1f}%  <- ja chegou sem opcao")
    out["buraco_por_direcao"] = {
        "n": n,
        "saida_boa_pct": round(pct(len(boa), n), 1),
        "so_recuar_pct": round(pct(len(so_atras), n), 1),
        "so_arriscado_pct": round(pct(len(so_arriscado), n), 1),
        "encurralado_pct": round(pct(len(sem_saida), n), 1),
        "lookback": lookback,
    }


def _buraco_por_secao(trajectories: list, out: dict) -> None:
    escolhas, mortes, decisoes = Counter(), Counter(), Counter()
    for traj in trajectories:
        for r in traj:
            decisoes[r["map"]] += 1
            if r["can_move"] and not r["web"] and r[DEST_OF_ACTION[r["action"]]] == "GAP":
                escolhas[r["map"]] += 1
            if r["done"] and r["died"] and r["source"] == "void":
                mortes[r["map"]] += 1
    print(f"\n{'-'*78}\n[O] BURACO POR SECAO (top 12 por mortes em void)")
    if not mortes:
        print("   nenhuma morte por void nesta amostra")
        return
    total_m = sum(mortes.values())
    acum = 0
    print(f"   {'secao':<16}{'decisoes':>9}{'escolheu buraco':>17}{'mortes void':>13}{'% das mortes':>14}{'acum':>7}")
    for sec, m in mortes.most_common(12):
        acum += m
        print(f"   {sec:<16}{decisoes[sec]:>9}{escolhas[sec]:>17}{m:>13}{100.0*m/total_m:>13.1f}%{100.0*acum/total_m:>6.0f}%")
    print(f"   secoes distintas com morte em void: {len(mortes)}")
    out["buraco_por_secao"] = {
        "n_mortes_void": total_m,
        "n_secoes": len(mortes),
        "top": [{"secao": s, "mortes": m, "escolhas": escolhas[s], "decisoes": decisoes[s]}
                for s, m in mortes.most_common(12)],
    }


def _spike_oportunidades(live: list, out: dict) -> None:
    opp = [r for r in live if r["front"] == "SPIKE_BAIXO" and r["dt_front"] >= 0.0]
    if not opp:
        print(f"\n{'-'*78}\n[P] sem oportunidades de spike abaixado nesta amostra")
        return
    entrou = [r for r in opp if r["action"] == UP]
    apertada = [r for r in entrou if r["dt_front"] < SAFE_WINDOW]
    apertada_com_saida = [r for r in apertada if _tem_saida_boa(r)]
    print(f"\n{'-'*78}\n[P] SPIKE ABAIXADO A FRENTE: quantas vezes ele entrou sem tempo?")
    print(f"   oportunidades (spike abaixado a frente): {len(opp)}")
    print(f"   entrou                                 : {len(entrou):5d}  {pct(len(entrou), len(opp)):5.1f}%  <- guarda: nao pode desabar")
    print(f"   entrou com menos de {SAFE_WINDOW:.3f}s (erro)    : {len(apertada):5d}  "
          f"{pct(len(apertada), len(opp)):5.1f}% das oportunidades  |  {pct(len(apertada), max(len(entrou),1)):5.1f}% das entradas")
    print(f"     destas, tinha saida boa disponivel   : {len(apertada_com_saida):5d}  "
          f"{pct(len(apertada_com_saida), max(len(apertada),1)):5.1f}%  <- erro EVITAVEL")
    out["spike_oportunidades"] = {
        "n_oportunidades": len(opp),
        "entrou": len(entrou),
        "entrou_pct": round(pct(len(entrou), len(opp)), 1),
        "apertada": len(apertada),
        "apertada_pct_oportunidades": round(pct(len(apertada), len(opp)), 2),
        "apertada_pct_entradas": round(pct(len(apertada), max(len(entrou), 1)), 1),
        "apertada_com_saida": len(apertada_com_saida),
    }


def _wait_runs(trajectories):
    runs = []
    for traj in trajectories:
        i = 0
        while i < len(traj):
            if traj[i]["action"] != WAIT or not traj[i]["can_move"]:
                i += 1
                continue
            start = i
            while i < len(traj) and traj[i]["action"] == WAIT and not traj[i]["done"]:
                i += 1
            end = min(i, len(traj) - 1)
            runs.append({
                "duracao": i - start,
                "front_inicial": traj[start]["front"],
                "dt_inicial": traj[start]["dt_front"],
                "front_final": traj[end]["front"],
                "acao_final": ACTIONS[traj[end]["action"]] if end > start else "-",
            })
            i += 1
    return runs


_telegrafo_avisou = telegrafo_avisou


def _verdict(r: dict) -> str:
    act = r["action"]
    destino = r[DEST_OF_ACTION[act]]
    onde = "avancou para" if act == UP else ("esperou EM CIMA de" if act == WAIT else "moveu para")

    if destino == "SPIKE_CIMA":
        return f"EVITAVEL: {onde} spike LEVANTADO (visivel na obs)"
    if destino in VISIBLE_LETHAL[1:]:
        return f"EVITAVEL: {onde} hazard letal visivel (nao-spike)"
    if destino == "SPIKE_BAIXO":
        if r["dt_dest"] < SAFE_WINDOW:
            if _telegrafo_avisou(r["val_dest"]):
                return "EVITAVEL: entrou em spike abaixado que o TELEGRAFO ja dizia que ia subir"
            return "CEGO: spike subiu na travessia, telegrafo ainda dizia que dava tempo"
        return "OUTRO: pisou em spike abaixado com folga; morreu por hazard movel"
    if r["self"] == "SPIKE_BAIXO" and r["dt_self"] < SAFE_WINDOW:
        if _telegrafo_avisou(r["val_self"]):
            return "EVITAVEL: ficou em spike que o TELEGRAFO ja dizia que ia subir"
        return "CEGO: spike sob os pes subiu, telegrafo ainda dizia que dava tempo"
    return "OUTRO: destino sem hazard visivel; hazard movel alcancou o agente"


def main():
    args = parse_args()
    if args.from_raw:
        with open(args.from_raw, encoding="utf-8") as f:
            trajectories = json.load(f)
        print(f"[DIAG] reanalisando {args.from_raw}")
    else:
        trajectories = collect(args)
    if not any(trajectories):
        print("[DIAG] nenhuma decisao coletada.")
        return
    if args.dump_raw:
        os.makedirs(os.path.dirname(args.dump_raw) or ".", exist_ok=True)
        with open(args.dump_raw, "w", encoding="utf-8") as f:
            json.dump(trajectories, f)
        print(f"[DIAG] decisoes cruas em {os.path.abspath(args.dump_raw)}")
    result = analyze(trajectories)
    result["config"] = {"model": args.model_path, "deterministic": args.deterministic,
                        "steps": args.steps, "speedup": args.speedup, "n_parallel": args.n_parallel,
                        "seed": args.seed, "n_stack": args.n_stack, "env_path": args.env_path,
                        "procedural": args.procedural}
    out_path = args.out or os.path.join(caminhos.GRAVACAO, f"gravar_registro_regua_{time.strftime('%Y-%m-%d_%H%M')}_relatorio.json")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
    print(f"\n[DIAG] json salvo em {os.path.abspath(out_path)}")


if __name__ == "__main__":
    main()
