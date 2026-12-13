import argparse
import os
import pathlib
import subprocess
import time
from collections import Counter, deque

from sb3_contrib import MaskablePPO
from stable_baselines3.common.callbacks import CheckpointCallback, BaseCallback
from stable_baselines3.common.logger import HumanOutputFormat
from stable_baselines3.common.vec_env import VecFrameStack
from stable_baselines3.common.vec_env.vec_monitor import VecMonitor

import godot_rl.core.godot_env as godot_env
from godot_rl.wrappers.onnx.stable_baselines_export import export_model_as_onnx
from godot_rl.wrappers.stable_baselines_wrapper import StableBaselinesGodotEnv

from Scripts import caminhos

from Scripts.metricas.calculo.aplicar_regua import build_record, grid_for_decision, metrics, summarize_life
from Scripts.treino.mascara_habilidade import MascaraHabilidade, carregar_modelo, prever

RUNNER_EXE = r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
PROJECT_PATH = str(caminhos.JOGO)


def _is_editor_binary(env_path: str) -> bool:
    return os.path.normcase(os.path.abspath(env_path)) == os.path.normcase(os.path.abspath(RUNNER_EXE))


def _patched_launch_env(self, env_path, port, show_window, framerate, seed,
                        action_repeat, speedup, **kwargs):
    cmd = [
        env_path,
        f"--port={port}",
        f"--env_seed={seed}",
        "--audio-driver", "Dummy",
    ]
    if _is_editor_binary(env_path):
        cmd += ["--path", PROJECT_PATH]
    if show_window is False:
        cmd += ["--disable-render-loop", "--headless"]
    if framerate is not None:
        cmd += ["--fixed-fps", str(framerate)]
    if action_repeat is not None:
        cmd += [f"--action_repeat={action_repeat}"]
    if speedup is not None:
        cmd += [f"--speedup={speedup}"]
    for key, value in kwargs.items():
        cmd += [f"--{key}={value}"]

    print("[LAUNCH]", " ".join(str(c) for c in cmd))
    self.proc = subprocess.Popen(cmd, start_new_session=True)


godot_env.GodotEnv._launch_env = _patched_launch_env


STOP_FILE = os.path.join(caminhos.TREINO, "_PARAR_treino.txt")


class WallClockStop(BaseCallback):
    def __init__(self, max_minutes: float):
        super().__init__()
        self.max_seconds = max_minutes * 60.0
        self.start = None

    def _on_training_start(self) -> None:
        self.start = time.time()

    def _on_step(self) -> bool:
        if os.path.exists(STOP_FILE):
            print(f"\n[STOP] {STOP_FILE} encontrado. Encerrando treino e salvando.")
            return False
        if self.max_seconds <= 0:
            return True
        if time.time() - self.start >= self.max_seconds:
            print(f"\n[STOP] Limite de {self.max_seconds/60:.0f} min atingido. Encerrando treino.")
            return False
        return True


class EntCoefDecay(BaseCallback):
    def __init__(self, start_value: float, final_value: float, decay_steps: int):
        super().__init__()
        self.start_value = start_value
        self.final_value = final_value
        self.decay_steps = max(decay_steps, 1)
        self.origin_step = 0

    def _on_training_start(self) -> None:
        self.origin_step = 0
        self._on_rollout_start()

    def _on_rollout_start(self) -> None:
        elapsed = self.model.num_timesteps - self.origin_step
        frac = min(elapsed / self.decay_steps, 1.0)
        self.model.ent_coef = self.start_value + frac * (self.final_value - self.start_value)
        self.logger.record("train/ent_coef_current", self.model.ent_coef)

    def _on_step(self) -> bool:
        return True


class CoinLogCallback(BaseCallback):
    def __init__(self):
        super().__init__()
        self.coins = []

    def _on_step(self) -> bool:
        for info, done in zip(self.locals.get("infos", []), self.locals.get("dones", [])):
            if done and isinstance(info, dict) and "coins" in info:
                self.coins.append(info["coins"])
        return True

    def _on_rollout_end(self) -> None:
        if self.coins:
            mean_coins = sum(self.coins) / len(self.coins)
            self.logger.record("rollout/coins_collected", mean_coins)
            print(f"[COINS] media coletada/episodio: {mean_coins:.2f} (n={len(self.coins)})")
            self.coins = []


