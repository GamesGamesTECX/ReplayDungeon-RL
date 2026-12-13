import os
import re

from Scripts import caminhos

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch, Rectangle

from Scripts.metricas.calculo.aplicar_regua import (ABILITY, ACTIONS, DOWN, GRID_H, GRID_SIZE, GRID_W, LEFT, RIGHT, SELF_RC, TYPES,
                            UP, cell_kind, platform_entries, telegrafo_avisou)

KIND_STYLE = {
    "CHAO": ("#d9d9d9", "", "chao"),
    "PLATAFORMA": ("#c8a165", "P", "plataforma intacta"),
    "PLAT_CAINDO": ("#f28e2b", "C", "plataforma caindo"),
    "GAP": ("#1a1a1a", "", "buraco"),
    "LETHAL": ("#d62728", "X", "letal"),
    "SPIKE_CIMA": ("#8b0000", "S", "spike levantado"),
    "SPIKE_BAIXO": ("#f4a6b7", "s", "spike abaixado"),
    "SPIKE_SOBE": ("#e377c2", "s↑", "spike abaixado, o telegrafo diz que vai subir"),
    "AVISO": ("#ffd92f", "!", "aviso"),
    "SHOOTER": ("#9467bd", "T", "canhao"),
    "WEB": ("#aec7e8", "W", "teia"),
    "DESATIVADA": ("#a8e6a1", "D", "armadilha desativada pela habilidade"),
    "BAU": ("#8c564b", "B", "bau"),
    "GOLEM": ("#7f7f3f", "G", "golem"),
    "MOEDA": ("#ffbf00", "$", "moeda"),
}
DARK = {"GAP", "LETHAL", "SPIKE_CIMA", "BAU", "GOLEM"}
TIMED = {"SPIKE_BAIXO", "SPIKE_SOBE", "SPIKE_CIMA", "PLAT_CAINDO", "AVISO"}
VALS_INDEX = {"self": 0, "front": 1, "front2": 2, "left": 3, "right": 4, "back": 5}
CROSS = {"front2": (0, 1), "front": (1, 1), "left": (2, 0), "self": (2, 1), "right": (2, 2), "back": (3, 1)}
CENTER_OFFSET = {"front2": (-2, 0), "front": (-1, 0), "left": (0, -1), "self": (0, 0), "right": (0, 1), "back": (1, 0)}
ARROW = {UP: (0, -1), DOWN: (0, 1), LEFT: (-1, 0), RIGHT: (1, 0)}
N_NAO_EVITAVEL = 5
PANELS = 5
WEB_VALUE = -0.3
NAO_EVITAVEL_DIR = "regua_diz_nao_evitavel"
EXIT_LABEL = {"frente_lado_espera": "tinha_saida_sem_recuar", "so_recuar": "so_saia_recuando", "nenhuma": "sem_saida",
              None: "sem_saida"}


def _display_kind(kind: str, value) -> str:
    if kind == "SPIKE_BAIXO" and value is not None and telegrafo_avisou(value):
        return "SPIKE_SOBE"
    if kind == "WEB" and value is not None and abs(value - WEB_VALUE) > 0.005:
        return "DESATIVADA"
    return kind


def _cell(ax, row: int, col: int, kind: str, letter_size: float, is_self: bool, value=None) -> None:
    color, letter, _name = KIND_STYLE.get(kind, ("#ffffff", "?", kind))
    ax.add_patch(Rectangle((col, row), 1, 1, facecolor=color, edgecolor="#555555", linewidth=0.5))
    if is_self:
        ax.add_patch(Rectangle((col + 0.06, row + 0.06), 0.88, 0.88, fill=False, edgecolor="#0057b7", linewidth=2.2))
    text_color = "white" if kind in DARK else "black"
    if letter:
        ax.text(col + 0.5, row + 0.45, letter, ha="center", va="center", fontsize=letter_size,
                color=text_color, fontweight="bold")
    if value is not None and kind in TIMED:
        ax.text(col + 0.5, row + 0.8, f"{value:+.2f}", ha="center", va="center", fontsize=letter_size * 0.6,
                color=text_color)


def _panel(ax, record: dict, label: str) -> set:
    kinds_seen = set()
    grid = record.get("grid")
    if grid and len(grid) >= GRID_SIZE:
        center = {(SELF_RC[0] + dr, SELF_RC[1] + dc): record[key] for key, (dr, dc) in CENTER_OFFSET.items()}
        for index in range(GRID_SIZE):
            row, col = divmod(index, GRID_W)
            kind = _display_kind(center.get((row, col), cell_kind(grid[index], -1.0)), grid[index])
            kinds_seen.add(kind)
            _cell(ax, row, col, kind, 7, (row, col) == SELF_RC, grid[index] if (row, col) in center else None)
        self_row, self_col = SELF_RC
        width, height = GRID_W, GRID_H
    else:
        vals = record.get("vals") or []
        for key, (row, col) in CROSS.items():
            value = vals[VALS_INDEX[key]] if len(vals) > VALS_INDEX[key] else None
            kind = _display_kind(record[key], value)
            kinds_seen.add(kind)
            _cell(ax, row, col, kind, 11, key == "self", value)
        self_row, self_col = CROSS["self"]
        width, height = 3, 4
    action = record["action"]
    if action in ARROW:
        dx, dy = ARROW[action]
        ax.annotate("", xy=(self_col + 0.5 + 0.9 * dx, self_row + 0.5 + 0.9 * dy),
                    xytext=(self_col + 0.5, self_row + 0.5),
                    arrowprops={"arrowstyle": "-|>", "color": "#0057b7", "lw": 2.5})
    else:
        ax.text(self_col + 0.5, self_row + 0.82, "esperou" if action != ABILITY else "habilidade",
                ha="center", va="center", fontsize=7, color="#0057b7", fontweight="bold")
    ax.set_xlim(0, width)
    ax.set_ylim(height, 0)
    ax.set_aspect("equal")
    ax.axis("off")
    charge = record.get("ability_charge", 0.0)
    extra = " (sem carga)" if action == ABILITY and charge < 1.0 - 1e-6 else ""
    ax.set_title(f"{label}\n{ACTIONS[action]}{extra}\ncarga {charge:.2f} · trauma {record.get('trauma', 0.0):.2f}",
                 fontsize=8)
    return kinds_seen


