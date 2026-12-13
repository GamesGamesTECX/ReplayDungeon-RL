import argparse
import csv
import json
import os
import pathlib
import re
import statistics
import time
from collections import Counter, defaultdict

import numpy as np
from Scripts import caminhos
from stable_baselines3.common.vec_env import VecFrameStack

from Scripts.treino.mascara_habilidade import ACTION_ABILITY, carregar_modelo, mascaras, prever

from Scripts.treino.treinar import RUNNER_EXE, PROJECT_PATH
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv

MAPS_TSCN = pathlib.Path(PROJECT_PATH) / "environment" / "grid" / "maps" / "Maps.tscn"
MAPS_CATEGORIES = pathlib.Path(PROJECT_PATH) / "environment" / "grid" / "maps" / "MapsCategories.gd"
ACTION_NAMES = ["UP", "DOWN", "LEFT", "RIGHT", "WAIT", "ABILITY"]
ACTION_WAIT = 4
ACTION_DOWN = 1
ACTION_LATERAL = (2, 3)

LETHAL_THRESHOLD = -0.75
VOID_THRESHOLD = -0.95
PROBE_SELF = 0
PROBE_ADJACENT = (1, 3, 4, 5)
WEB_HIT = 1
WEB_MISS = 2
MAX_RETREAT_STEP = 3

DEATH_CAUSES = ["fall", "trap", "enemy", "trauma", "none"]
DEATH_SOURCES = [
    "spike", "saw", "spinner_double", "pusher", "shooter", "fire_shooter", "one_fire_shooter",
    "bat_on_spot", "bat_circle", "esquentadinho_horizontal", "esquentadinho_circle", "skeleton",
    "void", "falling_platform", "trauma", "unknown", "none",
]

COIN_ITEM = 2
WEB_ITEM = 3
CHEST_ITEM = 4
COLLECTIBLE_ITEMS = frozenset({COIN_ITEM, CHEST_ITEM, 18, 19})
GRIDMAP_RE = re.compile(r'\[node name="([^"]+)" type="GridMap"[^\]]*\](.*?)(?=\n\[node |\Z)', re.S)
CELLS_RE = re.compile(r'"cells": PackedInt32Array\(([^)]*)\)')
CATEGORY_RE = re.compile(r'"([^"]+)":\s*MapSection\.(\w+)')


def load_section_catalog() -> dict:
    catalog: dict = {}
    if not MAPS_TSCN.exists():
        print(f"[EVAL] AVISO: {MAPS_TSCN} nao encontrado — eficiencia de coleta ficara sem denominador.")
        return catalog
    categories = dict(CATEGORY_RE.findall(MAPS_CATEGORIES.read_text(encoding="utf-8"))) \
        if MAPS_CATEGORIES.exists() else {}
    for name, body in GRIDMAP_RE.findall(MAPS_TSCN.read_text(encoding="utf-8")):
        found = CELLS_RE.search(body)
        cells = decode_gridmap_cells(found.group(1)) if found else []
        if not cells:
            continue
        xs = [c[0] for c in cells]
        zs = [c[2] for c in cells]
        items = Counter(c[3] for c in cells)
        catalog[name] = {
            "category": categories.get(name, "?"),
            "depth": max(zs) - min(zs) + 1,
            "width": max(xs) - min(xs) + 1,
            "coins_available": sum(items[i] for i in COLLECTIBLE_ITEMS),
            "chests_available": items[CHEST_ITEM],
            "webs_available": items[WEB_ITEM],
        }
    return catalog


def decode_gridmap_cells(packed: str) -> list:
    ints = [int(v) & 0xFFFFFFFF for v in packed.split(",") if v.strip()]
    return [(_int16(ints[i]), _int16(ints[i] >> 16), _int16(ints[i + 1]), ints[i + 2] & 0xFFFF)
            for i in range(0, len(ints) - 2, 3)]


def _int16(value: int) -> int:
    value &= 0xFFFF
    return value - 0x10000 if value & 0x8000 else value