class BehaviorLogCallback(BaseCallback):
    WAIT_ACTION = 4

    def __init__(self):
        super().__init__()
        self.records = []
        self.action_counts = {}
        self.action_total = 0

    def _on_step(self) -> bool:
        for act in self.locals.get("actions", []):
            a = int(act[0]) if hasattr(act, "__len__") else int(act)
            self.action_counts[a] = self.action_counts.get(a, 0) + 1
            self.action_total += 1
        for info, done in zip(self.locals.get("infos", []), self.locals.get("dones", [])):
            if done and isinstance(info, dict):
                ep = info.get("episode", {})
                self.records.append({
                    "cause": info.get("death_cause", "?"),
                    "source": str(info.get("death_source", "?") or "?"),
                    "dist": float(info.get("distance", 0) or 0),
                    "len": int(ep.get("l", 0)) if isinstance(ep, dict) else 0,
                    "completed": bool(info.get("completed", False)),
                })
        return True

    def _on_rollout_end(self) -> None:
        if not self.records:
            return
        n = len(self.records)
        causes = {}
        for r in self.records:
            key = "timeout" if (r["completed"] and r["cause"] == "none") else r["cause"]
            causes[key] = causes.get(key, 0) + 1
        avg_dist = sum(r["dist"] for r in self.records) / n
        stuck = sum(1 for r in self.records if r["len"] >= 250 and r["dist"] < 8)
        cause_str = " ".join(f"{k}:{v}" for k, v in sorted(causes.items(), key=lambda x: -x[1]))
        sources = {}
        for r in self.records:
            if r["completed"] and r["cause"] == "none":
                continue
            sources[r["source"]] = sources.get(r["source"], 0) + 1
        source_str = " ".join(f"{k}:{v}" for k, v in sorted(sources.items(), key=lambda x: -x[1])[:8])
        names = {0: "UP", 1: "DOWN", 2: "LEFT", 3: "RIGHT", 4: "WAIT", 5: "ABILITY"}
        act_str = ""
        wait_pct = 0.0
        if self.action_total:
            wait_pct = 100.0 * self.action_counts.get(self.WAIT_ACTION, 0) / self.action_total
            act_str = " ".join(
                f"{names.get(k, k)}:{100.0*v/self.action_total:.0f}%"
                for k, v in sorted(self.action_counts.items())
            )
        print(f"[BEHAVIOR] n={n} avg_dist={avg_dist:.1f} stuck={stuck}({100*stuck//max(n,1)}%) causes[{cause_str}] actions[{act_str}]")
        print(f"[MECHANIC] {source_str}")
        self.logger.record("behavior/avg_distance", avg_dist)
        self.logger.record("behavior/stuck_rate", stuck / n)
        self.logger.record("behavior/wait_pct", wait_pct)
        self.records = []
        self.action_counts = {}
        self.action_total = 0


TERMINAL_KEY_WIDTH = 64


def widen_terminal_logger(logger) -> None:
    for fmt in getattr(logger, "output_formats", []):
        if isinstance(fmt, HumanOutputFormat):
            fmt.max_length = TERMINAL_KEY_WIDTH


class MorteEvitavelCallback(BaseCallback):
    def __init__(self, n_stack: int, window_lives: int = 400):
        super().__init__()
        self.n_stack = n_stack
        self.lives = deque(maxlen=window_lives)
        self.prev_infos = []
        self.prev_grids = []
        self.open_lives = []

    def _on_training_start(self) -> None:
        widen_terminal_logger(self.logger)
        n = self.training_env.num_envs
        self.prev_infos = [None] * n
        self.prev_grids = [None] * n
        self.open_lives = [[] for _ in range(n)]

    def _on_step(self) -> bool:
        actions = self.locals.get("actions", [])
        new_obs = self.locals.get("new_obs")
        for i, (info, done) in enumerate(zip(self.locals.get("infos", []), self.locals.get("dones", []))):
            info = info if isinstance(info, dict) else {}
            ctx = self.prev_infos[i]
            if ctx is not None:
                act = int(actions[i][0]) if hasattr(actions[i], "__len__") else int(actions[i])
                self.open_lives[i].append(build_record(ctx, act, info, bool(done), self.prev_grids[i]))
            if done:
                if self.open_lives[i]:
                    self.lives.append(summarize_life(self.open_lives[i])[0])
                self.open_lives[i] = []
            self.prev_infos[i] = None if done else info
            self.prev_grids[i] = (None if done or new_obs is None
                                  else grid_for_decision(info, new_obs["obs"][i], self.n_stack))
        return True

    def _on_rollout_end(self) -> None:
        if not self.lives:
            return
        totals = Counter()
        for life_totals in self.lives:
            totals.update(life_totals)
        for name, value in metrics(totals).items():
            if value is not None:
                self.logger.record("treino/" + name, value)