def _draw(records: list, labels: list, title: str, path: str) -> None:
    has_grid = any(r.get("grid") for r in records)
    fig, axes = plt.subplots(1, len(records), figsize=((2.4 if has_grid else 2.2) * len(records), 6.2 if has_grid else 4.4))
    if len(records) == 1:
        axes = [axes]
    kinds = set()
    for ax, record, label in zip(axes, records, labels):
        kinds |= _panel(ax, record, label)
    handles = [Patch(facecolor=KIND_STYLE[k][0], edgecolor="#555555",
                     label=(f"{KIND_STYLE[k][1]} " if KIND_STYLE[k][1] else "") + KIND_STYLE[k][2])
               for k in KIND_STYLE if k in kinds]
    handles.append(Patch(facecolor="white", edgecolor="#0057b7", linewidth=2, label="o agente"))
    fig.legend(handles=handles, loc="lower center", ncol=min(len(handles), 7), fontsize=7, frameon=False)
    fig.suptitle(title, fontsize=9)
    fig.tight_layout(rect=(0, 0.08, 1, 0.92))
    fig.savefig(path, dpi=110)
    plt.close(fig)


def _slug(text: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]+", "-", text).strip("-") or "secao"


def _clear_pngs(folder: str) -> None:
    if not os.path.isdir(folder):
        return
    for root, _dirs, files in os.walk(folder):
        for name in files:
            if name.endswith(".png"):
                os.remove(os.path.join(root, name))


def _death_panels(life_length: int, judged: int) -> list:
    last = life_length - 1
    target = last + judged
    if target >= last - (PANELS - 1):
        return list(range(max(0, last - PANELS + 1), last + 1))
    return list(range(target, target + PANELS - 1)) + [last]


def _death_title(case: dict, model_name: str) -> str:
    death = case["death"]
    return (f"{model_name} · a regua diz {'EVITAVEL' if death['evitavel'] else 'NAO evitavel'} · tipo {death['tipo']} · "
            f"saida: {EXIT_LABEL[death['coluna']].replace('_', ' ')} · fonte {death['source']}\n"
            f"secao {case['life'][-1]['map']} · semente {case['seed']} · ambiente {case['env']}")


def draw_album(cases: list, model_name: str, per_type: int, rng) -> str:
    base = os.path.join(caminhos.ALBUM, model_name)
    _clear_pngs(base)
    for tipo in TYPES:
        same_type = [c for c in cases if c["death"] and c["death"]["tipo"] == tipo]
        for subfolder, pool, amount in ((tipo, [c for c in same_type if c["death"]["evitavel"]], per_type),
                                        (os.path.join(tipo, NAO_EVITAVEL_DIR),
                                         [c for c in same_type if not c["death"]["evitavel"]], N_NAO_EVITAVEL)):
            folder = os.path.join(base, subfolder)
            os.makedirs(folder, exist_ok=True)
            for n, case in enumerate(rng.sample(pool, min(amount, len(pool))), start=1):
                life = case["life"]
                judged = case["death"].get("julgada", 0)
                indices = _death_panels(len(life), judged)
                last = len(life) - 1
                labels = [f"decisao {i - last}" + (" (fatal)" if i == last else "")
                          + (" (julgada)" if judged and i - last == judged else "") for i in indices]
                records = [life[i] for i in indices]
                name = f"{n:02d}_{EXIT_LABEL[case['death']['coluna']]}_{_slug(records[-1]['map'])}_s{case['seed']}.png"
                _draw(records, labels, _death_title(case, model_name), os.path.join(folder, name))

    closed = [(c, index) for c in cases for index, exit_open in platform_entries(c["life"]) if exit_open is False]
    if closed:
        folder = os.path.join(base, "pisou_saida_fechada")
        os.makedirs(folder, exist_ok=True)
        for n, (case, index) in enumerate(rng.sample(closed, min(per_type, len(closed))), start=1):
            records = case["life"][index:index + PANELS]
            labels = ["entrou"] + [f"+{i}" for i in range(1, len(records))]
            title = (f"{model_name} · pisou na plataforma com a saida fechada\n"
                     f"secao {records[0]['map']} · semente {case['seed']} · ambiente {case['env']}")
            name = f"{n:02d}_{_slug(records[0]['map'])}_s{case['seed']}.png"
            _draw(records, labels, title, os.path.join(folder, name))
    return base
