import argparse
import json
import os
import random
import re
from collections import Counter

from Scripts import caminhos

ACTIONS = ["UP", "DOWN", "LEFT", "RIGHT", "WAIT", "ABILITY"]
UP, DOWN, LEFT, RIGHT, WAIT, ABILITY = range(6)
MOVES = (UP, DOWN, LEFT, RIGHT)

DECISION_SECONDS = 24 / 60.0
SAFE_WINDOW = DECISION_SECONDS + 0.075

BANDS = [
    (-0.92, "GAP"),
    (-0.70, "LETHAL"),
    (-0.55, "PLAT_CAINDO"),
    (-0.48, "SHOOTER"),
    (-0.32, "AVISO"),
    (-0.15, "WEB"),
    (0.10, "CHAO"),
    (0.25, "BAU"),
    (0.40, "GOLEM"),
    (0.75, "PLATAFORMA"),
    (99.0, "MOEDA"),
]

SPIKE_BAIXO_FOLGA = -0.34
SPIKE_BAIXO_IMINENTE = -0.46
SPIKE_BAIXO_MEIO = (SPIKE_BAIXO_FOLGA + SPIKE_BAIXO_IMINENTE) / 2.0

VISION_LATERAL, VISION_FORWARD, VISION_BEHIND = 3, 9, 5
GRID_W = 2 * VISION_LATERAL + 1
GRID_H = VISION_FORWARD + VISION_BEHIND + 1
GRID_SIZE = GRID_W * GRID_H
SELF_RC = (VISION_FORWARD, VISION_LATERAL)
STEP_RC = {UP: (-1, 0), DOWN: (1, 0), LEFT: (0, -1), RIGHT: (0, 1)}

DEST_OF_ACTION = {UP: "front", DOWN: "back", LEFT: "left", RIGHT: "right", WAIT: "self", ABILITY: "self"}

SAFE_STEP = {"CHAO", "MOEDA", "BAU", "PLATAFORMA"}
FIRM = {"CHAO", "MOEDA", "BAU"}
PLATFORM_KINDS = {"PLATAFORMA", "PLAT_CAINDO"}
OPEN_EXIT = {"CHAO", "MOEDA", "BAU", "AVISO", "WEB"}
ESCAPE = OPEN_EXIT | {"PLATAFORMA"}
COLLAPSING = {"PLAT_CAINDO", "GAP"}
SKIP_MAPS = {"SpawnPad", "?", ""}
TYPE_OF_SOURCE = {
    "void": "buraco", "falling_platform": "plataforma", "spike": "spike",
    "esquentadinho_horizontal": "inimigo", "esquentadinho_circle": "inimigo", "bat_circle": "inimigo",
    "bat_on_spot": "inimigo", "one_fire_shooter": "projetil", "fire_shooter": "projetil", "skeleton": "esqueleto",
    "saw": "serra", "spinner_double": "spinner_pusher", "pusher": "spinner_pusher", "trauma": "trauma",
}
TYPES = ("buraco", "plataforma", "spike", "inimigo", "projetil", "esqueleto", "serra", "spinner_pusher", "trauma",
         "entrada_fechada")
MOVING = {"inimigo", "projetil", "esqueleto", "serra", "spinner_pusher"}
DANGER_NOW = {"LETHAL", "SPIKE_CIMA"}
TRAUMA_LOOKBACK = 10
COLS = ("frente_lado_espera", "so_recuar", "nenhuma")
PLATFORM_LOOKBACK = 8
REGUA = 3.1
ENEMY_NEAR_CELLS = 3
HOLE_LOOKBACK = 8
RISKY_ENTRY = {"GAP", "LETHAL", "SPIKE_CIMA", "PLAT_CAINDO", "AVISO"}
CALM_KINDS = {"AVISO", "WEB", "SPIKE_BAIXO"}
VALS_INDEX = {"self": 0, "front": 1, "front2": 2, "left": 3, "right": 4, "back": 5}
CELL_OFFSET = {"self": (0, 0), "front": (-1, 0), "left": (0, -1), "right": (0, 1), "back": (1, 0)}
SWEEP_FROM_END = (7, 2)


