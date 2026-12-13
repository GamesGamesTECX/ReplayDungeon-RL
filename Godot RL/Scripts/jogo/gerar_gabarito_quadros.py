import argparse
import json
import pathlib
import sys

import numpy as np
from gymnasium import spaces
from stable_baselines3.common.vec_env.stacked_observations import StackedObservations

PER_FRAME = 123
N_STACK = 4


def frame(i: int) -> np.ndarray:
    base = np.full(PER_FRAME, (i + 1) / 10.0, dtype=np.float32)
    base += np.linspace(0.0, 0.01, PER_FRAME, dtype=np.float32)
    return base


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=str, default="framestack_golden.json")
    args = ap.parse_args()

    obs_space = spaces.Box(low=-np.inf, high=np.inf, shape=(PER_FRAME,), dtype=np.float32)
    stacker = StackedObservations(num_envs=1, n_stack=N_STACK, observation_space=obs_space)

    steps = []
    stacked = stacker.reset(np.expand_dims(frame(0), 0))
    steps.append({"pushed": frame(0).tolist(), "stacked": stacked[0].tolist()})

    for i in range(1, 4):
        dones = np.array([False])
        stacked, _ = stacker.update(np.expand_dims(frame(i), 0), dones, [{}])
        steps.append({"pushed": frame(i).tolist(), "stacked": stacked[0].tolist()})

    for idx, s in enumerate(steps):
        head = ["%.3f" % v for v in s["stacked"][:4]]
        tail = ["%.3f" % v for v in s["stacked"][-4:]]
        print(f"  step {idx}: stacked[:4]={head} ... stacked[-4:]={tail}")

    out = {"per_frame": PER_FRAME, "n_stack": N_STACK, "steps": steps}
    pathlib.Path(args.out).write_text(json.dumps(out, default=int), encoding="utf-8")
    print(f"[OK] gabarito de empilhamento em: {pathlib.Path(args.out).resolve()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
