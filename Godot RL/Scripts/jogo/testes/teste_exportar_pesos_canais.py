import json
import os
import sys
import tempfile

import gymnasium as gym
import numpy as np
from gymnasium import spaces
from sb3_contrib import MaskablePPO
from stable_baselines3.common.vec_env import DummyVecEnv, VecFrameStack

from Scripts.jogo import exportar_pesos
from Scripts.treino.mascara_habilidade import MascaraHabilidade

N_STACK = 4
failures = []


def check(label: str, ok: bool, detail: str) -> None:
    print(f"  {'OK   ' if ok else 'FALHA'} {label}: {detail}")
    if not ok:
        failures.append(label)


def fake_env(per_frame: int):
    class FakeGodotEnv(gym.Env):
        observation_space = spaces.Dict({"obs": spaces.Box(-1.0, 1.0, (per_frame,), np.float32)})
        action_space = spaces.MultiDiscrete([6])

        def reset(self, seed=None, options=None):
            return {"obs": np.zeros(per_frame, np.float32)}, {}

        def step(self, action):
            return {"obs": np.zeros(per_frame, np.float32)}, 0.0, False, False, {}

    return FakeGodotEnv


def model_for(per_frame: int) -> MaskablePPO:
    env = MascaraHabilidade(VecFrameStack(DummyVecEnv([fake_env(per_frame)]), n_stack=N_STACK))
    return MaskablePPO("MultiInputPolicy", env, n_steps=64, batch_size=64, verbose=0, device="cpu", seed=0)


def run_export(model: MaskablePPO, folder: str, name: str) -> tuple:
    zip_path = os.path.join(folder, f"{name}.zip")
    out_path = os.path.join(folder, f"{name}.json")
    model.save(zip_path)
    argv = sys.argv
    sys.argv = ["exportar_pesos.py", zip_path, "--out", out_path]
    try:
        code = exportar_pesos.main()
    finally:
        sys.argv = argv
    return code, out_path


def main() -> int:
    models = {per: model_for(per) for per in (123, 438, 124)}

    print("[1] check_compatible aceita as duas linhagens do jogo")
    for per in (123, 438):
        problems = exportar_pesos.check_compatible(models[per], N_STACK)
        check(f"{per} por quadro", problems == [], str(problems) or "compativel")

    print("[2] CONTROLE: a v7 (124 por quadro) continua recusada")
    problems = exportar_pesos.check_compatible(models[124], N_STACK)
    check("124 por quadro recusado", len(problems) == 1 and "124" in problems[0], str(problems))

    with tempfile.TemporaryDirectory() as folder:
        print("[3] export inteiro do modelo de 438")
        code, out_path = run_export(models[438], folder, "canais")
        written = json.load(open(out_path, encoding="utf-8")) if os.path.exists(out_path) else {}
        check("codigo de saida 0 (o auto-teste do export passou)", code == 0, f"codigo {code}")
        check("JSON com 438 por quadro e 1752 na entrada", written.get("obs_per_frame") == 438
              and written.get("layers", [{}])[0].get("in") == 438 * N_STACK,
              f"obs_per_frame {written.get('obs_per_frame')}, entrada {written.get('layers', [{}])[0].get('in')}")
        check("marca da mascara gravada", written.get("mask_ability_without_charge") is True,
              str(written.get("mask_ability_without_charge")))

        print("[4] CONTROLE: export inteiro do modelo de 124")
        code, out_path = run_export(models[124], folder, "v7")
        check("codigo 2 e nada escrito", code == 2 and not os.path.exists(out_path), f"codigo {code}")

    print("\nREPROVADO: " + ", ".join(failures) if failures else "\nAPROVADO")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
