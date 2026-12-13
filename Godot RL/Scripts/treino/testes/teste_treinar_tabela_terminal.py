import io
from collections import Counter

from stable_baselines3.common.logger import HumanOutputFormat, Logger

from Scripts.metricas.calculo.aplicar_regua import TYPES, metrics
from Scripts.treino.treinar import widen_terminal_logger

SOURCES = ["spike", "saw", "spinner_double", "pusher", "fire_shooter", "one_fire_shooter", "bat_on_spot",
           "bat_circle", "esquentadinho_horizontal", "esquentadinho_circle", "skeleton", "falling_platform",
           "void", "trauma"]


def every_metric_name() -> list:
    totals = Counter({"secoes": 10, "vidas": 10, "decisoes": 100, "mortes": len(SOURCES), "evitavel": 3,
                      "entradas_lidas": 2, "entradas_plataforma": 2, "evitavel_col:so_recuar": 1,
                      "pisou_saida_fechada": 1, "ability_sem_carga": 1, "parado": 1})
    for tipo in TYPES:
        totals["evitavel:" + tipo] = 1
    for source in SOURCES:
        totals["fonte:" + source] = 1
    return ["treino/" + name for name, value in metrics(totals).items() if value is not None]


def dump(names: list, widen: bool) -> str:
    buffer = io.StringIO()
    logger = Logger(folder=None, output_formats=[HumanOutputFormat(buffer)])
    if widen:
        widen_terminal_logger(logger)
    for name in names:
        logger.record(name, 1.0)
    logger.dump(step=0)
    return buffer.getvalue()


def main() -> int:
    names = every_metric_name()
    failures = []
    print(f"{len(names)} nomes da regua, o mais longo com {max(len(n) for n in names)} caracteres")

    try:
        dump(names, widen=False)
        failures.append("  CONTROLE: a tabela padrao nao quebrou -- o teste nao reproduz o defeito")
    except ValueError as error:
        print(f"  OK  CONTROLE: a tabela padrao quebra ({str(error)[:70]}...)")

    try:
        text = dump(names, widen=True)
        missing = [n for n in names if n.split("/", 1)[1] not in text]
        if missing:
            failures.append(f"  CASO: nomes cortados na tabela alargada: {missing}")
        else:
            print(f"  OK  CASO: a tabela alargada imprime os {len(names)} nomes inteiros")
    except ValueError as error:
        failures.append(f"  CASO: a tabela alargada ainda quebra: {error}")

    print("\nREPROVADO\n" + "\n".join(failures) if failures else "\nAPROVADO")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