def _blank_section() -> dict:
    return {
        "entries": 0,
        "exits": 0,
        "timeouts": 0,
        "deaths": Counter(),
        "death_sources": Counter(),
        "trauma_samples": [],
        "coins_collected": 0,
        "steps_samples": [],
        "actions": Counter(),
        "steps_total": 0,
        "peak_trauma_samples": [],
        "decisions_hazard_adj": 0,
        "decisions_hazard_self": 0,
        "decisions_web": 0,
        "decisions_lethal_step": 0,
        "decisions_void_step": 0,
        "web_hits": 0,
        "web_misses": 0,
        "chests_opened": 0,
        "ability_uses": 0,
        "ability_useful": 0,
        "pushed_cells": 0.0,
        "retreat_cells": 0,
        "death_depths": [],
        "spike_margins": [],
    }


class SectionTracker:

    def __init__(self):
        self.reset()

    def reset(self):
        self.section = None
        self.coins_at_entry = 0
        self.steps_in_section = 0
        self.peak_trauma = 0.0
        self.chests_at_entry = 0
        self.ability_uses_at_entry = 0
        self.ability_useful_at_entry = 0
        self.pushed_at_entry = 0.0
        self.distance_at_entry = 0
        self.last_distance = 0


class Tally:
    def __init__(self, n: int):
        self.sections = defaultdict(_blank_section)
        self.trackers = [SectionTracker() for _ in range(n)]
        self.episodes = 0
        self.pushed_depth = 0.0
        self.depth_total = 0.0
        self.missing_map_name = 0

    def add(self, env_index: int, info: dict, done: bool) -> None:
        if "map_name" not in info:
            self.missing_map_name += 1
            return
        if _consume(self.sections, self.trackers[env_index], info, done):
            self.episodes += 1
            self.pushed_depth += float(info.get("pushed_depth", 0.0) or 0.0)
            self.depth_total += float(info.get("distance", 0.0) or 0.0)


def collect(args) -> dict:
    assert os.path.exists(args.env_path), f"Binario nao encontrado: {args.env_path}"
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

    model_path = args.model_path
    if not os.path.exists(model_path) and os.path.exists(model_path + ".zip"):
        model_path += ".zip"
    assert os.path.exists(model_path), f"Modelo nao encontrado: {args.model_path}"
    print(f"[EVAL] modelo: {os.path.abspath(model_path)}")
    print(f"[EVAL] secoes: {'do gerador (banco de sementes)' if args.procedural else 'manuais'}")
    print(f"[EVAL] politica: {'DETERMINISTICA (distorce causas de morte)' if args.deterministic else 'amostrada'}")
    model = carregar_modelo(model_path)
    obs_size = int(env.observation_space["obs"].shape[0])
    print(f"[EVAL] binario: {os.path.abspath(args.env_path)}")
    print(f"[EVAL] {type(model).__name__} | obs do ambiente {obs_size} | obs do modelo "
          f"{model.observation_space['obs'].shape[0]}")

    n = env.num_envs
    tally = Tally(n)
    trajectories = [[] for _ in range(n)] if args.dump_raw else None
    steps = 0
    ability_no_charge = 0
    decisions_no_charge = 0
    started = time.time()

    obs = env.reset()
    try:
        while steps < args.steps:
            actions, _ = prever(model, obs, deterministic=args.deterministic)
            no_charge = ~mascaras(obs["obs"])[:, ACTION_ABILITY]
            chosen = np.asarray(actions).reshape(n, -1)[:, 0]
            decisions_no_charge += int(no_charge.sum())
            ability_no_charge += int((no_charge & (chosen == ACTION_ABILITY)).sum())
            obs, _rewards, dones, infos = env.step(actions)
            steps += n
            for i in range(n):
                info = infos[i] if isinstance(infos[i], dict) else {}
                done = bool(dones[i])
                if trajectories is not None:
                    record = {k: v for k, v in info.items() if k != "terminal_observation"}
                    record["action"] = int(chosen[i])
                    record["done"] = done
                    trajectories[i].append(record)
                tally.add(i, info, done)
            if steps % 5000 < n:
                rate = steps / max(time.time() - started, 1e-6)
                print(f"[EVAL] {steps}/{args.steps} steps | {tally.episodes} episodios | {rate:.0f}/s")
    except (KeyboardInterrupt, ConnectionError, ConnectionResetError) as e:
        print(f"[EVAL] coleta encerrada ({type(e).__name__}) com {steps} steps.")
    finally:
        try:
            env.close()
        except Exception:
            pass

    if tally.missing_map_name:
        print(f"[EVAL] AVISO: {tally.missing_map_name} infos sem `map_name` — cache do Godot desatualizado? "
              "Rebuildar (editor FECHADO) e repetir.")
    print(f"[EVAL] habilidade sem carga: {ability_no_charge} de {decisions_no_charge} decisoes sem carga")
    return {"sections": tally.sections, "episodes": tally.episodes, "steps": steps,
            "pushed_depth": tally.pushed_depth, "depth_total": tally.depth_total,
            "algo": type(model).__name__, "obs_size": obs_size,
            "ability_no_charge": ability_no_charge, "decisions_no_charge": decisions_no_charge,
            "trajectories": trajectories}


