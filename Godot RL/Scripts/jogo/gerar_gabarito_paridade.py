import argparse
import json
import pathlib
import sys

import numpy as np
import torch
from Scripts.treino.mascara_habilidade import carregar_modelo


def fixed_obs(n: int) -> dict:
    ramp = np.linspace(-1.0, 1.0, n, dtype=np.float32)
    rng = np.random.default_rng(1234)
    rand = rng.uniform(-1.0, 1.0, size=n).astype(np.float32)
    return {
        "zeros": np.zeros(n, dtype=np.float32),
        "ones": np.ones(n, dtype=np.float32),
        "ramp": ramp,
        "rand_seed1234": rand,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("model_zip", type=str)
    ap.add_argument("--out", type=str, default="parity_golden.json")
    args = ap.parse_args()

    model = carregar_modelo(args.model_zip, device="cpu")
    policy = model.policy.to("cpu")
    n = model.observation_space["obs"].shape[0]

    cases = {}
    for name, vec in fixed_obs(n).items():
        with torch.no_grad():
            x = torch.from_numpy(vec).unsqueeze(0)
            latent = policy.mlp_extractor.policy_net(x)
            logits = policy.action_net(latent)
        cases[name] = {
            "obs": vec.tolist(),
            "logits": logits.squeeze(0).numpy().tolist(),
        }
        print(f"  {name:14s} logits = {['%.5f' % v for v in cases[name]['logits']]}")

    out = {"source_zip": pathlib.Path(args.model_zip).name, "obs_size": int(n), "cases": cases}
    pathlib.Path(args.out).write_text(json.dumps(out, default=int), encoding="utf-8")
    print(f"[OK] gabarito escrito em: {pathlib.Path(args.out).resolve()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
