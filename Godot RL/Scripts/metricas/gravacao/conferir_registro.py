import argparse
import json
import re
import sys
from collections import Counter

from Scripts.metricas.gravacao.gravar_registro import load_section_catalog

SEED_BANK = list(range(1, 61))
GAMES_STRIDE = 15
NAME_RE = re.compile(r"^ProceduralSection_(\d+)_([a-z]+)_s(\d+)$")
START_AREA = "Base"


def split_episodes(trajectory: list) -> list:
    episodes, current = [], []
    for info in trajectory:
        current.append(info)
        if info.get("done"):
            episodes.append(current)
            current = []
    if current:
        episodes.append(current)
    return episodes


def check_names(trajectories: list, procedural: bool, catalog: dict) -> list:
    failures = []
    missing = sum(1 for t in trajectories for i in t if not i.get("map_name"))
    names = Counter(i["map_name"] for t in trajectories for i in t if i.get("map_name"))
    generated = {n for n in names if n.startswith("ProceduralSection_")}
    with_seed = {n for n in generated if NAME_RE.match(n)}
    authored = {n for n in names if n != START_AREA and n in catalog}
    unknown = {n for n in names if n != START_AREA and n not in catalog and n not in with_seed}
    print(f"  decisoes sem map_name: {missing}")
    print(f"  nomes distintos: {len(names)} (Base {1 if START_AREA in names else 0}, do gerador com semente "
          f"{len(with_seed)}, manuais {len(authored)}, desconhecidos {len(unknown)})")
    if missing:
        failures.append(f"{missing} decisoes sem map_name")
    if unknown:
        failures.append(f"nomes desconhecidos: {sorted(unknown)[:5]}")
    if procedural and (authored or not with_seed):
        failures.append(f"modo procedural com {len(authored)} manuais e {len(with_seed)} do gerador")
    if not procedural and (generated or not authored):
        failures.append(f"modo manual com {len(generated)} do gerador e {len(authored)} manuais")
    return failures


def check_rotation(trajectories: list) -> list:
    failures = []
    sections, types = set(), Counter()
    for game, trajectory in enumerate(trajectories):
        episodes = split_episodes(trajectory)
        observed = []
        for k, episode in enumerate(episodes):
            seeds, top = set(), -1
            for info in episode:
                found = NAME_RE.match(info.get("map_name", ""))
                if not found:
                    continue
                n, kind, seed = int(found.group(1)), found.group(2), int(found.group(3))
                seeds.add(seed)
                sections.add((n, kind, seed))
                if n > top + 1:
                    failures.append(f"jogo {game}, episodio {k}: pulou da secao {top} para a {n}")
                if n > top:
                    if n == top + 1:
                        types[kind] += 1
                    top = n
            if len(seeds) > 1:
                failures.append(f"jogo {game}, episodio {k}: {len(seeds)} sementes no mesmo episodio {sorted(seeds)}")
            if seeds:
                observed.append((k, seeds.pop()))
        starts = {(SEED_BANK.index(seed) - k) % len(SEED_BANK) for k, seed in observed}
        expected_start = (game * GAMES_STRIDE) % len(SEED_BANK)
        print(f"  jogo {game}: {len(episodes)} episodios, {len(observed)} sairam da Base, sementes "
              f"{[s for _, s in observed][:8]}{'...' if len(observed) > 8 else ''}; inicio implicito {sorted(starts)} "
              f"(pela porta: {expected_start}; o episodio 0 e o de partida, que acaba na 1a decisao)")
        if len(starts) > 1:
            failures.append(f"jogo {game}: o rodizio nao avanca uma semente por episodio (inicios {sorted(starts)})")
        if starts and starts != {expected_start}:
            failures.append(f"jogo {game}: inicio {sorted(starts)}, esperado {expected_start}")
    print(f"  secoes geradas distintas (posicao, tipo, semente): {len(sections)}; entradas por tipo: {dict(types)}")
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(allow_abbrev=False)
    parser.add_argument("raw", nargs="+", help="registro bruto do gravar_registro.py (--dump_raw)")
    args = parser.parse_args()
    catalog = load_section_catalog()
    all_failures = []
    for path in args.raw:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        config, trajectories = data["config"], data["trajectories"]
        procedural = bool(config.get("procedural"))
        print(f"\n{path}\n  modo {'procedural' if procedural else 'manual'}, semente {config.get('seed')}, "
              f"{sum(len(t) for t in trajectories)} decisoes em {len(trajectories)} jogos, {config.get('episodes')} episodios")
        failures = check_names(trajectories, procedural, catalog)
        if procedural:
            failures += check_rotation(trajectories)
        for failure in failures:
            print(f"  FALHA  {failure}")
        all_failures += failures
    if all_failures:
        print(f"\nREPROVADO: {len(all_failures)} falha(s)")
        return 1
    print("\nAPROVADO: todo info tem map_name, o modo bate com os nomes e, no procedural, cada jogo avanca uma semente "
          "do banco por episodio, a partir do ponto da sua porta")
    return 0


if __name__ == "__main__":
    sys.exit(main())
