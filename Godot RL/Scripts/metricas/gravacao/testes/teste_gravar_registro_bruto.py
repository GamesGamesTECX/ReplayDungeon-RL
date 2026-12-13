from Scripts import caminhos
import argparse
import json
import math
import os
import tempfile

import gymnasium as gym
import numpy as np
from gymnasium import spaces
from stable_baselines3.common.vec_env import DummyVecEnv

from Scripts.metricas.gravacao import gravar_registro

C3_MODEL = str(caminhos.MODELOS / "v10_obs438_act6" / "2026-10-30_v10c3-run2-continuo.zip")
C3_BINARY = str(caminhos.BINARIOS / "treino_d2e203a" / "ReplayDungeon_Treino.exe")
PER_FRAME, N_STACK, N_PARALLEL = 438, 4, 4
SECTIONS = ["[RUSH]Section_24", "[RISK]Section_A", "[DELAY]Section_B", "[COLLECT]Section_C"]
SOURCES = ["spike", "saw", "void", "skeleton"]
HAZARD_VALUES = [0.0, -0.4, -0.8, -1.0]
STEPS = 2000

failures = []


def check(label: str, ok: bool, detail: str) -> None:
    print(f"  {'OK   ' if ok else 'FALHA'} {label}: {detail}")
    if not ok:
        failures.append(label)


class FakeGodotEnv(gym.Env):
    observation_space = spaces.Dict({"obs": spaces.Box(-1.0, 1.0, (PER_FRAME,), np.float32)})
    action_space = spaces.MultiDiscrete([6])

    def __init__(self):
        self._new_episode()

    def _new_episode(self):
        self.section = 0
        self.in_section = 0
        self.ticks = 0
        self.distance = 0
        self.pickups = 0
        self.chests = 0
        self.uses = 0
        self.pushed = 0.0

    def _obs(self):
        frame = np.random.uniform(-1.0, 1.0, PER_FRAME).astype(np.float32)
        frame[-2] = 1.0 if np.random.rand() < 0.3 else 0.0
        return {"obs": frame}

    def reset(self, seed=None, options=None):
        self._new_episode()
        return self._obs(), {}

    def step(self, action):
        self.ticks += 1
        self.in_section += 1
        if np.random.rand() < 0.6:
            self.distance += 1
        if np.random.rand() < 0.1:
            self.pickups += 1
        if np.random.rand() < 0.02:
            self.chests += 1
        if int(action[0]) == 5:
            self.uses += 1
        if np.random.rand() < 0.05:
            self.pushed += 1.0
        if self.in_section > np.random.randint(8, 16):
            self.section = (self.section + 1) % len(SECTIONS)
            self.in_section = 0
        died = bool(np.random.rand() < 0.02)
        timeout = self.ticks >= 60
        info = {
            "map_name": SECTIONS[self.section], "prev_action": int(action[0]), "pickups": self.pickups,
            "trauma": round(float(np.random.rand()), 3), "died": died,
            "death_cause": "trap" if died else "none",
            "death_source": SOURCES[np.random.randint(len(SOURCES))] if died else "none",
            "distance": self.distance, "pushed_depth": self.pushed, "chests_opened": self.chests,
            "ability_uses": self.uses, "ability_useful": self.uses // 2,
            "hazard": [HAZARD_VALUES[np.random.randint(4)] for _ in range(6)],
            "spike_dt": [round(float(np.random.uniform(-1.0, 2.0)), 3) for _ in range(6)],
            "can_move": bool(np.random.rand() > 0.05), "web_arrow": int(np.random.randint(3)),
            "step_target": HAZARD_VALUES[np.random.randint(4)],
        }
        return self._obs(), 0.0, died or timeout, False, info


def fake_factory(env_path, show_window, seed, n_parallel, speedup, **kwargs):
    return DummyVecEnv([FakeGodotEnv] * n_parallel)


def args_for(dump_raw) -> argparse.Namespace:
    return argparse.Namespace(model_path=C3_MODEL, env_path=C3_BINARY, steps=STEPS, n_parallel=N_PARALLEL,
                              speedup=16, n_stack=N_STACK, seed=300, viz=False, deterministic=False,
                              dump_raw=dump_raw, procedural=False)