def cell_kind(value: float, spike_dt: float) -> str:
    kind = next(name for limit, name in BANDS if value <= limit)
    if spike_dt >= 0.0:
        if kind == "LETHAL":
            return "SPIKE_CIMA"
        if kind == "AVISO":
            return "SPIKE_BAIXO"
    return kind


def telegrafo_avisou(valor: float) -> bool:
    return SPIKE_BAIXO_IMINENTE - 1e-6 <= valor <= SPIKE_BAIXO_MEIO


def grid_from_stacked(vec, n_stack: int) -> list:
    per = len(vec) // max(n_stack, 1)
    frame = vec[len(vec) - per:]
    return [round(float(v), 3) for v in frame[:GRID_SIZE]]


def grid_for_decision(info, vec, n_stack: int) -> list:
    grid = (info or {}).get("vision_grid")
    if grid:
        return [round(float(v), 3) for v in grid]
    return grid_from_stacked(vec, n_stack)


def sweep_from_stacked(vec, n_stack: int) -> list:
    per = len(vec) // max(n_stack, 1)
    frame = vec[len(vec) - per:]
    return [round(float(v), 3) for v in frame[per - SWEEP_FROM_END[0]:per - SWEEP_FROM_END[1]]]


def build_record(ctx: dict, action: int, outcome: dict, done: bool, grid=None, sweep=None) -> dict:
    hz = list(ctx.get("hazard") or [])
    dt = list(ctx.get("spike_dt") or [])
    while len(hz) < 6:
        hz.append(0.0)
    while len(dt) < 6:
        dt.append(-1.0)
    record = {
        "action": action,
        "can_move": bool(ctx.get("can_move", True)),
        "web": bool(ctx.get("web", False)),
        "self": cell_kind(hz[0], dt[0]),
        "front": cell_kind(hz[1], dt[1]),
        "front2": cell_kind(hz[2], dt[2]),
        "left": cell_kind(hz[3], dt[3]),
        "right": cell_kind(hz[4], dt[4]),
        "back": cell_kind(hz[5], dt[5]),
        "dt_self": dt[0],
        "dt_front": dt[1],
        "dt_front2": dt[2],
        "dt_dest": dt[{0: 1, 1: 5, 2: 3, 3: 4}.get(action, 0)],
        "val_self": hz[0],
        "val_dest": hz[{0: 1, 1: 5, 2: 3, 3: 4}.get(action, 0)],
        "vals": [round(v, 3) for v in hz[:6]],
        "done": done,
        "cause": outcome.get("death_cause", "none") if done else None,
        "source": outcome.get("death_source", "none") if done else None,
        "died": bool(outcome.get("died", False)) if done else False,
        "trauma": float(ctx.get("trauma", 0.0)),
        "distance": float(outcome.get("distance", 0.0)) if done else None,
        "map": str(ctx.get("map_name", "") or "?"),
        "ability_charge": float(ctx.get("ability_charge", 0.0)),
        "ep_ability_uses": int(outcome.get("ability_uses", 0)) if done else None,
        "ep_ability_useful": int(outcome.get("ability_useful", 0)) if done else None,
    }
    if grid is not None:
        record["grid"] = grid
    if sweep is not None:
        record["sweep"] = sweep
    return record


def split_lives(trajectory: list) -> list:
    lives, current = [], []
    for record in trajectory:
        current.append(record)
        if record["done"]:
            lives.append(current)
            current = []
    return lives


def platform_exit(grid, action: int):
    if not grid or len(grid) < GRID_SIZE or action not in STEP_RC:
        return None
    kinds = [cell_kind(v, -1.0) for v in grid[:GRID_SIZE]]

    def kind(cell):
        return kinds[cell[0] * GRID_W + cell[1]]

    start = (SELF_RC[0] + STEP_RC[action][0], SELF_RC[1] + STEP_RC[action][1])
    if kind(start) not in PLATFORM_KINDS:
        return None
    chain, todo = {start}, [start]
    while todo:
        r, c = todo.pop()
        if r in (0, GRID_H - 1) or c in (0, GRID_W - 1):
            return None
        for dr, dc in STEP_RC.values():
            nxt = (r + dr, c + dc)
            if nxt not in chain and nxt != SELF_RC and kind(nxt) in PLATFORM_KINDS:
                chain.add(nxt)
                todo.append(nxt)
    for r, c in chain:
        for dr, dc in STEP_RC.values():
            nxt = (r + dr, c + dc)
            if nxt not in chain and nxt != SELF_RC and kind(nxt) in OPEN_EXIT:
                return True
    return False