def parse_args():
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--n_parallel", type=int, default=4, help="Instancias paralelas do jogo")
    p.add_argument("--env_path", type=str, default=RUNNER_EXE,
                   help="binario do jogo: o do editor (padrao, roda o projeto vivo) ou um exportado (Windows Treino)")
    p.add_argument("--viz", action="store_true", help="Mostrar janelas do jogo (render)")
    p.add_argument("--port", type=int, default=godot_env.GodotEnv.DEFAULT_PORT,
                   help="Porta do 1o ambiente (os outros usam as seguintes). Outra porta deixa um teste rodar junto de um treino")
    p.add_argument("--speedup", type=int, default=16, help="Acelera a fisica (1=tempo real). Inferencia visual: passe --speedup 1")
    p.add_argument("--timesteps", type=int, default=5_000_000, help="Teto de steps (parada real eh por tempo)")
    p.add_argument("--max_minutes", type=float, default=60.0, help="Para o treino apos N minutos (0=sem limite)")
    p.add_argument("--n_steps", type=int, default=512, help="Steps por env por update")
    p.add_argument("--batch_size", type=int, default=64)
    p.add_argument("--learning_rate", type=float, default=3e-4)
    p.add_argument("--ent_coef", type=float, default=0.05)
    p.add_argument("--ent_coef_final", type=float, default=0.001,
                   help="ent_coef decai linearmente de --ent_coef ate este valor (para nao decair, passe o mesmo valor de --ent_coef)")
    p.add_argument("--ent_coef_decay_steps", type=int, default=200_000,
                   help="Steps DESTE run para completar o decaimento (depois segura no final)")
    p.add_argument("--clip_range", type=float, default=0.2)
    p.add_argument("--n_stack", type=int, default=4, help="Frame stacking (1 desativa)")
    p.add_argument("--experiment_dir", type=str, default=str(caminhos.CURVAS_TREINO))
    p.add_argument("--experiment_name", type=str, default="base3")
    p.add_argument("--resume", type=str, default=None, help="Caminho .zip para retomar")
    p.add_argument("--save_model_path", type=str, default=str(caminhos.MODELOS / "_rascunho" / "ultima_rodada"),
                   help="Destino do .zip. Default vai para _rascunho (nao sobrescreve linhagem); passe explicito ao promover um modelo")
    p.add_argument("--onnx_export_path", type=str, default=str(caminhos.MODELOS / "_rascunho" / "ultima_rodada.onnx"))
    p.add_argument("--checkpoint_freq", type=int, default=20_000, help="Salva checkpoint a cada N steps (0 desativa)")
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--inference", action="store_true", help="Roda o modelo treinado (predict) com render, sem treinar")
    p.add_argument("--argmax", action="store_true",
                   help="Inferencia em argmax (deterministic=True). NAO representa o comportamento medido: "
                        "em argmax o agente trava e a morte por trauma sobe de 3%% para 14%%. Default = amostrada, "
                        "igual ao gravar_registro.py/diagnose_wait.py")
    p.add_argument("--model_path", type=str, default=None,
                   help="Modelo .zip para --inference (obrigatorio com --inference)")
    return p.parse_args()


