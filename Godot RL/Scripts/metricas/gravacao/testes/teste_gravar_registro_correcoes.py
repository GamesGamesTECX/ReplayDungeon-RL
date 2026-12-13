import pathlib
import re
from collections import defaultdict

from Scripts.metricas.gravacao.gravar_registro import PROJECT_PATH, SectionTracker, _blank_section, _consume, load_section_catalog, summarize

UP, WAIT, ABILITY = 0, 4, 5
SAFE = [0.0] * 6
NO_SPIKE = [-1.0] * 6
OLD_HEADER = re.compile(r"^##\s+(\S+)\s+\[(\w+|\?)\]\s+prof=(\d+)\s+larg=(\d+)")

failures = []


def check(label: str, got, expected) -> None:
    if got != expected:
        failures.append(f"  {label}: esperado {expected!r}, veio {got!r}")
    else:
        print(f"  OK  {label} = {got!r}")


def info(section, distance, action=UP, penalty=0.0, target=0.0, uses=0, useful=0, died=False):
    return {
        "map_name": section, "prev_action": action, "pickups": 0, "trauma": 0.0,
        "died": died, "death_cause": "trap" if died else "none", "death_source": "spike" if died else "none",
        "distance": distance, "hazard": SAFE, "spike_dt": NO_SPIKE, "can_move": True, "web_arrow": 0,
        "step_penalty": penalty, "step_target": target, "chests_opened": 0, "pushed_depth": 0.0,
        "ability_uses": uses, "ability_useful": useful,
    }


def test_catalog() -> None:
    print("\n[CATALOGO] decodificado do Maps.tscn")
    catalog = load_section_catalog()
    scene = (pathlib.Path(PROJECT_PATH) / "core" / "main" / "main_agent.tscn").read_text(encoding="utf-8")
    body = re.search(r"curriculum_sections = Array\[String\]\(\[(.*?)\]\)", scene, re.S).group(1)
    curriculum = re.findall(r'"([^"]+)"', body)
    check("secoes do curriculo", len(curriculum), 60)
    check("secoes do curriculo SEM catalogo", [s for s in curriculum if s not in catalog], [])
    check("secoes do curriculo SEM categoria", [s for s in curriculum if catalog.get(s, {}).get("category") == "?"], [])
    check("[RUSH]Section_24 coletaveis (probe_reset_coin: 14)", catalog["[RUSH]Section_24"]["coins_available"], 14)

    old_doc = pathlib.Path(PROJECT_PATH).parent / "_archive" / "ReplayDungeon" / "docs" / "sections_decoded.2026-07-27.md"
    if not old_doc.exists():
        print("  (sections_decoded.md nao existe mais: controle de profundidade pulado)")
        return
    old = {}
    for line in old_doc.read_text(encoding="utf-8").splitlines():
        header = OLD_HEADER.match(line)
        if header:
            old[header.group(1)] = int(header.group(3))
    differing = [name for name, meta in catalog.items()
                 if name.split("]")[-1] in old and meta["depth"] != old[name.split("]")[-1]]]
    check("profundidade diferente da de julho (secoes nos dois)", differing, [])


def test_columns() -> None:
    print("\n[COLUNAS] passo letal pelo valor, ABILITY e habilidade por secao")
    a, b = "[RISK]Section_A", "[RUSH]Section_B"
    script = [
        (info(a, 0), False),
        (info(a, 1, penalty=0.7, target=-0.40), False),
        (info(a, 2, penalty=1.0, target=-0.80), False),
        (info(a, 2, action=ABILITY, uses=1), False),
        (info(a, 3, uses=1, useful=1), False),
        (info(b, 4, uses=1, useful=1), False),
        (info(b, 5, action=ABILITY, uses=2, useful=1), False),
        (info(b, 6, uses=2, useful=1, died=True), True),
    ]
    agg = defaultdict(_blank_section)
    tracker = SectionTracker()
    for payload, done in script:
        _consume(agg, tracker, payload, done)
    rows = {r["section"]: r for r in summarize({"sections": agg}, {})}
    ra, rb = rows[a], rows[b]
    check("A.decisions_seen (calls 2..6)", ra["decisions_seen"], 5)
    check("A.lethal_step_pct (1 de 5: a multa de fase nao conta)", ra["lethal_step_pct"], 20.0)
    check("A.act_ability_pct (1 de 5)", ra["act_ability_pct"], 20.0)
    check("A.ability_uses", ra["ability_uses"], 1)
    check("A.ability_useful_pct", ra["ability_useful_pct"], 100.0)
    check("B.ability_uses (parcela de B)", rb["ability_uses"], 1)
    check("B.ability_useful_pct (0 de 1)", rb["ability_useful_pct"], 0.0)


def main() -> int:
    test_catalog()
    test_columns()
    if failures:
        print(f"\nFALHOU ({len(failures)}):")
        print("\n".join(failures))
        return 1
    print("\nTODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
