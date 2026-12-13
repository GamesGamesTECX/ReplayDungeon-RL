import argparse
import json
import os
import random

from Scripts import caminhos

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import patheffects
from matplotlib.patches import Patch, Rectangle

from Scripts.metricas.calculo import aplicar_regua as me
from Scripts.album.desenhar_album_grade import NAO_EVITAVEL_DIR, KIND_STYLE, _display_kind, _slug

PANELS = 5
CHANNELS = ("entrar", "mata", "tempo", "ganho")
ACTION_SHORT = {me.UP: "frente", me.DOWN: "tras", me.LEFT: "esq", me.RIGHT: "dir", me.WAIT: "espera", me.ABILITY: "hab"}
ARROW = {me.UP: (0, -1), me.DOWN: (0, 1), me.LEFT: (-1, 0), me.RIGHT: (1, 0)}
ENTER_STYLE = {1.0: ("#d9d9d9", ""), 0.5: ("#c8a165", "P"), 0.0: ("#1a1a1a", ""), -0.5: ("#7f7f3f", "G"),
               -1.0: ("#666666", "#")}
KILL_STYLE = {0.0: ("#f7f7f7", ""), 0.5: ("#ff66ff", "½"), 1.0: ("#d62728", "X")}
LEGEND = [
    ("#d9d9d9", "entrar: chao"), ("#c8a165", "entrar: plataforma que desaba"), ("#1a1a1a", "entrar: buraco (0)"),
    ("#7f7f3f", "entrar: golem que se mexe"), ("#666666", "entrar: nao entra"),
    ("#f7f7f7", "mata: nunca (0)"), ("#ff66ff", "mata: perigo aparece ali (0,5)"), ("#d62728", "mata: agora ou na proxima decisao"),
    ("#8b0000", "tempo: muda agora"), ("#ffffff", "tempo: 5+ decisoes ou nunca"),
    ("#ffbf00", "ganho: moeda/bau"), ("#9467bd", "ganho: teia"),
    ("#a8e6a1", "um numero: D = armadilha desativada pela habilidade"),
]


def _nearest(style: dict, value: float):
    return style[min(style, key=lambda k: abs(k - value))]


def _tempo_color(value: float) -> str:
    if value >= 0.999:
        return "#ffffff"
    shade = max(0.0, min(1.0, value))
    red = int(139 + (253 - 139) * shade)
    green = int(0 + (219 - 0) * shade)
    blue = int(0 + (199 - 0) * shade)
    return f"#{red:02x}{green:02x}{blue:02x}"


def _cell_style(channel: str, value: float):
    if channel == "entrar":
        return _nearest(ENTER_STYLE, value)
    if channel == "mata":
        return _nearest(KILL_STYLE, value)
    if channel == "tempo":
        return _tempo_color(value), (f"{value * 5:.1f}" if value < 0.999 else "")
    if value > 0.5:
        return "#ffbf00", "$"
    if value < -0.5:
        return "#9467bd", "W"
    return "#f7f7f7", ""


def _draw_grid(ax, values, styler, record: dict) -> None:
    for index in range(me.GRID_SIZE):
        row, col = divmod(index, me.GRID_W)
        color, letter = styler(values[index])
        ax.add_patch(Rectangle((col, row), 1, 1, facecolor=color, edgecolor="#888888", linewidth=0.4))
        if letter:
            dark = color in ("#1a1a1a", "#666666", "#d62728", "#8b0000", "#7f7f3f") or color.startswith("#8")
            ax.text(col + 0.5, row + 0.5, letter, ha="center", va="center", fontsize=5.5 if len(letter) <= 1 else 3.6,
                    color="white" if dark else "black", fontweight="bold")
    self_row, self_col = me.SELF_RC
    ax.add_patch(Rectangle((self_col + 0.06, self_row + 0.06), 0.88, 0.88, fill=False, edgecolor="#0057b7",
                           linewidth=1.8))
    action = record["action"]
    if action in ARROW:
        dx, dy = ARROW[action]
        ax.add_patch(Rectangle((self_col + dx + 0.1, self_row + dy + 0.1), 0.8, 0.8, fill=False, edgecolor="#0057b7",
                               linewidth=1.0, linestyle=(0, (2, 1.2))))
        arrow = ax.annotate("", xy=(self_col + 0.5 + dx, self_row + 0.5 + dy), xytext=(self_col + 0.5, self_row + 0.5),
                            arrowprops={"arrowstyle": "-|>,head_length=0.5,head_width=0.25", "color": "#0057b7",
                                        "lw": 1.1, "mutation_scale": 6, "shrinkA": 0, "shrinkB": 2})
        arrow.arrow_patch.set_path_effects([patheffects.Stroke(linewidth=2.6, foreground="white"), patheffects.Normal()])
    ax.set_xlim(0, me.GRID_W)
    ax.set_ylim(me.GRID_H, 0)
    ax.set_aspect("equal")
    ax.axis("off")


