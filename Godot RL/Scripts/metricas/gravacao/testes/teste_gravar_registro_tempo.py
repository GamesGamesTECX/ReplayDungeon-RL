from collections import defaultdict

from Scripts.metricas.gravacao.gravar_registro import SectionTracker, _blank_section, _consume, summarize

UP, DOWN, LEFT, RIGHT, WAIT = 0, 1, 2, 3, 4

CATALOG = {
    "Section_A": {"category": "RUSH", "depth": 10, "width": 3, "coins_available": 2},
    "Section_B": {"category": "RISK", "depth": 5, "width": 3, "coins_available": 0},
    "Section_C": {"category": "DELAY", "depth": 8, "width": 3, "coins_available": 0},
}

failures = []


def check(label: str, got, expected) -> None:
    if got != expected:
        failures.append(f"  {label}: esperado {expected!r}, veio {got!r}")
    else:
        print(f"  OK  {label} = {got!r}")


def info(section: str, action: int, pickups: int = 0, died: bool = False) -> dict:
    return {
        "map_name": section,
        "prev_action": action,
        "pickups": pickups,
        "trauma": 0.1,
        "died": died,
        "death_cause": "trap" if died else "none",
        "death_source": "spike" if died else "none",
    }


SCRIPT = [
    (info("Section_A", UP,    0), False),
    (info("Section_A", UP,    0), False),
    (info("Section_A", UP,    1), False),
    (info("Section_A", WAIT,  1), False),
    (info("Section_A", LEFT,  1), False),
    (info("Section_A", UP,    2), False),
    (info("Section_A", UP,    2), False),
    (info("Section_A", DOWN,  2), False),
    (info("Section_A", UP,    2), False),
    (info("Section_B", UP,    2), False),
    (info("Section_B", UP,    2), False),
    (info("Section_B", UP,    2, died=True), True),
    (info("Section_A", UP,    0), False),
    (info("Section_A", RIGHT, 1), False),
    (info("Section_A", UP,    1), False),
    (info("Section_C", UP,    1), False),
    (info("Section_C", UP,    1), True),
]


def main() -> int:
    agg = defaultdict(_blank_section)
    tracker = SectionTracker()
    for payload, done in SCRIPT:
        _consume(agg, tracker, payload, done)

    rows = {r["section"]: r for r in summarize({"sections": agg}, CATALOG)}
    a, b, c = rows["Section_A"], rows["Section_B"], rows["Section_C"]

    print("\n[TEMPO] travessias cronometradas so contam SAIDA (morte e timeout ficam de fora)")
    check("A.traversals_timed", a["traversals_timed"], 2)
    check("A.median_steps (de [9, 3])", a["median_steps"], 6.0)
    check("A.steps_per_cell (6 / prof 10)", a["steps_per_cell"], 0.6)
    check("B.traversals_timed (so morreu)", b["traversals_timed"], 0)
    check("B.steps_per_cell", b["steps_per_cell"], None)
    check("C.traversals_timed (so timeout)", c["traversals_timed"], 0)

    print("\n[ACAO] a decisao que cruza a fronteira pertence a secao de ORIGEM")
    check("A.decisions_seen", a["decisions_seen"], 12)
    check("B.decisions_seen", b["decisions_seen"], 2)
    check("A.wait_pct (1 de 12)", a["wait_pct"], 8.3)
    check("A.lateral_pct (LEFT+RIGHT = 2 de 12)", a["lateral_pct"], 16.7)
    check("A.back_pct (DOWN = 1 de 12)", a["back_pct"], 8.3)

    print("\n[REGRESSAO] a acao 0 (UP) e falsy: `info.get(...) or -1` a apagaria inteira")
    check("A.act_up_pct (8 de 12)", a["act_up_pct"], 66.7)

    print("\n[CONTROLE POSITIVO] metricas antigas continuam corretas")
    check("A.entries", a["entries"], 2)
    check("A.exits", a["exits"], 2)
    check("A.transponibility (2 saidas, 0 mortes)", a["transponibility"], 1.0)
    check("B.transponibility (0 saidas, 1 morte)", b["transponibility"], 0.0)
    check("C.transponibility (timeout censurado)", c["transponibility"], None)
    check("C.timeouts", c["timeouts"], 1)
    check("B.death_trap", b["death_trap"], 1)
    check("A.coins_collected (2 + 1)", a["coins_collected"], 3)
    check("A.coin_efficiency (3 / (2 x 2 entradas))", a["coin_efficiency"], 0.75)

    if failures:
        print(f"\nFALHOU ({len(failures)}):")
        print("\n".join(failures))
        return 1
    print("\nTODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
