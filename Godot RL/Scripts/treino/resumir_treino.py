import argparse
import json
import re
import subprocess
import time
from pathlib import Path

from Scripts import caminhos

from tensorboard.backend.event_processing.event_accumulator import EventAccumulator

KINDS = [
    ("spike", "spike"),
    ("plataforma", "plataforma"),
    ("buraco", "buraco"),
    ("inimigo", "inimigo"),
    ("trauma", "trauma"),
    ("esqueleto", "esqueleto"),
    ("serra", "serra"),
    ("projetil", "projétil"),
    ("spinner_pusher", "spinner/pusher"),
    ("entrada_fechada", "entrada fechada"),
]
HYPOTHESIS = {"spike", "plataforma"}
TITLE = "candidato 2"
TOTAL = "treino/morte_evitavel/por_100_secoes"
SECTIONS = "treino/contagem/secoes"
SECTIONS_PER_LIFE = "treino/vida/secoes_por_vida"
CLOSED_EXIT = "treino/plataforma/pisou_saida_fechada_pct_entradas"


def fmt(value, digits: int = 1) -> str:
    return "—" if value is None else f"{value:.{digits}f}".replace(".", ",")


def arrow(now, before, sections_now, sections_before) -> str:
    if now is None or before is None or not sections_now or not sections_before:
        return ""
    count_now = now * sections_now / 100
    count_before = before * sections_before / 100
    band = 2 * 100 * ((count_now / sections_now ** 2) + (count_before / sections_before ** 2)) ** 0.5
    if abs(now - before) <= band:
        return "="
    return "↓" if now < before else "↑"


class Run:
    def __init__(self, exp: str):
        folders = [p for p in Path(caminhos.CURVAS_TREINO).glob(exp + "_*") if not p.name.endswith("_checkpoints")]
        self.folder = max(folders, key=lambda p: p.stat().st_mtime)
        self.events = EventAccumulator(str(self.folder), size_guidance={"scalars": 0})
        self.events.Reload()
        total = self.series(TOTAL)
        self.now = total[-1]
        self.start = total[0]
        self.t30 = self.now.wall_time - 1800
        self.t2h = self.now.wall_time - 7200
        self.best = min(total, key=lambda p: p.value)

    def series(self, tag: str) -> list:
        try:
            return self.events.Scalars(tag)
        except KeyError:
            return []

    def at(self, tag: str, when=None):
        points = self.series(tag)
        if not points:
            return None
        if when is None:
            return points[-1].value
        chosen = [p for p in points if p.wall_time <= when]
        return chosen[-1].value if chosen else None

    def first(self, tag: str):
        points = self.series(tag)
        return points[0].value if points else None

    def steps_per_second(self):
        total = self.series(TOTAL)
        before = [p for p in total if p.wall_time <= self.t30]
        if not before:
            return None
        return (self.now.step - before[-1].step) / max(self.now.wall_time - before[-1].wall_time, 1)


def reference(path: str):
    seeds = json.loads(Path(path).read_text(encoding="utf-8"))["por_semente"]

    def text(key: str) -> str:
        values = [seeds[s].get(key) for s in sorted(seeds)]
        return " / ".join(fmt(v) for v in values if v is not None) or "—"

    return text


def header(run: Run, budget_h: float) -> str:
    hours = (run.now.wall_time - run.start.wall_time) / 3600
    stamp = time.strftime("%d/%m %H:%M", time.localtime(run.now.wall_time))
    steps = f"{run.now.step:,}".replace(",", ".")
    return (f"**Treino do {TITLE}** — {stamp} · {steps} passos · {fmt(hours)} h de {fmt(budget_h, 0)} h · "
            f"{fmt(run.steps_per_second(), 0)} passos/s na última meia hora")


def alarms(run: Run, exp: str) -> tuple:
    found = []
    kl = run.at("train/approx_kl")
    if kl is not None and kl > 0.05:
        found.append(f"approx_kl {fmt(kl, 3)} (> 0,05: passo de política grande demais)")
    variance = run.at("train/explained_variance")
    if variance is not None and variance < 0.2:
        found.append(f"explained_variance {fmt(variance, 2)} (< 0,2: o crítico não acompanha)")
    wait = run.at("behavior/wait_pct")
    if wait is not None and wait < 2.0:
        found.append(f"WAIT em {fmt(wait)}% das ações (< 2%: a ação de esperar está sumindo)")
    no_charge = run.at("treino/acoes/ability_sem_carga_pct_decisoes")
    if no_charge:
        found.append(f"habilidade sem carga em {fmt(no_charge)}% das decisões (a máscara deveria dar 0)")
    stale_h = (run.now.wall_time - run.best.wall_time) / 3600
    if stale_h >= 6:
        found.append(f"total sem melhorar há {fmt(stale_h)} h (regra de parada: 24 h)")
    day = time.strftime("%Y-%m-%d", time.localtime(run.start.wall_time))
    log = Path(caminhos.TREINO) / f"treinar_{day}_{exp}.log"
    tracebacks = log.read_text(encoding="utf-8", errors="ignore").count("Traceback") if log.exists() else 0
    if tracebacks:
        found.append(f"{tracebacks} Traceback no log de treino")
    listing = subprocess.run(["tasklist", "/FI", "IMAGENAME eq ReplayDungeon_Treino.exe"], capture_output=True)
    games = listing.stdout.decode(errors="ignore").count("ReplayDungeon_Treino.exe")
    if games != 4:
        found.append(f"{games} jogos de treino rodando (esperado 4)")
    return found, games, kl, variance, wait, stale_h