def _one_number_styler(value: float):
    color, letter, _name = KIND_STYLE.get(_display_kind(me.cell_kind(value, -1.0), value), ("#ffffff", "?", ""))
    return color, letter


def _probs_text(record: dict) -> str:
    probs = record.get("probs")
    if not probs:
        return me.ACTIONS[record["action"]]
    ranked = sorted(range(len(probs)), key=lambda a: -probs[a])
    parts = [f"{'>' if a == record['action'] else ''}{ACTION_SHORT[a]} {100 * probs[a]:.0f}%" for a in ranked[:3]]
    return "  ".join(parts)


def draw_case(case: dict, title: str, path: str) -> None:
    life = case["life"]
    records = [r for r in life[-PANELS:]]
    last = len(life) - 1
    first = last - len(records) + 1
    fig, axes = plt.subplots(1 + len(CHANNELS), len(records), figsize=(2.1 * len(records), 4.0 * (1 + len(CHANNELS)) / 1.55))
    if len(records) == 1:
        axes = [[a] for a in axes]
    for col, record in enumerate(records):
        decision = first + col - last
        grid = record.get("grid") or [0.0] * me.GRID_SIZE
        _draw_grid(axes[0][col], grid, _one_number_styler, record)
        axes[0][col].set_title(f"decisao {decision}{' (fatal)' if decision == 0 else ''}\n"
                               f"{_probs_text(record)}\num numero (candidato 1)", fontsize=7)
        channels = record.get("canais") or [0.0] * (4 * me.GRID_SIZE)
        for c, name in enumerate(CHANNELS):
            block = channels[c * me.GRID_SIZE:(c + 1) * me.GRID_SIZE]
            _draw_grid(axes[1 + c][col], block, lambda v, n=name: _cell_style(n, v), record)
            axes[1 + c][col].set_title(f"canal {name}", fontsize=7)
    handles = [Patch(facecolor=color, edgecolor="#555555", label=label) for color, label in LEGEND]
    fig.legend(handles=handles, loc="lower center", ncol=4, fontsize=6.5, frameon=False)
    fig.suptitle(title, fontsize=9)
    fig.tight_layout(rect=(0, 0.06, 1, 0.95))
    fig.savefig(path, dpi=130)
    plt.close(fig)


def main() -> int:
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--raw", required=True)
    p.add_argument("--modelo", required=True)
    p.add_argument("--n", type=int, default=10, help="casos por tipo, em cada lado (evitavel / nao evitavel)")
    p.add_argument("--tipos", nargs="+", default=["buraco", "inimigo"])
    args = p.parse_args()

    with open(args.raw, encoding="utf-8") as f:
        trajectories = json.load(f)
    cases = []
    for env_index, trajectory in enumerate(trajectories):
        for life in me.split_lives(trajectory):
            death = me.classify_death(life)
            if death is not None and all("canais" in r for r in life[-PANELS:]):
                cases.append({"life": life, "death": death, "env": env_index})
    rng = random.Random(0)
    base = os.path.join(caminhos.ALBUM, f"{args.modelo}_visao_c2")
    for tipo in args.tipos:
        for side, wanted in (("evitavel", True), (NAO_EVITAVEL_DIR, False)):
            pool = [c for c in cases if c["death"]["tipo"] == tipo and c["death"]["evitavel"] == wanted]
            folder = os.path.join(base, tipo, side)
            os.makedirs(folder, exist_ok=True)
            for n, case in enumerate(rng.sample(pool, min(args.n, len(pool))), start=1):
                death = case["death"]
                section = case["life"][-1]["map"]
                title = (f"{args.modelo} · visao do candidato 2 · morte por {tipo} · fonte {death['source']} · "
                         f"a regua diz {'EVITAVEL' if wanted else 'NAO evitavel'}\nsecao {section} · ambiente {case['env']}"
                         f" · em cima de cada decisao: as 3 acoes mais provaveis para a rede (> = a que saiu no sorteio)")
                draw_case(case, title, os.path.join(folder, f"{n:02d}_{_slug(section)}.png"))
    print(f"[ALBUM] {os.path.abspath(base)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