def _escape_options(record: dict, fatal_action: int) -> tuple:
    collapsing = record["self"] in COLLAPSING
    safe_move = ESCAPE if collapsing else SAFE_STEP

    def is_option(key: str) -> bool:
        return record[key] in safe_move or (not collapsing and _calm(record, key))

    forward = any(a != fatal_action and is_option(key) for a, key in ((UP, "front"), (LEFT, "left"), (RIGHT, "right")))
    if fatal_action not in (WAIT, ABILITY) and (record["self"] in FIRM or _calm(record, "self")):
        forward = True
    back = fatal_action != DOWN and is_option("back")
    return forward, back


def _calm(record: dict, key: str) -> bool:
    if REGUA < 3.1 or record[key] not in CALM_KINDS:
        return False
    vals = record.get("vals") or []
    index = VALS_INDEX[key]
    if len(vals) <= index or vals[index] <= SPIKE_BAIXO_MEIO:
        return False
    dr, dc = CELL_OFFSET[key]
    return not _lethal_near(record, (SELF_RC[0] + dr, SELF_RC[1] + dc))


def _spike_visible(record: dict) -> bool:
    dest = DEST_OF_ACTION[record["action"]]
    if record[dest] == "SPIKE_CIMA":
        return True
    return (record[dest] == "SPIKE_BAIXO" and record["dt_dest"] < SAFE_WINDOW
            and telegrafo_avisou(record["val_dest"]))


def _spike_judged(life: list) -> list:
    last = life[-1]
    on_spike = ("SPIKE_CIMA", "SPIKE_BAIXO")
    if last["self"] not in on_spike or (last["self"] == "SPIKE_BAIXO" and last["action"] in (WAIT, ABILITY)):
        return [len(life) - 1]
    start = len(life) - 1
    while start > 0 and life[start - 1]["self"] in on_spike:
        start -= 1
    stays = [i for i in range(start, len(life)) if life[i]["action"] in (WAIT, ABILITY)]
    return ([start - 1] if start > 0 else []) + stays


def _platform_window(life: list) -> list:
    window = []
    for record in reversed(life):
        if record["self"] not in ("PLAT_CAINDO", "GAP") or len(window) >= PLATFORM_LOOKBACK:
            break
        window.append(record)
    return list(reversed(window)) or [life[-1]]


def _column(forward: bool, back: bool) -> str:
    return "frente_lado_espera" if forward else ("so_recuar" if back else "nenhuma")


def _first_verdict(life: list, death: dict, indices: list, visible) -> None:
    verdicts = []
    for index in indices:
        forward, back = _escape_options(life[index], life[index]["action"])
        verdicts.append((index, visible(life[index]), forward, back))
    chosen = next((v for v in verdicts if v[1] and (v[2] or v[3])), verdicts[-1] if verdicts else None)
    if chosen is None:
        death["coluna"] = "nenhuma"
        return
    index, death["visivel"], forward, back = chosen
    death["julgada"] = index - (len(life) - 1)
    death["coluna"] = _column(forward, back)
    death["evitavel"] = death["visivel"] and death["coluna"] != "nenhuma"


def _judge_spike(life: list, death: dict) -> None:
    _first_verdict(life, death, _spike_judged(life), _spike_visible)


def _judge_platform(life: list, death: dict) -> None:
    last = life[-1]
    window = _platform_window(life)
    death["janela"] = len(window)
    visible = (any(r["self"] == "PLAT_CAINDO" for r in window)
               or last[DEST_OF_ACTION[last["action"]]] in ("GAP", "PLAT_CAINDO"))
    forward = back = False
    for i, record in enumerate(window):
        if record["action"] not in (WAIT, ABILITY) and i != len(window) - 1:
            continue
        f, b = _escape_options(record, record["action"])
        forward = forward or f
        back = back or b
    death["visivel"] = visible
    death["coluna"] = _column(forward, back)
    death["evitavel"] = visible and death["coluna"] != "nenhuma"


