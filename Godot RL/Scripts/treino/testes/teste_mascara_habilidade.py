from Scripts import caminhos
import os
import tempfile

import gymnasium as gym
import numpy as np
from gymnasium import spaces
from sb3_contrib import MaskablePPO
from stable_baselines3 import PPO
from stable_baselines3.common.vec_env import DummyVecEnv, VecFrameStack
from stable_baselines3.common.vec_env.vec_monitor import VecMonitor

from Scripts.treino.mascara_habilidade import ACTION_ABILITY, MascaraHabilidade, carregar_modelo, is_maskable, mascaras, prever

PER_FRAME, N_STACK = 123, 4
CHANNELS_PER_FRAME = 438
V7_MODEL = str(caminhos.ARQUIVO_2026_11_20 / "models" / "v7_obs124_act6" / "2026-09-20_v7-run4-longo2.zip")

failures = []


def check(label: str, ok: bool, detail: str) -> None:
    print(f"  {'OK   ' if ok else 'FALHA'} {label}: {detail}")
    if not ok:
        failures.append(label)


class FakeGodotEnv(gym.Env):
    observation_space = spaces.Dict({"obs": spaces.Box(-1.0, 1.0, (PER_FRAME,), np.float32)})
    action_space = spaces.MultiDiscrete([6])

    def _obs(self):
        frame = np.random.uniform(-1.0, 1.0, PER_FRAME).astype(np.float32)
        frame[-2] = 1.0 if np.random.rand() < 0.3 else 0.5
        return {"obs": frame}

    def reset(self, seed=None, options=None):
        return self._obs(), {}

    def step(self, action):
        return self._obs(), float(action[0] == ACTION_ABILITY), bool(np.random.rand() < 0.03), False, {}


class Recorder(MascaraHabilidade):
    def __init__(self, venv):
        super().__init__(venv)
        self.log = []

    def step_async(self, actions):
        charges = self.last_obs["obs"][:, -2]
        self.log.extend(zip(np.asarray(actions).reshape(-1).tolist(), charges.tolist()))
        super().step_async(actions)


def train(algo):
    recorder = Recorder(VecFrameStack(DummyVecEnv([FakeGodotEnv] * 4), n_stack=N_STACK))
    model = algo("MultiInputPolicy", VecMonitor(recorder), n_steps=512, batch_size=64, ent_coef=0.05,
                 verbose=0, device="cpu", seed=0)
    model.learn(total_timesteps=2048 * 3)
    without_charge = [a for a, c in recorder.log if c < 1.0]
    return sum(1 for a in without_charge if a == ACTION_ABILITY), len(without_charge), model


def stacked(charge: float, per_frame: int = PER_FRAME) -> dict:
    vec = np.random.uniform(-1.0, 1.0, (1, per_frame * N_STACK)).astype(np.float32)
    vec[0, -2] = charge
    return {"obs": vec}


def main() -> int:
    print("[1] regra da mascara (123 por quadro; e 438, a obs em canais do candidato 2)")
    for per_frame in (PER_FRAME, CHANNELS_PER_FRAME):
        for charge, expected in [(1.0, True), (0.9999, False), (0.5, False), (0.0, False)]:
            masks = mascaras(stacked(charge, per_frame)["obs"])
            check(f"{per_frame} por quadro, carga {charge}", bool(masks[0, ACTION_ABILITY]) == expected and masks[0, :ACTION_ABILITY].all(),
                  f"ABILITY {'livre' if masks[0, ACTION_ABILITY] else 'bloqueada'}, outras {masks[0, :ACTION_ABILITY].tolist()}")

    print("[2] CONTROLE: PPO sem mascara")
    pressed, total, _ = train(PPO)
    check("PPO aperta sem carga", pressed > 0, f"{pressed} de {total} decisoes sem carga")

    print("[3] CASO: MaskablePPO com a mascara")
    pressed, total, model = train(MaskablePPO)
    check("MaskablePPO nunca aperta sem carga", pressed == 0 and total > 0, f"{pressed} de {total} decisoes sem carga")

    print("[4] zip salvo e prever")
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "maskable.zip")
        model.save(path)
        reloaded = carregar_modelo(path, device="cpu")
        check("zip MaskablePPO reconhecido", is_maskable(path) and isinstance(reloaded, MaskablePPO),
              type(reloaded).__name__)
    low = [int(prever(reloaded, stacked(0.5))[0].reshape(-1)[0]) for _ in range(300)]
    full = [int(prever(reloaded, stacked(1.0))[0].reshape(-1)[0]) for _ in range(300)]
    check("carga 0,5: ABILITY nunca", low.count(ACTION_ABILITY) == 0, f"{low.count(ACTION_ABILITY)} de 300")
    check("CONTROLE carga cheia: ABILITY aparece", full.count(ACTION_ABILITY) > 0, f"{full.count(ACTION_ABILITY)} de 300")

    print("[5] REGRESSAO: v7 run4 (PPO comum)")
    v7 = carregar_modelo(V7_MODEL, device="cpu")
    check("v7 volta como PPO", not is_maskable(V7_MODEL) and type(v7) is PPO, type(v7).__name__)
    same = 0
    for _ in range(50):
        obs = {"obs": np.random.uniform(-1.0, 1.0, (1, 124 * N_STACK)).astype(np.float32)}
        obs["obs"][0, -2] = 0.5
        same += int(np.array_equal(prever(v7, obs, deterministic=True)[0], v7.predict(obs, deterministic=True)[0]))
    check("prever == PPO.predict no v7 (carga 0,5)", same == 50, f"{same} de 50 iguais")

    print("\nREPROVADO: " + ", ".join(failures) if failures else "\nAPROVADO")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