def _close_section(entry: dict, tracker: SectionTracker, info: dict, coins: int, trauma: float) -> None:
    entry["coins_collected"] += max(0, coins - tracker.coins_at_entry)
    entry["trauma_samples"].append(trauma)
    entry["peak_trauma_samples"].append(tracker.peak_trauma)
    entry["chests_opened"] += max(0, int(info.get("chests_opened", 0) or 0) - tracker.chests_at_entry)
    entry["ability_uses"] += max(0, int(info.get("ability_uses", 0) or 0) - tracker.ability_uses_at_entry)
    entry["ability_useful"] += max(0, int(info.get("ability_useful", 0) or 0) - tracker.ability_useful_at_entry)
    entry["pushed_cells"] += max(0.0, float(info.get("pushed_depth", 0.0) or 0.0) - tracker.pushed_at_entry)


def _credit_decision(entry: dict, tracker: SectionTracker, info: dict, trauma: float) -> None:
    entry["steps_total"] += 1
    tracker.steps_in_section += 1
    tracker.peak_trauma = max(tracker.peak_trauma, trauma)

    raw_action = info.get("prev_action", -1)
    action = int(raw_action) if raw_action is not None else -1
    if 0 <= action < len(ACTION_NAMES):
        entry["actions"][action] += 1

    hazard = info.get("hazard") or []
    if len(hazard) > max(PROBE_ADJACENT):
        if any(float(hazard[i]) <= LETHAL_THRESHOLD for i in PROBE_ADJACENT):
            entry["decisions_hazard_adj"] += 1
        if float(hazard[PROBE_SELF]) <= LETHAL_THRESHOLD:
            entry["decisions_hazard_self"] += 1

    spike_dt = info.get("spike_dt") or []
    if len(spike_dt) > PROBE_SELF and float(spike_dt[PROBE_SELF]) >= 0.0:
        entry["spike_margins"].append(float(spike_dt[PROBE_SELF]))

    if not bool(info.get("can_move", True)):
        entry["decisions_web"] += 1
    submission = int(info.get("web_arrow", 0) or 0)
    if submission == WEB_HIT:
        entry["web_hits"] += 1
    elif submission == WEB_MISS:
        entry["web_misses"] += 1

    target = float(info.get("step_target", 0.0) or 0.0)
    if target <= LETHAL_THRESHOLD:
        entry["decisions_lethal_step"] += 1
        if target <= VOID_THRESHOLD:
            entry["decisions_void_step"] += 1

    distance = int(info.get("distance", 0) or 0)
    drop = tracker.last_distance - distance
    if 0 < drop <= MAX_RETREAT_STEP:
        entry["retreat_cells"] += drop
    tracker.last_distance = distance


