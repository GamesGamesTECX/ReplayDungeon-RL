from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
PROJETO = RAIZ.parent
JOGO = PROJETO / "ReplayDungeon"
ARQUIVO = PROJETO / "_archive" / "Godot RL"
ARQUIVO_2026_11_20 = ARQUIVO / "2026-11-20"

RESULTADOS = RAIZ / "resultados"
GRAVACAO = RESULTADOS / "gravacao"
MEDICAO_37F1B96 = GRAVACAO / "medicao_37f1b96"
MEDICAO_D2E203A = GRAVACAO / "medicao_d2e203a"
CALCULO = RESULTADOS / "calculo"
VALIDACAO = RESULTADOS / "validacao"
ALBUM = RESULTADOS / "album"
TREINO = RESULTADOS / "treino"
PROBES = RESULTADOS / "probes"
BUILDS = RESULTADOS / "builds"

MODELOS = RAIZ / "modelos"
CURVAS = RAIZ / "curvas"
CURVAS_TREINO = CURVAS / "treino"
CURVAS_AVALIACAO = CURVAS / "avaliacao"
BINARIOS = RAIZ / "binarios"


def relativo(caminho) -> str:
    return Path(caminho).absolute().relative_to(RAIZ).as_posix()
