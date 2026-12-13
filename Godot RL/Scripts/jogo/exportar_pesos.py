import argparse
import hashlib
import json
import pathlib
import sys

import numpy as np
import torch
from gymnasium import spaces
from sb3_contrib import MaskablePPO
from stable_baselines3 import PPO

from Scripts.treino.mascara_habilidade import carregar_modelo

EXPECTED_OBS_PER_FRAME = (123, 438)
CHANNELS_OBS_PER_FRAME = 438
EXPECTED_ACTIONS = 6
EXPECTED_N_STACK = 4
SELF_CHECK_TOL = 1e-4


def linear_to_dict(linear: torch.nn.Linear) -> dict:
    return {
        "in": linear.in_features,
        "out": linear.out_features,
        "weight": linear.weight.detach().cpu().numpy().tolist(),
        "bias": linear.bias.detach().cpu().numpy().tolist(),
    }


def check_compatible(model: PPO, n_stack: int) -> list:
    problems = []
    obs_space = model.observation_space
    if not isinstance(obs_space, spaces.Dict) or list(obs_space.spaces.keys()) != ["obs"]:
        problems.append(f"obs tem que ser Dict com a chave unica 'obs'; veio {obs_space}")
        return problems

    stacked = obs_space["obs"].shape[0]
    if stacked % n_stack != 0:
        problems.append(f"obs empilhada {stacked} nao divide por n_stack {n_stack}")
    elif stacked // n_stack not in EXPECTED_OBS_PER_FRAME:
        problems.append(f"obs por frame = {stacked // n_stack}, o jogo monta {' ou '.join(map(str, EXPECTED_OBS_PER_FRAME))}")

    act = model.action_space
    if isinstance(act, spaces.MultiDiscrete):
        if len(act.nvec) != 1:
            problems.append(f"acao com {len(act.nvec)} dimensoes; o MLPPolicy amostra UMA categorica")
        elif int(act.nvec[0]) != EXPECTED_ACTIONS:
            problems.append(f"acoes = {int(act.nvec[0])}, o jogo tem {EXPECTED_ACTIONS}")
    elif isinstance(act, spaces.Discrete):
        if int(act.n) != EXPECTED_ACTIONS:
            problems.append(f"acoes = {int(act.n)}, o jogo tem {EXPECTED_ACTIONS}")
    else:
        problems.append(f"espaco de acao {act} nao e categorico")

    policy_net = model.policy.mlp_extractor.policy_net
    linears = [m for m in policy_net if isinstance(m, torch.nn.Linear)]
    others = [m for m in policy_net if not isinstance(m, torch.nn.Linear)]
    if len(linears) != 2:
        problems.append(f"esperava 2 Linear no policy_net, achei {len(linears)}")
    if not others or not all(isinstance(m, torch.nn.Tanh) for m in others):
        problems.append(f"ativacao tem que ser Tanh (o MLPPolicy.gd so faz tanh); veio {[type(m).__name__ for m in others]}")
    return problems


def replay_json(data: dict, obs: np.ndarray) -> np.ndarray:
    x = obs.astype(np.float64)
    for idx, layer in enumerate(data["layers"]):
        x = np.asarray(layer["weight"], dtype=np.float64) @ x + np.asarray(layer["bias"], dtype=np.float64)
        if idx < len(data["layers"]) - 1:
            x = np.tanh(x)
    return x


def sb3_logits(model: PPO, obs: np.ndarray) -> np.ndarray:
    policy = model.policy
    with torch.no_grad():
        features = policy.extract_features({"obs": torch.from_numpy(obs).unsqueeze(0)})
        latent = policy.mlp_extractor.policy_net(features)
        return policy.action_net(latent).squeeze(0).numpy().astype(np.float64)


def self_check(model: PPO, data: dict) -> bool:
    n = data["obs_stacked"]
    rng = np.random.default_rng(1234)
    cases = {
        "zeros": np.zeros(n, dtype=np.float32),
        "ones": np.ones(n, dtype=np.float32),
        "rand": rng.uniform(-1.0, 1.0, size=n).astype(np.float32),
    }
    worst = 0.0
    for vec in cases.values():
        worst = max(worst, float(np.max(np.abs(replay_json(data, vec) - sb3_logits(model, vec)))))

    corrupt = json.loads(json.dumps(data))
    corrupt["layers"][0]["bias"][0] += 50.0
    control = float(np.max(np.abs(replay_json(corrupt, cases["rand"]) - sb3_logits(model, cases["rand"]))))

    print(f"     auto-checagem: JSON x SB3 pior dif = {worst:.2e} (tol {SELF_CHECK_TOL:.0e}); "
          f"controle corrompido = {control:.2e}")
    if control <= SELF_CHECK_TOL:
        print("[ERR] controle positivo NAO divergiu: a auto-checagem esta cega")
        return False
    return worst < SELF_CHECK_TOL


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("model_zip", type=str)
    ap.add_argument("--out", type=str, default="policy_weights_preview.json")
    ap.add_argument("--n_stack", type=int, default=EXPECTED_N_STACK)
    args = ap.parse_args()

    zip_path = pathlib.Path(args.model_zip)
    if not zip_path.exists():
        print(f"[ERR] modelo nao encontrado: {zip_path}")
        return 1

    model = carregar_modelo(str(zip_path), device="cpu")
    problems = check_compatible(model, args.n_stack)
    if problems:
        print(f"[ERR] {zip_path.name} NAO roda no jogo atual (linhagens v8_obs123_act6 e v9_obs438_act6). Nada foi escrito.")
        for p in problems:
            print(f"      - {p}")
        print("      outra linhagem exige revisar MLPPolicy.gd / AIController3D.gd antes de exportar")
        return 2

    policy = model.policy
    linears = [m for m in policy.mlp_extractor.policy_net if isinstance(m, torch.nn.Linear)]
    layers = [linear_to_dict(linears[0]), linear_to_dict(linears[1]), linear_to_dict(policy.action_net)]
    stacked = model.observation_space["obs"].shape[0]

    out = {
        "source_zip": zip_path.name,
        "source_sha256": hashlib.sha256(zip_path.read_bytes()).hexdigest(),
        "obs_stacked": int(stacked),
        "obs_per_frame": int(stacked // args.n_stack),
        "n_stack": args.n_stack,
        "hidden": [layers[0]["out"], layers[1]["out"]],
        "actions": layers[2]["out"],
        "activation": "tanh",
        "mask_ability_without_charge": isinstance(model, MaskablePPO),
        "layers": layers,
    }

    print(f"[OK] {zip_path.name}  (mascara da habilidade: {out['mask_ability_without_charge']})")
    print(f"     obs empilhada = {stacked}  (por frame = {stacked // args.n_stack} x {args.n_stack})")
    print(f"     shapes: {layers[0]['in']}->{layers[0]['out']}->{layers[1]['out']}->{layers[2]['out']}")
    if out["obs_per_frame"] == CHANNELS_OBS_PER_FRAME:
        print("[!]  438 por frame: o jogo so monta isso com AIController3D.use_vision_channels ligado na cena; "
              "desligado, o AgentDriver recusa os pesos")

    text = json.dumps(out, default=int)
    if not self_check(model, json.loads(text)):
        print("[ERR] o JSON NAO reproduz a politica do SB3. Nada foi escrito.")
        return 3
    out_path = pathlib.Path(args.out)
    out_path.write_text(text, encoding="utf-8")
    print(f"     escrito em: {out_path.resolve()}  ({out_path.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