def _consume(agg: dict, tracker: SectionTracker, info: dict, done: bool) -> bool:
    section = info.get("map_name") or ""
    coins = int(info.get("pickups", 0) or 0)
    died = bool(info.get("died", False))
    trauma = float(info.get("trauma", 0.0) or 0.0)

    if tracker.section is not None:
        _credit_decision(agg[tracker.section], tracker, info, trauma)

    if section and section != tracker.section:
        if tracker.section is not None and not died:
            entry = agg[tracker.section]
            entry["exits"] += 1
            entry["steps_samples"].append(tracker.steps_in_section)
            _close_section(entry, tracker, info, coins, trauma)
        agg[section]["entries"] += 1
        tracker.section = section
        tracker.coins_at_entry = coins
        tracker.steps_in_section = 0
        tracker.peak_trauma = trauma
        tracker.chests_at_entry = int(info.get("chests_opened", 0) or 0)
        tracker.ability_uses_at_entry = int(info.get("ability_uses", 0) or 0)
        tracker.ability_useful_at_entry = int(info.get("ability_useful", 0) or 0)
        tracker.pushed_at_entry = float(info.get("pushed_depth", 0.0) or 0.0)
        tracker.distance_at_entry = int(info.get("distance", 0) or 0)
        tracker.last_distance = tracker.distance_at_entry

    if not done:
        return False

    if tracker.section is not None:
        entry = agg[tracker.section]
        _close_section(entry, tracker, info, coins, trauma)
        if died:
            entry["deaths"][info.get("death_cause", "none")] += 1
            entry["death_sources"][str(info.get("death_source", "unknown") or "unknown")] += 1
            entry["death_depths"].append(
                max(0, int(info.get("distance", 0) or 0) - tracker.distance_at_entry))
        else:
            entry["timeouts"] += 1
    tracker.reset()
    return True


def _percentile(values: list, pct: float) -> float:
    ordered = sorted(values)
    if len(ordered) == 1:
        return float(ordered[0])
    position = (len(ordered) - 1) * pct / 100.0
    low = int(position)
    high = min(low + 1, len(ordered) - 1)
    return ordered[low] + (ordered[high] - ordered[low]) * (position - low)