def replay(trajectories: list, drop: str = "", ignore_done: bool = False) -> dict:
    tally = gravar_registro.Tally(len(trajectories))
    for index, trajectory in enumerate(trajectories):
        for record in trajectory:
            info = {k: v for k, v in record.items() if k != drop}
            tally.add(index, info, False if ignore_done else bool(record["done"]))
    return {"sections": tally.sections, "episodes": tally.episodes}


def by_section(raw: dict) -> dict:
    return {row["section"]: row for row in gravar_registro.summarize(raw, {})}


def differences(expected: dict, got: dict) -> list:
    diffs = []
    for section in sorted(set(expected) | set(got)):
        a, b = expected.get(section), got.get(section)
        if a is None or b is None:
            diffs.append(f"{section}: so de um lado")
            continue
        for key in a:
            x, y = a[key], b.get(key)
            if key == "deaths_by_source":
                same = sorted(x.split()) == sorted(y.split())
            elif isinstance(x, float) and isinstance(y, float):
                same = math.isclose(x, y, abs_tol=1e-3)
            else:
                same = x == y
            if not same:
                diffs.append(f"{section}.{key}: {x!r} x {y!r}")
    return diffs


def main() -> int:
    np.random.seed(0)
    gravar_registro.StableBaselinesGodotEnv = fake_factory

    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "registro.json")
        args = args_for(path)
        raw = gravar_registro.collect(args)
        gravar_registro.write_dump(raw, args)
        with open(path, encoding="utf-8") as fh:
            dump = json.load(fh)

    trajectories = dump["trajectories"]
    records = [r for t in trajectories for r in t]
    print("[1] forma do registro")
    check("uma linha por decisao de cada jogo", len(trajectories) == N_PARALLEL and len(records) == raw["steps"],
          f"{len(trajectories)} jogos, {len(records)} linhas de {raw['steps']} decisoes")
    check("toda linha tem acao e done", all("action" in r and "done" in r for r in records),
          f"{sum(1 for r in records if r['done'])} dones")
    check("config com semente e binario", dump["config"]["seed"] == 300 and dump["config"]["env_path"] == C3_BINARY,
          f"semente {dump['config']['seed']}, {dump['config']['env_path']}")

    print("[2] a acao gravada e a do jogo certo")
    mismatched = sum(1 for r in records if r["prev_action"] != r["action"])
    check("prev_action == action em toda linha", mismatched == 0, f"{mismatched} diferentes de {len(records)}")

    print("[3] CASO: tabelas refeitas do registro")
    live = by_section(raw)
    diffs = differences(live, by_section(replay(trajectories)))
    deaths = sum(row["deaths"] for row in live.values())
    timeouts = sum(row["timeouts"] for row in live.values())
    check("iguais as da coleta", not diffs and deaths > 0 and timeouts > 0,
          f"{len(live)} secoes, {deaths} mortes, {timeouts} tempos esgotados, {len(diffs)} diferencas "
          f"{diffs[:3]}")

    print("[4] CONTROLE: registro sem `pickups`")
    diffs = differences(live, by_section(replay(trajectories, drop="pickups")))
    check("as tabelas mudam", any(".coins_collected" in d for d in diffs), f"{len(diffs)} diferencas, ex.: {diffs[:2]}")

    print("[5] CONTROLE: registro lido sem o done")
    blind = by_section(replay(trajectories, ignore_done=True))
    lost = sum(row["deaths"] + row["timeouts"] for row in blind.values())
    check("mortes e tempos esgotados somem", lost == 0 and differences(live, blind),
          f"{lost} mortes + tempos esgotados (coleta: {deaths + timeouts})")

    print("[6] sem --dump_raw")
    raw = gravar_registro.collect(args_for(None))
    check("nada guardado", raw["trajectories"] is None, repr(raw["trajectories"]))

    print("\nREPROVADO: " + ", ".join(failures) if failures else "\nAPROVADO")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