def main():
    args = parse_args()

    assert os.path.exists(args.env_path), f"Godot nao encontrado: {args.env_path}"
    if _is_editor_binary(args.env_path):
        assert os.path.exists(os.path.join(PROJECT_PATH, "project.godot")), f"Projeto invalido: {PROJECT_PATH}"

    os.makedirs(caminhos.MODELOS, exist_ok=True)

    env = StableBaselinesGodotEnv(
        env_path=args.env_path,
        show_window=args.viz,
        seed=args.seed,
        n_parallel=args.n_parallel,
        speedup=args.speedup,
        port=args.port,
    )
    if args.n_stack > 1:
        env = VecFrameStack(env, n_stack=args.n_stack)
    env = VecMonitor(MascaraHabilidade(env))

    print("[Debug] Observation space:", env.observation_space)
    print("[Debug] Action space     :", env.action_space)
    print("[Debug] num_envs         :", env.num_envs)

    if args.inference:
        assert args.model_path, "--model_path e obrigatorio com --inference"
        model_path = args.model_path
        if not os.path.exists(model_path) and os.path.exists(model_path + ".zip"):
            model_path = model_path + ".zip"
        assert os.path.exists(model_path), f"Modelo nao encontrado: {args.model_path}"
        print(f"[INFER] Carregando modelo: {os.path.abspath(model_path)}")
        print(f"[INFER] politica: {'ARGMAX (distorce: trava mais e morre mais de trauma)' if args.argmax else 'amostrada (igual as metricas)'}")
        model = carregar_modelo(model_path)
        obs = env.reset()
        try:
            for _ in range(args.timesteps):
                action, _ = prever(model, obs, deterministic=args.argmax)
                obs, _reward, _done, _info = env.step(action)
        except (KeyboardInterrupt, ConnectionError, ConnectionResetError) as e:
            print(f"[INFER] Encerrado ({type(e).__name__}).")
        finally:
            try:
                env.close()
            except Exception:
                pass
        return

    resume_path = args.resume
    if resume_path and not os.path.exists(resume_path) and os.path.exists(resume_path + ".zip"):
        resume_path = resume_path + ".zip"
    resuming = bool(resume_path and os.path.exists(resume_path))

    if resuming:
        print(f"[TRAIN] Retomando treino de: {os.path.abspath(resume_path)}")
        model = MaskablePPO.load(
            resume_path,
            env=env,
            tensorboard_log=args.experiment_dir,
            custom_objects={
                "n_steps":       args.n_steps,
                "batch_size":    args.batch_size,
                "learning_rate": args.learning_rate,
                "ent_coef":      args.ent_coef,
                "clip_range":    args.clip_range,
            },
        )
    else:
        if args.resume:
            print(f"[TRAIN] AVISO: --resume '{args.resume}' nao encontrado. Comecando do ZERO.")
        model = MaskablePPO(
            "MultiInputPolicy",
            env,
            verbose=2,
            n_steps=args.n_steps,
            batch_size=args.batch_size,
            learning_rate=args.learning_rate,
            ent_coef=args.ent_coef,
            clip_range=args.clip_range,
            tensorboard_log=args.experiment_dir,
        )

    callbacks = [WallClockStop(args.max_minutes), CoinLogCallback(), BehaviorLogCallback(),
                 MorteEvitavelCallback(args.n_stack)]
    if args.ent_coef_final is not None:
        callbacks.append(EntCoefDecay(args.ent_coef, args.ent_coef_final, args.ent_coef_decay_steps))
        print(f"[TRAIN] ent_coef decai {args.ent_coef} -> {args.ent_coef_final} em {args.ent_coef_decay_steps} steps")
    if args.checkpoint_freq > 0:
        callbacks.append(CheckpointCallback(
            save_freq=max(args.checkpoint_freq // env.num_envs, 1),
            save_path=str(pathlib.Path(args.save_model_path).parent / "checkpoints" / args.experiment_name),
            name_prefix=args.experiment_name,
        ))

    try:
        model.learn(
            total_timesteps=args.timesteps,
            tb_log_name=args.experiment_name,
            callback=callbacks,
            reset_num_timesteps=(not resuming),
        )
    except (KeyboardInterrupt, ConnectionError, ConnectionResetError) as e:
        print(f"[TRAIN] Interrompido ({type(e).__name__}). Salvando o que tiver...")
    finally:
        if args.save_model_path:
            zp = pathlib.Path(args.save_model_path).with_suffix(".zip")
            model.save(zp)
            print(f"[TRAIN] Modelo salvo em: {os.path.abspath(zp)}")
        if args.onnx_export_path:
            op = pathlib.Path(args.onnx_export_path).with_suffix(".onnx")
            try:
                export_model_as_onnx(model, str(op))
                print(f"[TRAIN] ONNX exportado em: {os.path.abspath(op)}")
            except Exception as e:
                print(f"[TRAIN] Falha ao exportar ONNX: {e}")
        try:
            env.close()
        except Exception:
            pass


if __name__ == "__main__":
    main()