def summarize(raw: dict, catalog: dict) -> list:
    rows = []
    for section, data in raw["sections"].items():
        deaths_total = sum(data["deaths"].values())
        resolved = data["exits"] + deaths_total
        meta = catalog.get(section, {})
        coins_available = meta.get("coins_available", 0)
        coins_offered = coins_available * data["entries"]
        traumas = data["trauma_samples"]
        row = {
            "section": section,
            "category": meta.get("category", "?"),
            "depth": meta.get("depth", 0),
            "entries": data["entries"],
            "exits": data["exits"],
            "deaths": deaths_total,
            "timeouts": data["timeouts"],
            "resolved": resolved,
            "transponibility": round(data["exits"] / resolved, 4) if resolved else None,
            "mean_trauma": round(sum(traumas) / len(traumas), 4) if traumas else None,
            "coins_collected": data["coins_collected"],
            "coins_available": coins_available,
            "coins_offered": coins_offered,
            "coin_efficiency": round(data["coins_collected"] / coins_offered, 4) if coins_offered else None,
        }
        timings = data["steps_samples"]
        actions = data["actions"]
        acted = sum(actions.values())
        median_steps = statistics.median(timings) if timings else None
        depth = meta.get("depth", 0)
        row["traversals_timed"] = len(timings)
        row["median_steps"] = round(median_steps, 1) if median_steps is not None else None
        row["p90_steps"] = round(_percentile(timings, 90), 1) if timings else None
        row["steps_per_cell"] = round(median_steps / depth, 2) if (median_steps and depth) else None
        row["decisions_seen"] = acted
        for index, name in enumerate(ACTION_NAMES):
            row[f"act_{name.lower()}_pct"] = round(100.0 * actions.get(index, 0) / acted, 1) if acted else None
        row["wait_pct"] = row[f"act_{ACTION_NAMES[ACTION_WAIT].lower()}_pct"]
        row["lateral_pct"] = round(
            100.0 * sum(actions.get(i, 0) for i in ACTION_LATERAL) / acted, 1) if acted else None
        row["back_pct"] = row[f"act_{ACTION_NAMES[ACTION_DOWN].lower()}_pct"]

        def per_decision(key: str):
            return round(100.0 * data[key] / acted, 1) if acted else None

        peaks = data["peak_trauma_samples"]
        row["peak_trauma"] = round(sum(peaks) / len(peaks), 4) if peaks else None
        row["tension_pct"] = per_decision("decisions_hazard_adj")
        row["over_trap_pct"] = per_decision("decisions_hazard_self")
        row["lethal_step_pct"] = per_decision("decisions_lethal_step")
        row["void_step_pct"] = per_decision("decisions_void_step")
        row["web_pct"] = per_decision("decisions_web")
        row["web_arrows"] = data["web_hits"] + data["web_misses"]
        row["webs_available"] = meta.get("webs_available", 0)
        row["ability_uses"] = data["ability_uses"]
        row["ability_useful"] = data["ability_useful"]
        row["ability_useful_pct"] = round(100.0 * data["ability_useful"] / data["ability_uses"], 1) \
            if data["ability_uses"] else None

        chests_available = meta.get("chests_available", 0)
        chests_offered = chests_available * data["entries"]
        row["chests_opened"] = data["chests_opened"]
        row["chests_available"] = chests_available
        row["chest_efficiency"] = round(data["chests_opened"] / chests_offered, 4) if chests_offered else None

        row["pushed_per_entry"] = round(data["pushed_cells"] / data["entries"], 2) if data["entries"] else None
        row["retreat_per_entry"] = round(data["retreat_cells"] / data["entries"], 2) if data["entries"] else None

        depths_at_death = data["death_depths"]
        death_depth = statistics.median(depths_at_death) if depths_at_death else None
        row["death_depth"] = round(death_depth, 1) if death_depth is not None else None
        row["death_depth_pct"] = round(100.0 * death_depth / depth, 1) if (death_depth is not None and depth) else None

        margins = data["spike_margins"]
        row["spike_dwell"] = len(margins)
        row["spike_margin_median"] = round(statistics.median(margins), 2) if margins else None
        row["spike_margin_p10"] = round(_percentile(margins, 10), 2) if margins else None

        for cause in DEATH_CAUSES:
            row[f"death_{cause}"] = data["deaths"].get(cause, 0)
        for source in DEATH_SOURCES:
            row[f"src_{source}"] = data["death_sources"].get(source, 0)
        row["deaths_by_source"] = " ".join(
            f"{k}:{v}" for k, v in sorted(data["death_sources"].items(), key=lambda kv: -kv[1])
        )
        rows.append(row)
    rows.sort(key=lambda r: (r["transponibility"] is None, r["transponibility"], -r["entries"]))
    return rows


def run_config(raw: dict, args) -> dict:
    return {
        "model": args.model_path,
        "env_path": args.env_path,
        "algo": raw["algo"],
        "obs_size": raw["obs_size"],
        "ability_no_charge": raw["ability_no_charge"],
        "decisions_no_charge": raw["decisions_no_charge"],
        "deterministic": args.deterministic,
        "steps": raw["steps"],
        "episodes": raw["episodes"],
        "n_parallel": args.n_parallel,
        "speedup": args.speedup,
        "seed": args.seed,
        "n_stack": args.n_stack,
        "procedural": args.procedural,
    }


