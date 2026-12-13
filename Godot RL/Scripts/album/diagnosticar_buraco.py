import argparse
import json
import statistics

from Scripts.metricas.calculo import aplicar_regua as me

DIRECTIONS = {me.UP: "front", me.DOWN: "back", me.LEFT: "left", me.RIGHT: "right"}


def analyze(trajectories: list) -> dict:
    near = chose = 0
    expected = 0.0
    p_near = []
    fatal = []
    for trajectory in trajectories:
        for life in me.split_lives(trajectory):
            for record in life:
                if not record["can_move"] or record["web"] or "probs" not in record:
                    continue
                holes = [a for a, key in DIRECTIONS.items() if record[key] == "GAP"]
                if not holes:
                    continue
                p_hole = sum(record["probs"][a] for a in holes)
                near += 1
                expected += p_hole
                p_near.append(p_hole)
                chose += int(record["action"] in holes)
            death = me.classify_death(life)
            if death is None or death["tipo"] != "buraco" or not death["evitavel"]:
                continue
            judged = life[len(life) - 1 + death.get("julgada", 0)]
            if "probs" not in judged:
                continue
            probs = judged["probs"]
            fatal.append({"p": probs[judged["action"]], "favorita": max(range(len(probs)), key=probs.__getitem__) == judged["action"]})
    ps = [f["p"] for f in fatal]
    return {
        "decisoes_com_buraco_ao_lado": near,
        "prob_media_de_ir_para_o_buraco_pct": round(100 * expected / near, 2) if near else None,
        "prob_mediana_de_ir_para_o_buraco_pct": round(100 * statistics.median(p_near), 2) if p_near else None,
        "passos_para_o_buraco_sorteados": chose,
        "passos_esperados_pela_soma_das_probs": round(expected, 1),
        "mortes_evitaveis_no_buraco": len(fatal),
        "acao_fatal_prob_mediana_pct": round(100 * statistics.median(ps), 1) if ps else None,
        "acao_fatal_abaixo_de_10pct": sum(p < 0.10 for p in ps),
        "acao_fatal_entre_10_e_50pct": sum(0.10 <= p < 0.50 for p in ps),
        "acao_fatal_50pct_ou_mais": sum(p >= 0.50 for p in ps),
        "acao_fatal_era_a_favorita": sum(f["favorita"] for f in fatal),
    }


def main() -> int:
    p = argparse.ArgumentParser(allow_abbrev=False)
    p.add_argument("--raw", nargs="+", required=True)
    p.add_argument("--regua", type=float, choices=(2.0, 3.0, 3.1), default=me.REGUA)
    args = p.parse_args()
    me.REGUA = args.regua
    for path in args.raw:
        with open(path, encoding="utf-8") as f:
            result = analyze(json.load(f))
        print(f"\n== {path} (regua v{args.regua})")
        for key, value in result.items():
            print(f"  {key:<42} {value}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