def _judge_hole(life: list, death: dict) -> None:
    last = life[-1]
    death["visivel"] = last[DEST_OF_ACTION[last["action"]]] == "GAP"
    death["coluna"] = _column(*_escape_options(last, last["action"]))
    death["evitavel"] = death["visivel"] and death["coluna"] != "nenhuma"
    if REGUA >= 3 and not death["evitavel"]:
        _judge_hole_entry(life, death)


def _risky_entry(record: dict) -> bool:
    kind = record[DEST_OF_ACTION[record["action"]]]
    if kind == "SPIKE_BAIXO":
        return telegrafo_avisou(record.get("val_dest", 0.0))
    return kind in RISKY_ENTRY


def _judge_hole_entry(life: list, death: dict) -> None:
    start = max(0, len(life) - 1 - HOLE_LOOKBACK)
    for index in range(len(life) - 2, start - 1, -1):
        record = life[index]
        if record["self"] not in FIRM:
            continue
        if record["action"] in STEP_RC and _risky_entry(record):
            death.update(visivel=True, coluna="frente_lado_espera", evitavel=True, julgada=index - (len(life) - 1))
        return


def _enemy_near(record: dict) -> bool:
    action = record["action"]
    grid = record.get("grid")
    if action not in STEP_RC or not grid or len(grid) < GRID_SIZE:
        return False
    return _lethal_near(record, (SELF_RC[0] + STEP_RC[action][0], SELF_RC[1] + STEP_RC[action][1]))


def _lethal_near(record: dict, cell: tuple) -> bool:
    grid = record.get("grid")
    if not grid or len(grid) < GRID_SIZE:
        return True
    row, col = cell
    for index in range(GRID_SIZE):
        r, c = divmod(index, GRID_W)
        if ((r, c) != SELF_RC and abs(r - row) + abs(c - col) <= ENEMY_NEAR_CELLS
                and cell_kind(grid[index], -1.0) == "LETHAL"):
            return True
    return False


def _moving_danger(kind: str, value: float, tipo: str) -> bool:
    if kind in DANGER_NOW:
        return True
    if kind in ("AVISO", "SPIKE_BAIXO") and telegrafo_avisou(value):
        return True
    return tipo == "projetil" and kind == "AVISO"


def _moving_judged(life: list, tipo: str) -> list:
    last = len(life) - 1
    on_route = REGUA >= 3 and tipo == "inimigo" and life[last]["self"] == "AVISO"
    if last > 0 and (on_route or _moving_danger(life[last]["self"], life[last].get("val_self", 0.0), tipo)):
        return [last - 1, last]
    return [last]


def _moving_visible(record: dict, tipo: str) -> bool:
    kind = record[DEST_OF_ACTION[record["action"]]]
    if _moving_danger(kind, record.get("val_dest", 0.0), tipo):
        return True
    return REGUA >= 3 and tipo == "inimigo" and kind == "AVISO" and _enemy_near(record)


def _judge_moving(life: list, death: dict) -> None:
    tipo = death["tipo"]
    _first_verdict(life, death, _moving_judged(life, tipo), lambda r: _moving_visible(r, tipo))


def _open_step(record: dict, action: int) -> bool:
    kind = record[DEST_OF_ACTION[action]]
    if kind not in SAFE_STEP:
        return False
    return kind != "PLATAFORMA" or platform_exit(record.get("grid"), action) is True


def _missed_step(record: dict) -> bool:
    if record["action"] != UP and _open_step(record, UP):
        return True
    return record["action"] in (WAIT, ABILITY) and (_open_step(record, LEFT) or _open_step(record, RIGHT))


def _judge_trauma(life: list, death: dict) -> None:
    window = [i for i, r in enumerate(life) if r["can_move"] and not r["web"]][-TRAUMA_LOOKBACK:]
    death["janela"] = len(window)
    death["coluna"] = "nenhuma"
    for index in window:
        if _missed_step(life[index]):
            death.update(visivel=True, coluna="frente_lado_espera", evitavel=True, julgada=index - (len(life) - 1))
            return


def _crossed_platform_after(life: list, start: int) -> bool:
    for j in range(start + 1, len(life) - 1):
        if (life[j]["self"] in PLATFORM_KINDS | {"GAP"} and life[j]["action"] in (UP, LEFT, RIGHT)
                and life[j + 1]["self"] in FIRM):
            return True
    return False


