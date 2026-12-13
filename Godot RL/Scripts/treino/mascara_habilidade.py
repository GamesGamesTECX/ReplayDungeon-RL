import json
import os
import zipfile

import numpy as np
import torch
from sb3_contrib import MaskablePPO
from stable_baselines3 import PPO
from stable_baselines3.common.vec_env import VecEnvWrapper

ACTION_COUNT = 6
ACTION_ABILITY = 5
CHARGE_FROM_END = 2
CHARGE_FULL = 1.0 - 1e-6


def mascaras(stacked_obs: np.ndarray) -> np.ndarray:
    masks = np.ones((stacked_obs.shape[0], ACTION_COUNT), dtype=bool)
    masks[:, ACTION_ABILITY] = stacked_obs[:, -CHARGE_FROM_END] >= CHARGE_FULL
    return masks


class MascaraHabilidade(VecEnvWrapper):
    def __init__(self, venv):
        super().__init__(venv)
        self.last_obs = None

    def reset(self):
        self.last_obs = self.venv.reset()
        return self.last_obs

    def step_async(self, actions):
        self.venv.step_async(actions)

    def step_wait(self):
        obs, rewards, dones, infos = self.venv.step_wait()
        self.last_obs = obs
        return obs, rewards, dones, infos

    def _masks(self) -> list:
        return list(mascaras(self.last_obs["obs"]))

    def get_attr(self, attr_name, indices=None):
        if attr_name == "action_masks":
            return self._masks()
        return self.venv.get_attr(attr_name, indices)

    def env_method(self, method_name, *method_args, indices=None, **method_kwargs):
        if method_name == "action_masks":
            return self._masks()
        return self.venv.env_method(method_name, *method_args, indices=indices, **method_kwargs)


def is_maskable(model_path: str) -> bool:
    with zipfile.ZipFile(_zip_path(model_path)) as archive:
        data = json.loads(archive.read("data").decode("utf-8"))
    return str(data.get("policy_class", {}).get("__module__", "")).startswith("sb3_contrib")


def carregar_modelo(model_path: str, **kwargs):
    algo = MaskablePPO if is_maskable(model_path) else PPO
    return algo.load(_zip_path(model_path), **kwargs)


def prever(model, obs: dict, deterministic: bool = False):
    if isinstance(model, MaskablePPO):
        return model.predict(obs, deterministic=deterministic, action_masks=mascaras(obs["obs"]))
    return model.predict(obs, deterministic=deterministic)


def probabilidades(model, obs: dict) -> np.ndarray:
    obs_tensor, _ = model.policy.obs_to_tensor(obs)
    with torch.no_grad():
        if isinstance(model, MaskablePPO):
            dist = model.policy.get_distribution(obs_tensor, action_masks=mascaras(obs["obs"]))
        else:
            dist = model.policy.get_distribution(obs_tensor)
    inner = getattr(dist, "distributions", None) or dist.distribution
    if isinstance(inner, list):
        inner = inner[0]
    return inner.probs.cpu().numpy()


def _zip_path(model_path: str) -> str:
    if not os.path.exists(model_path) and os.path.exists(model_path + ".zip"):
        return model_path + ".zip"
    return model_path
