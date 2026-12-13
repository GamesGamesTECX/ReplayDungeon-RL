import argparse
import re
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

from Scripts import caminhos

PROJECT = caminhos.JOGO
MAPS_TSCN = PROJECT / "environment" / "grid" / "maps" / "Maps.tscn"
MAPS_CATEGORIES = PROJECT / "environment" / "grid" / "maps" / "MapsCategories.gd"
MAIN_TSCN = PROJECT / "core" / "main" / "Main.tscn"
OUTPUT = PROJECT / "docs" / "sections_decoded.md"
AGENT_LOG = caminhos.MEDICAO_D2E203A / "gravar_registro_c3_d2e203a_manual_4sementes_2026-11-03.log"
ARCHIVED_OLD = "_archive/ReplayDungeon/docs/sections_decoded.2026-07-27.md"

GRIDMAP_RE = re.compile(r'\[node name="([^"]+)" type="GridMap"[^\]]*\](.*?)(?=\n\[node |\Z)', re.S)
CELLS_RE = re.compile(r'"cells": PackedInt32Array\(([^)]*)\)')
CATEGORY_RE = re.compile(r'"([^"]+)":\s*MapSection\.(\w+)')
CURRICULUM_RE = re.compile(r'^curriculum_sections = Array\[String\]\(\[(.*)\]\)', re.M)
AGENT_RE = re.compile(
    r'^(\S+)\s+([A-Z]+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+([\d.]+)%\s+(\d+)%\s+(\d+)%\s*$', re.M)
SECTION_NUMBER_RE = re.compile(r'Section_(\d+)$')

FLOOR_LAYER = 0
OBJECT_LAYER = 1
FLOOR_SYMBOLS = {1: ".", 0: "_", 10: "^", 3: "w", 4: "$", 21: "f", 22: "F", 9: "s", 23: "S", 8: ">", 11: "t"}
OBJECT_SYMBOLS = {2: "o", 18: "D", 19: "D", 6: "=", 7: "*", 12: "p", 13: "b", 14: "B", 15: "k", 16: "e", 17: "E",
                  20: "g"}
FLOOR_NAMES = {0: "plataforma que cai", 10: "espinho", 3: "teia", 4: "baú", 21: "lançador de bolas de fogo",
               22: "lançador de uma bola de fogo", 9: "lançador de gosma", 23: "lançador de uma gosma",
               8: "lançador de flecha", 11: "teletransporte"}
OBJECT_NAMES = {6: "serra", 7: "braço giratório", 12: "empurrador", 13: "morcego parado", 14: "morcego que circula",
                15: "esqueleto", 16: "esquentadinho na horizontal", 17: "esquentadinho que circula", 20: "golem"}
COIN = 2
PLAIN_FLOOR = 1
TREASURES = {18: "diamante", 19: "estrela"}
TENSION = {"RISK": "alta", "RUSH": "alta", "BIFURCATION": "média", "CHOICE": "baixa", "DELAY": "neutra",
           "TRANSITION": "alívio", "REWARD": "alívio"}
UNDER_COIN = {0: "sobre plataforma que cai", 10: "sobre espinho", 3: "sobre teia", None: "sobre buraco"}


def int16(value):
    value &= 0xFFFF
    return value - 0x10000 if value & 0x8000 else value


def decode_cells(packed):
    ints = [int(v) & 0xFFFFFFFF for v in packed.split(",") if v.strip()]
    return [(int16(ints[i]), int16(ints[i] >> 16), int16(ints[i + 1]), ints[i + 2] & 0xFFFF)
            for i in range(0, len(ints) - 2, 3)]


def read_sections():
    sections = {}
    for name, body in GRIDMAP_RE.findall(MAPS_TSCN.read_text(encoding="utf-8")):
        found = CELLS_RE.search(body)
        sections[name] = decode_cells(found.group(1)) if found else []
    return sections


def read_curriculum():
    found = CURRICULUM_RE.search(MAIN_TSCN.read_text(encoding="utf-8"))
    return re.findall(r'"([^"]+)"', found.group(1)) if found else []