def write_dump(raw: dict, args) -> None:
    folder = os.path.dirname(args.dump_raw)
    if folder:
        os.makedirs(folder, exist_ok=True)
    with open(args.dump_raw, "w", encoding="utf-8") as fh:
        json.dump({"config": run_config(raw, args), "trajectories": raw["trajectories"]}, fh, ensure_ascii=False)
    print(f"[EVAL] registro bruto: {os.path.abspath(args.dump_raw)} "
          f"({sum(len(t) for t in raw['trajectories'])} decisoes)")


def write_outputs(rows: list, raw: dict, args, stamp: str) -> tuple:
    os.makedirs(caminhos.GRAVACAO, exist_ok=True)
    csv_path = os.path.join(caminhos.GRAVACAO, f"gravar_registro_{stamp}_tabela.csv")
    json_path = os.path.join(caminhos.GRAVACAO, f"gravar_registro_{stamp}_tabela.json")

    fields = ["section", "category", "depth", "entries", "exits", "deaths", "timeouts",
              "resolved", "transponibility", "mean_trauma", "coins_collected",
              "coins_available", "coins_offered", "coin_efficiency",
              "traversals_timed", "median_steps", "p90_steps", "steps_per_cell",
              "decisions_seen", "wait_pct", "lateral_pct", "back_pct"]
    fields += [f"act_{n.lower()}_pct" for n in ACTION_NAMES]
    fields += ["peak_trauma", "tension_pct", "over_trap_pct", "lethal_step_pct", "void_step_pct",
               "web_pct", "web_arrows", "webs_available",
               "ability_uses", "ability_useful", "ability_useful_pct",
               "chests_opened", "chests_available", "chest_efficiency",
               "pushed_per_entry", "retreat_per_entry", "death_depth", "death_depth_pct",
               "spike_dwell", "spike_margin_median", "spike_margin_p10"]
    fields += [f"death_{c}" for c in DEATH_CAUSES]
    fields += [f"src_{s}" for s in DEATH_SOURCES] + ["deaths_by_source"]
    with open(csv_path, "w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    payload = {
        "config": run_config(raw, args),
        "definitions": {
            "transponibility": "saidas / (saidas + mortes); timeouts sao censurados e ficam fora",
            "mean_trauma": "media do trauma no instante em que a secao se resolve",
            "coin_efficiency": "moedas coletadas / (moedas da secao x entradas)",
            "median_steps": "mediana de decisoes por travessia COMPLETA (morte nao entra)",
            "steps_per_cell": "median_steps / profundidade da secao — comparavel entre secoes",
            "wait_pct": "% das decisoes tomadas dentro da secao que foram WAIT",
            "lateral_pct": "% das decisoes que foram LEFT ou RIGHT",
            "back_pct": "% das decisoes que foram DOWN (recuo)",
            "peak_trauma": "media do PICO de trauma dentro da secao (o trauma decai; o valor final subestima)",
            "tension_pct": "% das decisoes com celula letal ADJACENTE — passou raspando e sobreviveu",
            "over_trap_pct": "% das decisoes em cima de celula letal",
            "lethal_step_pct": "% das decisoes cuja celula escolhida lia <= -0,75 (mata); a multa de fase NAO conta",
            "void_step_pct": "... e o alvo era buraco",
            "web_pct": "% das decisoes preso na teia (can_move=false so vem de Web.gd)",
            "web_arrows": "setas enviadas na teia; o controlador sempre envia a certa, entao e tempo de teia",
            "ability_useful_pct": "usos da habilidade em que o agente atravessou celula que a onda abriu",
            "chest_efficiency": "baus abertos / (baus da secao x entradas)",
            "pushed_per_entry": "celulas de profundidade ganhas sob EMPURRAO por entrada",
            "retreat_per_entry": "celulas andadas para tras por entrada (deslocamento, nao acao)",
            "death_depth_pct": "profundidade mediana da morte dentro da secao, em % do comprimento",
            "spike_margin_p10": "segundos ate o spike virar, em cima dele, no decil mais apertado",
        },
        "sections": rows,
    }
    with open(json_path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=2, ensure_ascii=False)
    return csv_path, json_path