def _judge_closed_entry(life: list, death: dict) -> None:
    death_map = life[-1]["map"]
    entries = [i for i, exit_open in platform_entries(life)
               if exit_open is False and life[i]["self"] in FIRM and life[i]["map"] == death_map and i < len(life) - 1]
    if not entries or _crossed_platform_after(life, entries[-1]):
        return
    death.update(tipo="entrada_fechada", visivel=True, coluna="frente_lado_espera", evitavel=True,
                 julgada=entries[-1] - (len(life) - 1))


JUDGES = {"buraco": _judge_hole, "plataforma": _judge_platform, "spike": _judge_spike, "trauma": _judge_trauma,
          **{tipo: _judge_moving for tipo in MOVING}}


def classify_death(life: list):
    last = life[-1]
    if not last["died"]:
        return None
    source = last["source"] or "?"
    death = {"source": source, "tipo": TYPE_OF_SOURCE.get(source, "outro"), "visivel": False,
             "coluna": None, "evitavel": False, "janela": 1, "julgada": 0}
    judge = JUDGES.get(death["tipo"])
    if judge is not None:
        judge(life, death)
    death["visivel_fonte"] = death["visivel"]
    if not death["evitavel"]:
        _judge_closed_entry(life, death)
    return death


def platform_entries(life: list):
    for index, record in enumerate(life):
        action = record["action"]
        if (record["can_move"] and not record["web"] and action in MOVES
                and record["self"] not in PLATFORM_KINDS | {"GAP"}
                and record[DEST_OF_ACTION[action]] == "PLATAFORMA"):
            yield index, platform_exit(record.get("grid"), action)


def summarize_life(life: list):
    totals = Counter(vidas=1)
    maps = set()
    birth_map = life[0]["map"] if life else ""
    for record in life:
        if record["map"] not in SKIP_MAPS and record["map"] != birth_map:
            maps.add(record["map"])
        if not record["can_move"] or record["web"]:
            continue
        totals["decisoes"] += 1
        action = record["action"]
        no_charge = action == ABILITY and record.get("ability_charge", 0.0) < 1.0 - 1e-6
        totals["ability_sem_carga"] += int(no_charge)
        totals["parado"] += int(action == WAIT or no_charge)
    for _index, exit_open in platform_entries(life):
        totals["entradas_plataforma"] += 1
        if exit_open is None:
            totals["entradas_sem_leitura"] += 1
        else:
            totals["entradas_lidas"] += 1
            totals["pisou_saida_fechada"] += int(exit_open is False)
    totals["secoes"] = max(0, len(maps) - 1)
    death = classify_death(life)
    if death is not None:
        totals["mortes"] += 1
        totals["fonte:" + death["source"]] += 1
        judged = death["source"] in TYPE_OF_SOURCE
        totals["julgaveis"] += int(judged)
        totals["fora"] += int(not judged)
        totals["tiro_nao_visivel"] += int(TYPE_OF_SOURCE.get(death["source"]) == "projetil"
                                          and not death["visivel_fonte"])
        if death["evitavel"]:
            totals["evitavel"] += 1
            totals["evitavel:" + death["tipo"]] += 1
            totals["evitavel_col:" + death["coluna"]] += 1
    return totals, death


def _ratio(part: float, whole: float, scale: float = 100.0):
    return scale * part / whole if whole else None


def metrics(totals: Counter) -> dict:
    secoes = totals["secoes"]
    out = {
        "morte_evitavel/por_100_secoes": _ratio(totals["evitavel"], secoes),
        "morte_evitavel/cobertura_pct_mortes": _ratio(totals["julgaveis"], totals["mortes"]),
        "morte_evitavel/so_recuar_pct_evitaveis": _ratio(totals["evitavel_col:so_recuar"], totals["evitavel"]),
        "fora_da_regua/por_100_secoes": _ratio(totals["fora"], secoes),
        "fora_da_regua/tiro_nao_visivel_por_100_secoes": _ratio(totals["tiro_nao_visivel"], secoes),
        "plataforma/pisou_saida_fechada_pct_entradas": _ratio(totals["pisou_saida_fechada"], totals["entradas_lidas"]),
        "acoes/ability_sem_carga_pct_decisoes": _ratio(totals["ability_sem_carga"], totals["decisoes"]),
        "acoes/parado_pct_decisoes": _ratio(totals["parado"], totals["decisoes"]),
        "vida/secoes_por_vida": _ratio(secoes, totals["vidas"], 1.0),
    }
    for tipo in TYPES:
        out[f"morte_evitavel/{tipo}_por_100_secoes"] = _ratio(totals["evitavel:" + tipo], secoes)
    for key in sorted(k for k in totals if k.startswith("fonte:")):
        out["fonte_pct_mortes/" + key[len("fonte:"):]] = _ratio(totals[key], totals["mortes"])
    for key in ("vidas", "decisoes", "secoes", "mortes", "julgaveis", "evitavel", "entradas_plataforma",
                "entradas_lidas"):
        out["contagem/" + key] = totals[key]
    return out


