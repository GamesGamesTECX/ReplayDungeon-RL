from collections import defaultdict

from Scripts.metricas.gravacao.gravar_registro import SectionTracker, _blank_section, _consume, summarize

UP, WAIT = 0, 4
WEB_HIT, WEB_MISS = 1, 2

SAFE = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
ADJACENT_LETHAL = [0.0, -1.0, 0.0, 0.0, 0.0, 0.0]
STANDING_LETHAL = [-1.0, 0.0, 0.0, 0.0, 0.0, 0.0]
FAR_LETHAL = [0.0, 0.0, -1.0, 0.0, 0.0, 0.0]
NO_SPIKE = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0]

CATALOG = {
    "Section_R": {"category": "RISK", "depth": 10, "width": 3,
                  "coins_available": 0, "chests_available": 1, "webs_available": 1},
    "Section_S": {"category": "RUSH", "depth": 8, "width": 3,
                  "coins_available": 0, "chests_available": 0, "webs_available": 0},
}

failures = []


def check(label: str, got, expected) -> None:
    if got != expected:
        failures.append(f"  {label}: esperado {expected!r}, veio {got!r}")
    else:
        print(f"  OK  {label} = {got!r}")


def info(section, distance, trauma=0.1, hazard=None, spike=None, can_move=True,
         arrow=0, penalty=0.0, target=0.0, chests=0, pushed=0.0, died=False):
    return {
        "map_name": section,
        "prev_action": UP,
        "pickups": 0,
        "trauma": trauma,
        "died": died,
        "death_cause": "trap" if died else "none",
        "death_source": "spike" if died else "none",
        "distance": distance,
        "hazard": hazard if hazard is not None else SAFE,
        "spike_dt": spike if spike is not None else NO_SPIKE,
        "can_move": can_move,
        "web_arrow": arrow,
        "step_penalty": penalty,
        "step_target": target,
        "chests_opened": chests,
        "pushed_depth": pushed,
    }


R = "Section_R"
S = "Section_S"

SCRIPT = [
    (info(R, 0, trauma=0.0), False),
    (info(R, 1, trauma=0.2, hazard=ADJACENT_LETHAL), False),
    (info(R, 2, trauma=0.5, hazard=STANDING_LETHAL), False),
    (info(R, 3, trauma=0.3, hazard=FAR_LETHAL), False),
    (info(R, 3, can_move=False), False),
    (info(R, 3, arrow=WEB_HIT), False),
    (info(R, 3, arrow=WEB_MISS), False),
    (info(R, 4, penalty=8.0, target=-1.00), False),
    (info(R, 5, penalty=1.0, target=-0.80), False),
    (info(R, 6, spike=[0.4, -1, -1, -1, -1, -1]), False),
    (info(R, 5, spike=[0.9, -1, -1, -1, -1, -1]), False),
    (info(R, 6), False),
    (info(S, 7, chests=1, pushed=2.0), False),
    (info(S, 9, chests=1, pushed=2.0, died=True), True),
]


def main() -> int:
    agg = defaultdict(_blank_section)
    tracker = SectionTracker()
    for payload, done in SCRIPT:
        _consume(agg, tracker, payload, done)

    rows = {r["section"]: r for r in summarize({"sections": agg}, CATALOG)}
    r, s = rows[R], rows[S]

    check("R.decisions_seen (calls 2..13)", r["decisions_seen"], 12)

    print("\n[TENSAO] celula letal ADJACENTE; FRONT2 fica 2 celulas a frente e nao conta")
    check("R.tension_pct (1 de 12)", r["tension_pct"], 8.3)
    check("R.over_trap_pct (1 de 12)", r["over_trap_pct"], 8.3)

    print("\n[PASSO LETAL] -0.80 mata mas nao e buraco; so <= -0.95 e buraco")
    check("R.lethal_step_pct (2 de 12)", r["lethal_step_pct"], 16.7)
    check("R.void_step_pct (1 de 12)", r["void_step_pct"], 8.3)

    print("\n[SPIKE] -1.0 significa 'nao ha spike', nao margem zero")
    check("R.spike_dwell (so 2 celulas tinham spike)", r["spike_dwell"], 2)
    check("R.spike_margin_median (de [0.4, 0.9])", r["spike_margin_median"], 0.65)
    check("R.spike_margin_p10", r["spike_margin_p10"], 0.45)

    print("\n[TEIA] can_move=false so vem de Web.gd")
    check("R.web_pct (1 de 12)", r["web_pct"], 8.3)
    check("R.web_arrows", r["web_arrows"], 2)
    check("R sem web_hit_rate", "web_hit_rate" in r, False)

    print("\n[TRAUMA] pico dentro da secao, nao o valor no fecho")
    check("R.mean_trauma (fecho = 0.1)", r["mean_trauma"], 0.1)
    check("R.peak_trauma (maximo = 0.5)", r["peak_trauma"], 0.5)

    print("\n[DELTAS DO EPISODIO] bau e empurrao sao acumulados; a secao fica com a parcela dela")
    check("R.chests_opened", r["chests_opened"], 1)
    check("R.chest_efficiency (1 de 1 x 1 entrada)", r["chest_efficiency"], 1.0)
    check("R.pushed_per_entry", r["pushed_per_entry"], 2.0)
    check("S.chests_opened (o bau foi aberto em R)", s["chests_opened"], 0)

    print("\n[RECUO] medido pelo DESLOCAMENTO (6 -> 5), nao pela acao")
    check("R.retreat_per_entry", r["retreat_per_entry"], 1.0)

    print("\n[MORTE] profundidade DENTRO da secao: entrou em 7, morreu em 9")
    check("S.death_depth", s["death_depth"], 2.0)
    check("S.death_depth_pct (2 de prof 8)", s["death_depth_pct"], 25.0)
    check("R.death_depth (nao morreu em R)", r["death_depth"], None)

    print("\n[CONTROLE POSITIVO] passo 1 e as metricas antigas continuam corretas")
    check("R.exits", r["exits"], 1)
    check("R.median_steps", r["median_steps"], 12.0)
    check("R.transponibility", r["transponibility"], 1.0)
    check("S.transponibility", s["transponibility"], 0.0)
    check("S.death_trap", s["death_trap"], 1)

    if failures:
        print(f"\nFALHOU ({len(failures)}):")
        print("\n".join(failures))
        return 1
    print("\nTODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