def print_report(rows: list, raw: dict) -> None:
    print(f"\n{'secao':<20}{'cat':<13}{'ent':>5}{'saiu':>6}{'morte':>7}{'transp':>8}"
          f"{'trauma':>7}{'coleta':>7}{'dec/cel':>9}{'WAIT':>6}{'lat':>6}  causas")
    print("-" * 124)
    for r in rows:
        transp = f"{100*r['transponibility']:.0f}%" if r["transponibility"] is not None else "  —"
        trauma = f"{r['mean_trauma']:.2f}" if r["mean_trauma"] is not None else "  —"
        coleta = f"{100*r['coin_efficiency']:.0f}%" if r["coin_efficiency"] is not None else "  —"
        ritmo = f"{r['steps_per_cell']:.2f}" if r["steps_per_cell"] is not None else "  —"
        wait = f"{r['wait_pct']:.0f}%" if r["wait_pct"] is not None else "  —"
        lat = f"{r['lateral_pct']:.0f}%" if r["lateral_pct"] is not None else "  —"
        causes = r["deaths_by_source"] or " ".join(
            f"{c}:{r['death_'+c]}" for c in DEATH_CAUSES if r["death_" + c])
        print(f"{r['section']:<20}{r['category']:<13}{r['entries']:>5}{r['exits']:>6}"
              f"{r['deaths']:>7}{transp:>8}{trauma:>7}{coleta:>7}{ritmo:>9}{wait:>6}{lat:>6}  {causes}")
    print("-" * 124)
    print(f"{len(rows)} secoes visitadas | {raw['episodes']} episodios | {raw['steps']} steps")
    pushed = raw.get("pushed_depth", 0.0)
    depth = raw.get("depth_total", 0.0)
    if depth:
        print(f"profundidade creditada sob EMPURRAO: {pushed:.0f} de {depth:.0f} "
              f"({100.0*pushed/depth:.1f}%) — reward de graca do spinner/pusher")

    totals = Counter()
    for r in rows:
        for source in DEATH_SOURCES:
            totals[source] += r[f"src_{source}"]
    total_deaths = sum(totals.values())
    if total_deaths:
        print("\nmortes por MECANICA (todas as secoes):")
        for source, count in totals.most_common():
            if count:
                print(f"  {source:<26}{count:>6}  {100.0*count/total_deaths:5.1f}%")


def print_tension_report(rows: list) -> None:
    print(f"\n{'secao':<20}{'cat':<13}{'pico':>7}{'tensao':>8}{'sobre':>7}{'passo!':>8}"
          f"{'teia':>7}{'hab.ok':>8}{'bau':>7}{'empurr':>8}{'recuo':>7}{'morte@':>8}{'spike p10':>11}")
    print("-" * 124)
    ordered = sorted(rows, key=lambda r: -(r["tension_pct"] or 0.0))
    for r in ordered:
        def pct(key, digits=0):
            return f"{r[key]:.{digits}f}%" if r[key] is not None else "  —"
        pico = f"{r['peak_trauma']:.2f}" if r["peak_trauma"] is not None else "  —"
        habilidade = pct("ability_useful_pct")
        bau = f"{100*r['chest_efficiency']:.0f}%" if r["chest_efficiency"] is not None else "  —"
        empurra = f"{r['pushed_per_entry']:.1f}" if r["pushed_per_entry"] is not None else "  —"
        recuo = f"{r['retreat_per_entry']:.1f}" if r["retreat_per_entry"] is not None else "  —"
        morte = pct("death_depth_pct")
        p10 = f"{r['spike_margin_p10']:.2f}s" if r["spike_margin_p10"] is not None else "  —"
        print(f"{r['section']:<20}{r['category']:<13}{pico:>7}{pct('tension_pct'):>8}"
              f"{pct('over_trap_pct'):>7}{pct('lethal_step_pct'):>8}{pct('web_pct'):>7}"
              f"{habilidade:>8}{bau:>7}{empurra:>8}{recuo:>7}{morte:>8}{p10:>11}")
    print("-" * 124)
    print("pico=trauma maximo na secao | tensao=% de decisoes com celula letal ao lado | sobre=em cima dela")
    print("passo!=escolheu celula que mata | hab.ok=% dos usos da habilidade aproveitados")
    print("morte@=profundidade da morte em % do comprimento da secao")