def analyze_trajectories(trajectories: list):
    totals, cases = Counter(), []
    for env_index, trajectory in enumerate(trajectories):
        for life in split_lives(trajectory):
            life_totals, death = summarize_life(life)
            totals.update(life_totals)
            cases.append({"env": env_index, "life": life, "death": death})
    return totals, cases


def _seed_of(path: str, fallback: int) -> int:
    match = re.search(r"(?:seed|_s)(\d+)", os.path.basename(path))
    return int(match.group(1)) if match else fallback


def _write_tensorboard(model_name: str, seed: int, steps: int, values: dict) -> str:
    from torch.utils.tensorboard import SummaryWriter

    log_dir = os.path.join(caminhos.CURVAS_AVALIACAO, model_name, f"seed{seed}")
    if os.path.isdir(log_dir):
        for name in os.listdir(log_dir):
            if name.startswith("events.out.tfevents."):
                os.remove(os.path.join(log_dir, name))
    writer = SummaryWriter(log_dir=log_dir)
    for name, value in values.items():
        if value is not None:
            writer.add_scalar("avaliacao/" + name, value, global_step=steps)
    writer.close()
    return log_dir


def _fmt(value) -> str:
    return "  -  " if value is None else f"{value:7.2f}"


def main() -> int:
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--raw", nargs="+", required=True, help="dumps do gravar_registro_regua.py, um por semente")
    p.add_argument("--modelo", required=True, help="nome curto do modelo (pasta no TensorBoard e no album)")
    p.add_argument("--passos", type=int, default=0, help="passos de treino do modelo: o eixo x do TensorBoard")
    p.add_argument("--album", action="store_true")
    p.add_argument("--n_album", type=int, default=10, help="casos por tipo no album")
    p.add_argument("--sem_tb", action="store_true")
    p.add_argument("--out_json", default=None)
    p.add_argument("--regua", type=float, choices=(2.0, 3.0, 3.1), default=REGUA)
    args = p.parse_args()
    globals()["REGUA"] = args.regua

    per_seed, all_cases = {}, []
    for index, path in enumerate(args.raw):
        seed = _seed_of(path, index)
        with open(path, encoding="utf-8") as f:
            trajectories = json.load(f)
        totals, cases = analyze_trajectories(trajectories)
        per_seed[seed] = metrics(totals)
        for case in cases:
            case["seed"] = seed
        all_cases.extend(cases)
        if not args.sem_tb:
            print(f"[ME] TensorBoard: {_write_tensorboard(args.modelo, seed, args.passos, per_seed[seed])}")

    seeds = sorted(per_seed)
    print(f"\n{'=' * 78}\nMORTE EVITAVEL — {args.modelo} ({args.passos} passos) — sementes {seeds}\n")
    print(f"{'numero':<48}" + "".join(f"{'s' + str(s):>9}" for s in seeds))
    for name in per_seed[seeds[0]]:
        print(f"{name:<48}" + "".join(f"  {_fmt(per_seed[s].get(name))}" for s in seeds))

    out_json = args.out_json or os.path.join(caminhos.CALCULO, f"aplicar_regua_{args.modelo}.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump({"modelo": args.modelo, "passos": args.passos, "raw": args.raw,
                   "por_semente": {str(s): per_seed[s] for s in seeds}}, f, indent=2, ensure_ascii=False)
    print(f"\n[ME] resumo em {os.path.abspath(out_json)}")

    if args.album:
        from Scripts.album.desenhar_album_grade import draw_album

        folder = draw_album(all_cases, args.modelo, args.n_album, random.Random(0))
        print(f"[ME] album em {os.path.abspath(folder)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