def lean(run: Run, exp: str, budget_h: float) -> None:
    s_now, s_30 = run.at(SECTIONS), run.at(SECTIONS, run.t30)
    print(header(run, budget_h))
    parts = []
    tracked = [("total", TOTAL)] + [(f"{h} ★", f"treino/morte_evitavel/{h}_por_100_secoes") for h in sorted(HYPOTHESIS)]
    for name, tag in tracked:
        now, before = run.at(tag), run.at(tag, run.t30)
        parts.append(f"{name} {fmt(now)} {arrow(now, before, s_now, s_30)} (há 30 min {fmt(before)})")
    if "plataforma" in HYPOTHESIS:
        parts.append(f"saída fechada ★ {fmt(run.at(CLOSED_EXIT))}% ({fmt(run.at(CLOSED_EXIT, run.t30))}%)")
    parts.append(f"seções por vida {fmt(run.at(SECTIONS_PER_LIFE), 2)} ({fmt(run.at(SECTIONS_PER_LIFE, run.t30), 2)})")
    print("Morte evitável por 100 seções: " + " · ".join(parts))
    found = alarms(run, exp)[0]
    print("Alarmes: " + ("; ".join(found) if found else "nenhum"))


def complete(run: Run, exp: str, budget_h: float, ref_path: str) -> None:
    ref = reference(ref_path)
    ref_name = json.loads(Path(ref_path).read_text(encoding="utf-8")).get("modelo", ref_path)
    s_now, s_30 = run.at(SECTIONS), run.at(SECTIONS, run.t30)
    print(header(run, budget_h))
    print()
    print(f"Janela: últimas {int(run.at('treino/contagem/vidas') or 0)} vidas = {int(s_now or 0)} seções, "
          f"{int(run.at('treino/contagem/mortes') or 0)} mortes "
          f"(cobertura {fmt(run.at('treino/morte_evitavel/cobertura_pct_mortes'), 0)}%). "
          "↓/↑ = mudou mais que o ruído de contagem das duas janelas (±2σ de Poisson); = dentro do ruído.")
    print()
    print(f"| morte evitável por 100 seções | agora | há 30 min | há 2 h | início do bloco | {ref_name} (congelado, só referência) |")
    print("|---|---|---|---|---|---|")
    rows = [("**total**", "por_100_secoes")] + [(label, key + "_por_100_secoes") for key, label in KINDS]
    for label, key in rows:
        tag = "treino/morte_evitavel/" + key
        now, before, older = run.at(tag), run.at(tag, run.t30), run.at(tag, run.t2h)
        mark = " ★" if any(key.startswith(h) for h in HYPOTHESIS) else ""
        print(f"| {label}{mark} | {fmt(now)} {arrow(now, before, s_now, s_30)} | {fmt(before)} | {fmt(older)} | "
              f"{fmt(run.first(tag))} | {ref('morte_evitavel/' + key)} |")
    print(f"| seções por vida | {fmt(run.at(SECTIONS_PER_LIFE), 2)} | {fmt(run.at(SECTIONS_PER_LIFE, run.t30), 2)} | "
          f"{fmt(run.at(SECTIONS_PER_LIFE, run.t2h), 2)} | {fmt(run.first(SECTIONS_PER_LIFE), 2)} | "
          f"{ref('vida/secoes_por_vida')} |")
    closed_mark = " ★" if "plataforma" in HYPOTHESIS else ""
    print(f"| pisou na plataforma com a saída fechada (% das entradas){closed_mark} | {fmt(run.at(CLOSED_EXIT))} | "
          f"{fmt(run.at(CLOSED_EXIT, run.t30))} | {fmt(run.at(CLOSED_EXIT, run.t2h))} | {fmt(run.first(CLOSED_EXIT))} | "
          f"{ref('plataforma/pisou_saida_fechada_pct_entradas')} |")
    print()
    found, games, kl, variance, wait, stale_h = alarms(run, exp)
    checkpoints = sorted(Path(caminhos.MODELOS).glob(f"*/checkpoints/{exp}/*_steps.zip"),
                         key=lambda p: int(re.search(r"_(\d+)_steps", p.name).group(1)))
    last = re.search(r"_(\d+)_steps", checkpoints[-1].name).group(1) if checkpoints else "—"
    print(f"Saúde: entropia {fmt(run.at('train/entropy_loss'), 2)} · ent_coef {fmt(run.at('train/ent_coef_current'), 3)} · "
          f"approx_kl {fmt(kl, 3)} · explained_variance {fmt(variance, 2)} · WAIT {fmt(wait)}% · "
          f"parado {fmt(run.at('treino/acoes/parado_pct_decisoes'))}% · {games} jogos · "
          f"último checkpoint {last} passos · melhor total há {fmt(stale_h)} h")
    print("Alarmes: " + ("; ".join(found) if found else "nenhum"))


def main() -> None:
    parser = argparse.ArgumentParser(description="Painel do treino em andamento, lido do TensorBoard (familia treino/).")
    parser.add_argument("--exp", required=True)
    parser.add_argument("--ref", required=True)
    parser.add_argument("--orcamento_h", type=float, default=96.0)
    parser.add_argument("--completo", action="store_true")
    parser.add_argument("--hipotese", nargs="+", default=sorted(HYPOTHESIS))
    parser.add_argument("--titulo", default=TITLE)
    args = parser.parse_args()
    globals()["HYPOTHESIS"] = set(args.hipotese)
    globals()["TITLE"] = args.titulo
    run = Run(args.exp)
    if args.completo:
        complete(run, args.exp, args.orcamento_h, args.ref)
    else:
        lean(run, args.exp, args.orcamento_h)


if __name__ == "__main__":
    main()