def print_type_profile(rows: list) -> None:
    by_type = defaultdict(list)
    for row in rows:
        by_type[row["category"]].append(row)

    print(f"\nPERFIL POR TIPO DECLARADO   (RUSH deveria correr; DELAY deveria esperar)")
    print(f"{'tipo':<14}{'secoes':>7}{'travessias':>12}{'dec/celula':>12}"
          f"{'WAIT%':>8}{'lateral%':>10}{'recuo%':>8}{'tensao%':>9}{'pico':>7}")
    print("-" * 87)

    def med(group: list, key: str) -> str:
        values = [r[key] for r in group if r[key] is not None]
        return f"{statistics.median(values):.2f}" if values else "—"

    for category, group in sorted(by_type.items(), key=lambda kv: -len(kv[1])):
        timed = sum(r["traversals_timed"] for r in group)
        print(f"{category:<14}{len(group):>7}{timed:>12}"
              f"{med(group, 'steps_per_cell'):>12}{med(group, 'wait_pct'):>8}"
              f"{med(group, 'lateral_pct'):>10}{med(group, 'back_pct'):>8}"
              f"{med(group, 'tension_pct'):>9}{med(group, 'peak_trauma'):>7}")

    thin = [r["section"] for r in rows if r["traversals_timed"] < 5]
    print("\nmediana ENTRE SECOES do tipo (nao entre travessias): secao muito visitada nao domina.")
    if thin:
        print(f"AVISO: {len(thin)} secoes com menos de 5 travessias cronometradas - ritmo nao confiavel nelas.")


def parse_args():
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--model_path", type=str, required=True)
    p.add_argument("--env_path", type=str, required=True,
                   help="binario do jogo: o do editor ou o exportado congelado em que o modelo treinou")
    p.add_argument("--steps", type=int, default=40000, help="steps somados entre os envs")
    p.add_argument("--n_parallel", type=int, default=4)
    p.add_argument("--speedup", type=int, default=16)
    p.add_argument("--n_stack", type=int, default=4)
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--viz", action="store_true")
    p.add_argument("--deterministic", action="store_true",
                   help="NAO recomendado: argmax trava o agente e infla morte por trauma")
    p.add_argument("--tag", type=str, default="", help="sufixo no nome do arquivo de saida")
    p.add_argument("--dump_raw", type=str, default=None,
                   help="grava o info de cada decisao, por jogo, para recalcular indicadores sem rodar o jogo")
    p.add_argument("--procedural", action="store_true",
                   help="repassa --procedural ao jogo: secoes do gerador, uma semente do banco por episodio")
    return p.parse_args()


def main():
    args = parse_args()
    catalog = load_section_catalog()
    print(f"[EVAL] catalogo: {len(catalog)} secoes decodificadas do Maps.tscn")

    raw = collect(args)
    if args.dump_raw:
        write_dump(raw, args)
    if not raw["sections"]:
        print("[EVAL] nenhuma secao registrada — o canal `info` trouxe `map_name`? Abortando sem escrever.")
        return

    rows = summarize(raw, catalog)
    stamp = time.strftime("%Y-%m-%d_%H%M") + (f"_{args.tag}" if args.tag else "")
    csv_path, json_path = write_outputs(rows, raw, args, stamp)
    print_report(rows, raw)
    print_tension_report(rows)
    print_type_profile(rows)
    print(f"\n[EVAL] CSV : {os.path.abspath(csv_path)}")
    print(f"[EVAL] JSON: {os.path.abspath(json_path)}")


if __name__ == "__main__":
    main()