def read_agent(path):
    if not path.exists():
        return {}
    rows = {}
    for match in AGENT_RE.finditer(path.read_text(encoding="utf-8")):
        name, _, _, resolved, exits, deaths, _, rate, low, high = match.groups()
        rows[name] = {"resolved": int(resolved), "exits": int(exits), "deaths": int(deaths), "rate": float(rate),
                      "low": int(low), "high": int(high)}
    return rows


def section_number(name):
    found = SECTION_NUMBER_RE.search(name)
    return int(found.group(1)) if found else -1


def layers(cells):
    by_cell = defaultdict(dict)
    for x, y, z, item in cells:
        by_cell[(x, z)][y] = item
    return by_cell


def bounds(cells):
    xs = [c[0] for c in cells]
    zs = [c[2] for c in cells]
    return min(xs), max(xs), min(zs), max(zs)


def draw(cells):
    by_cell = layers(cells)
    x0, x1, z0, z1 = bounds(cells)
    floor_rows, object_rows = [], []
    for z in range(z0, z1 + 1):
        floor_line, object_line = [], []
        for x in range(x0, x1 + 1):
            stack = by_cell.get((x, z), {})
            floor_item = stack.get(FLOOR_LAYER)
            object_item = stack.get(OBJECT_LAYER)
            floor_line.append(" " if floor_item is None else FLOOR_SYMBOLS.get(floor_item, "?"))
            object_line.append("." if object_item is None else OBJECT_SYMBOLS.get(object_item, "?"))
        floor_rows.append("".join(floor_line))
        object_rows.append("".join(object_line))
    width = max(len("chão"), x1 - x0 + 1)
    lines = [f"{'chão'.ljust(width)}   objetos"]
    lines += [f"{f.ljust(width)}   {o}" for f, o in zip(floor_rows, object_rows)]
    return "\n".join(lines)


def describe(cells):
    by_cell = layers(cells)
    hazards = Counter()
    coins = Counter()
    extras = Counter()
    for stack in by_cell.values():
        floor_item = stack.get(FLOOR_LAYER)
        object_item = stack.get(OBJECT_LAYER)
        if floor_item in FLOOR_NAMES:
            hazards[FLOOR_NAMES[floor_item]] += 1
        if object_item in OBJECT_NAMES:
            hazards[OBJECT_NAMES[object_item]] += 1
        if object_item in TREASURES:
            extras[TREASURES[object_item]] += 1
        if object_item == COIN:
            key = None if floor_item is None else floor_item
            coins[UNDER_COIN.get(key, "")] += 1
    return hazards, coins, extras


def format_rate(agent_row):
    if not agent_row:
        return "sem medida"
    rate = f"{agent_row['rate']:.1f}".replace(".", ",")
    return f"{rate}% ({agent_row['low']}–{agent_row['high']}% entre sementes)"


def short_hazards(hazards):
    return ", ".join(f"{name} {count}" for name, count in sorted(hazards.items())) or "nenhum"


def coin_summary(coins, extras):
    total = sum(coins.values())
    special = [f"{count} {where}" for where, count in sorted(coins.items()) if where]
    text = f"{total}" + (f" ({', '.join(special)})" if special else "")
    if extras:
        text += "; " + ", ".join(f"{name} {count}" for name, count in sorted(extras.items()))
    return text


