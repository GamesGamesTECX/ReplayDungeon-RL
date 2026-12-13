from Scripts import caminhos
import argparse
import sys

import gymnasium as gym
import numpy as np
from gymnasium import spaces
from sb3_contrib import MaskablePPO
from stable_baselines3 import PPO
from stable_baselines3.common.vec_env import DummyVecEnv

from Scripts.metricas.gravacao import gravar_registro
from Scripts.treino.mascara_habilidade import ACTION_ABILITY

C3_MODEL = str(caminhos.MODELOS / "v10_obs438_act6" / "2026-10-30_v10c3-run2-continuo.zip")
C3_BINARY = str(caminhos.BINARIOS / "treino_d2e203a" / "ReplayDungeon_Treino.exe")
PER_FRAME, N_STACK = 438, 4
SECTION = "[RUSH]Section_24"
STEPS = 2000

failures = []
launched = []


def check(label: str, ok: bool, detail: str) -> None:
    print(f"  {'OK   ' if ok else 'FALHA'} {label}: {detail}")
    if not ok:
        failures.append(label)


def fake_env_class(charge: float):
    class FakeGodotEnv(gym.Env):
        observation_space = spaces.Dict({"obs": spaces.Box(-1.0, 1.0, (PER_FRAME,), np.float32)})
        action_space = spaces.MultiDiscrete([6])

        def __init__(self):
            self.distance = 0

        def _obs(self):
            frame = np.random.uniform(-1.0, 1.0, PER_FRAME).astype(np.float32)
            frame[-2] = charge
            return {"obs": frame}

        def reset(self, seed=None, options=None):
            return self._obs(), {}

        def step(self, action):
            self.distance += 1
            info = {
                "map_name": SECTION, "prev_action": int(action[0]), "pickups": 0, "trauma": 0.0, "died": False,
                "death_cause": "none", "death_source": "none", "distance": self.distance, "hazard": [0.0] * 6,
                "spike_dt": [-1.0] * 6, "can_move": True, "web_arrow": 0, "step_target": 0.0, "chests_opened": 0,
                "pushed_depth": 0.0, "ability_uses": 0, "ability_useful": 0,
            }
            return self._obs(), 0.0, False, False, info

    return FakeGodotEnv


def fake_factory(charge: float):
    def build(env_path, show_window, seed, n_parallel, speedup, **kwargs):
        launched.append(env_path)
        return DummyVecEnv([fake_env_class(charge)] * n_parallel)
    return build


def args_for(env_path: str) -> argparse.Namespace:
    return argparse.Namespace(model_path=C3_MODEL, env_path=env_path, steps=STEPS, n_parallel=4, speedup=16,
                              n_stack=N_STACK, seed=300, viz=False, deterministic=False, dump_raw=None, procedural=False)


def run(charge: float, env_path: str = C3_BINARY) -> tuple:
    gravar_registro.StableBaselinesGodotEnv = fake_factory(charge)
    raw = gravar_registro.collect(args_for(env_path))
    rows = gravar_registro.summarize(raw, {})
    return raw, rows[0]["act_ability_pct"] if rows else None


def main() -> int:
    np.random.seed(0)

    print("[1] ANTES: PPO.load no zip do candidato 3")
    try:
        PPO.load(C3_MODEL, device="cpu")
        check("PPO.load falha", False, "carregou")
    except TypeError as error:
        check("PPO.load falha", True, f"TypeError: {str(error)[:90]}")

    print("[2] o candidato 3 pelo carregar_modelo")
    model = gravar_registro.carregar_modelo(C3_MODEL, device="cpu")
    size = model.observation_space["obs"].shape[0]
    check("MaskablePPO com obs 438 x 4", isinstance(model, MaskablePPO) and size == PER_FRAME * N_STACK,
          f"{type(model).__name__}, obs {size}")

    print("[3] --env_path")
    real_predict = gravar_registro.prever
    raw, ability_pct = run(0.0)
    check("o ambiente sobe no binario pedido", launched[-1] == C3_BINARY, launched[-1])
    sys.argv = ["gravar_registro.py"]
    try:
        gravar_registro.parse_args()
        recusou = False
    except SystemExit:
        recusou = True
    check("sem --model_path e --env_path, o script recusa rodar", recusou, recusou)
    check("obs do ambiente gravada", raw["obs_size"] == PER_FRAME * N_STACK and raw["algo"] == "MaskablePPO",
          f"{raw['obs_size']}, {raw['algo']}")

    print("[4] CASO: sem carga, com a mascara")
    check("ABILITY sem carga = 0", raw["ability_no_charge"] == 0 and raw["decisions_no_charge"] >= STEPS,
          f"{raw['ability_no_charge']} de {raw['decisions_no_charge']} decisoes sem carga")
    check("coluna act_ability_pct = 0", ability_pct == 0.0, f"{ability_pct}%")

    print("[5] CONTROLE: o mesmo collect prevendo sem mascara")
    gravar_registro.prever = lambda m, obs, deterministic=False: m.predict(obs, deterministic=deterministic)
    raw, ability_pct = run(0.0)
    gravar_registro.prever = real_predict
    check("o contador pega ABILITY sem carga", raw["ability_no_charge"] > 0,
          f"{raw['ability_no_charge']} de {raw['decisions_no_charge']} decisoes sem carga")
    check("a coluna act_ability_pct tambem", (ability_pct or 0.0) > 0.0, f"{ability_pct}%")

    print("[6] CONTROLE: carga cheia, com a mascara")
    raw, ability_pct = run(1.0)
    check("nenhuma decisao sem carga", raw["decisions_no_charge"] == 0, f"{raw['decisions_no_charge']}")
    check("ABILITY aparece", (ability_pct or 0.0) > 0.0, f"{ability_pct}%")

    print("\nREPROVADO: " + ", ".join(failures) if failures else "\nAPROVADO")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