def build(agent_path):
    sections = read_sections()
    curriculum = read_curriculum()
    categories = dict(CATEGORY_RE.findall(MAPS_CATEGORIES.read_text(encoding="utf-8")))
    agent = read_agent(agent_path)
    ordered = sorted(curriculum, key=section_number)
    outside = [name for name in sections if name not in curriculum]
    missing = [name for name in curriculum if not sections.get(name)]
    type_counts = Counter(categories.get(name, "?") for name in curriculum if name != "Base")

    out = []
    out.append("# Seções decodificadas — ReplayDungeon")
    out.append("")
    out.append(f"> **Gerado em {date.today().strftime('%d/%m/%Y')}** por `Godot RL/Scripts/jogo/decodificar_secoes.py`, direto do jogo: "
               "geometria do `Maps.tscn`, tipo do `MapsCategories.gd`, e as 60 seções do currículo do `Main.tscn` "
               "(a mesma lista do treino). Para gerar de novo, em `Godot RL/`: "
               "`.\\rl\\Scripts\\python.exe -m Scripts.jogo.decodificar_secoes`.")
    out.append(f"> A versão de 27/07, com nomes e tipos antigos, está em `{ARCHIVED_OLD}`.")
    out.append("> **Tensão do tipo:** Tabela 1 do Versiani, como está no roteiro da 4.5 "
               "(`Monografia/Texto/monografia_COPIA6.tex`, l. 573-574): Risco e Pressa alta; Bifurcação média; "
               "Escolha baixa; Atraso neutra; Transição e Recompensa alívio.")
    out.append("> **Agente passa:** transponibilidade do candidato 3 (saídas ÷ (saídas + mortes) na seção), medição final "
               "de 03/11, 4 sementes × 48 mil decisões, na cena de treino, **antes** das mudanças de 05/11 e 06/11 "
               f"(`Godot RL/{caminhos.relativo(agent_path)}`).")
    out.append("")
    out.append(f"**Seções:** {len(curriculum)} no currículo = a Base + {len(curriculum) - 1} com tipo. Por tipo: "
               + ", ".join(f"{t} {n}" for t, n in sorted(type_counts.items())) + ".")
    out.append(f"Fora do currículo (estão no `Maps.tscn`, não entram no jogo): {', '.join(outside)}.")
    if missing:
        out.append(f"No currículo sem células no `Maps.tscn`: {', '.join(missing)}.")
    out.append("")
    out.append("## Legenda")
    out.append("")
    out.append("Cada seção tem dois desenhos lado a lado, vistos de cima. Linha de cima = fim da seção (longe); linha "
               "de baixo = entrada do jogador. Colunas: x crescente da esquerda para a direita.")
    out.append("")
    out.append("- **chão** (o piso): `.` piso, `_` plataforma que cai, `^` espinho, `w` teia, `$` baú, `f` lançador "
               "de bolas de fogo, `F` lançador de uma bola de fogo, `s` lançador de gosma, `S` lançador de uma gosma, "
               "`>` lançador de flecha, `t` teletransporte, espaço = buraco.")
    out.append("- **objetos** (em cima do piso): `o` moeda, `D` diamante ou estrela, `=` serra, `*` braço giratório, "
               "`p` empurrador, `b` morcego parado, `B` morcego que circula, `k` esqueleto, `e` esquentadinho na "
               "horizontal, `E` esquentadinho que circula, `g` golem, `.` nada.")
    out.append("- `?` = peça que o gerador não conhece.")
    out.append("")
    out.append("## Resumo")
    out.append("")
    out.append("| seção | tipo | tensão | prof × larg | agente passa | moedas | perigos |")
    out.append("|---|---|---|---|---|---|---|")
    for name in ordered:
        cells = sections.get(name, [])
        if not cells:
            continue
        x0, x1, z0, z1 = bounds(cells)
        category = categories.get(name, "?")
        hazards, coins, extras = describe(cells)
        out.append(f"| {name} | {category} | {TENSION.get(category, '?')} | {z1 - z0 + 1} × {x1 - x0 + 1} | "
                   f"{format_rate(agent.get(name)).split(' (')[0]} | {sum(coins.values())} | {short_hazards(hazards)} |")
    out.append("")
    out.append("## Seções")
    for name in ordered:
        cells = sections.get(name, [])
        if not cells:
            continue
        x0, x1, z0, z1 = bounds(cells)
        category = categories.get(name, "?")
        hazards, coins, extras = describe(cells)
        out.append("")
        out.append(f"### {name}")
        out.append(f"{category} · tensão {TENSION.get(category, '?')} · prof {z1 - z0 + 1} × larg {x1 - x0 + 1} · "
                   f"agente passa {format_rate(agent.get(name))}")
        out.append(f"- perigos: {short_hazards(hazards)}")
        out.append(f"- moedas: {coin_summary(coins, extras)}")
        out.append("```")
        out.append(draw(cells))
        out.append("```")
    return "\n".join(out) + "\n", len(ordered), len(agent)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--agent_log", type=Path, default=AGENT_LOG)
    parser.add_argument("--out", type=Path, default=OUTPUT)
    args = parser.parse_args()
    text, sections, measured = build(args.agent_log)
    args.out.write_text(text, encoding="utf-8")
    print(f"{args.out}: {sections} seções, {measured} com taxa do agente")


if __name__ == "__main__":
    main()
