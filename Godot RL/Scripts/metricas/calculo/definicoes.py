import math
import random
import re
import subprocess
from collections import Counter
from pathlib import Path

from Scripts import caminhos

PASTA = caminhos.RAIZ
JOGO = caminhos.JOGO
MAPS_TSCN = "environment/grid/maps/Maps.tscn"
MAPS_CATEGORIAS = "environment/grid/maps/MapsCategories.gd"

QUADROS_POR_AMOSTRA = 24
SEGUNDOS_POR_DECISAO = 0.4
LIMIAR_LETAL = -0.75
LIMIAR_BURACO = -0.95
SONDA_TAMANHO = 6
SONDA_VIZINHAS = (1, 3, 4, 5)
ACAO_BAIXO = 1
ACOES_PARADO = (4, 5)
ACOES_VERTICAIS = (0, 1)
NOMES_PARADO = ("WAIT", "ABILITY", "NONE")
NOMES_VERTICAIS = ("UP", "DOWN")
RECUO_MAX_CELULAS = 3
ITENS_COLETAVEIS = frozenset({2, 4, 18, 19})
ITEM_BAU = 4
ESTADOS_MORTO = ("FALLING", "DEAD")

AREA_INICIAL = "Base"
ROTULO_AREA = "Área inicial"
TIPOS = ("Transição", "Recompensa", "Atraso", "Escolha", "Bifurcação", "Pressa", "Risco")
TIPO_MANUAL = {"TRANSITION": "Transição", "REWARD": "Recompensa", "DELAY": "Atraso", "CHOICE": "Escolha",
               "BIFURCATION": "Bifurcação", "RUSH": "Pressa", "RISK": "Risco"}
TIPO_GERADOR = {"transicao": "Transição", "recompensa": "Recompensa", "atraso": "Atraso", "escolha": "Escolha",
                "bifurcacao": "Bifurcação", "rush": "Pressa", "risco": "Risco"}
PROCEDURAL_RE = re.compile(r"^ProceduralSection_\d+_([a-z]+)(?:_s\d+)?$")
COMMIT_DO_BUILD = {"evento-2026-11-11j": "8c6a6bd"}

GRIDMAP_RE = re.compile(r'\[node name="([^"]+)" type="GridMap"[^\]]*\](.*?)(?=\n\[node |\Z)', re.S)
CELULAS_RE = re.compile(r'"cells": PackedInt32Array\(([^)]*)\)')
CATEGORIA_RE = re.compile(r'"([^"]+)":\s*MapSection\.(\w+)')

INDICADORES = (
    ("mortes_por_entrada", "mortes por entrada"),
    ("tempo_por_celula", "segundos por célula"),
    ("espera_pct", "espera (%)"),
    ("recuo_por_entrada", "células recuadas por entrada"),
    ("buraco_ao_lado_pct", "buraco ao lado (%)"),
    ("perigo_ao_lado_pct", "perigo ativo ao lado (%)"),
    ("pico_trauma", "pico de trauma"),
    ("coleta_pct", "coleta (%)"),
)


def int16(valor: int) -> int:
    valor &= 0xFFFF
    return valor - 0x10000 if valor & 0x8000 else valor


def decodificar_celulas(packed: str) -> list:
    ints = [int(v) & 0xFFFFFFFF for v in packed.split(",") if v.strip()]
    return [(int16(ints[i]), int16(ints[i] >> 16), int16(ints[i + 1]), ints[i + 2] & 0xFFFF)
            for i in range(0, len(ints) - 2, 3)]


def ler_do_git(commit: str, caminho: str) -> str:
    feito = subprocess.run(["git", "-C", str(JOGO), "show", f"{commit}:{caminho}"],
                           capture_output=True, text=True, encoding="utf-8")
    if feito.returncode != 0:
        raise SystemExit(f"REPROVADO: git show {commit}:{caminho}: {feito.stderr.strip()}")
    return feito.stdout


def catalogo(commit: str) -> dict:
    categorias = dict(CATEGORIA_RE.findall(ler_do_git(commit, MAPS_CATEGORIAS)))
    saida = {}
    for nome, corpo in GRIDMAP_RE.findall(ler_do_git(commit, MAPS_TSCN)):
        achado = CELULAS_RE.search(corpo)
        celulas = decodificar_celulas(achado.group(1)) if achado else []
        if not celulas:
            continue
        z_entrada = max(c[2] for c in celulas)
        z_saida = min(c[2] for c in celulas)
        saida[nome] = {
            "categoria": categorias.get(nome, "?"),
            "profundidade": z_entrada - z_saida + 1,
            "itens_por_fileira": Counter(fileira_de_alcance(z_entrada, c[2], c[3]) for c in celulas
                                         if c[3] in ITENS_COLETAVEIS),
            "baus": sum(1 for c in celulas if c[3] == ITEM_BAU),
        }
    return saida


def fileira_de_alcance(z_entrada: int, z: int, item: int) -> int:
    fileira = z_entrada - z
    return max(0, fileira - 1) if item == ITEM_BAU else fileira


def itens_alcancados(meta: dict, fileira_max: int) -> int:
    return sum(n for fileira, n in meta["itens_por_fileira"].items() if fileira <= fileira_max)


def origem_e_tipo(secao: str, cat: dict) -> tuple:
    if secao == AREA_INICIAL:
        return "area_inicial", ROTULO_AREA
    achado = PROCEDURAL_RE.match(secao)
    if achado:
        return "procedural", TIPO_GERADOR.get(achado.group(1), "?")
    meta = cat.get(secao)
    if meta is None or meta["categoria"] not in TIPO_MANUAL:
        return "?", "?"
    return "manual", TIPO_MANUAL[meta["categoria"]]


def sonda(valor) -> list:
    if isinstance(valor, str):
        valor = [v for v in valor.split(";") if v.strip()]
    if not valor or len(valor) < SONDA_TAMANHO:
        return None
    return [float(v) for v in valor[:SONDA_TAMANHO]]


def vizinhas(leitura: list) -> tuple:
    perto = [leitura[i] for i in SONDA_VIZINHAS]
    buraco = any(v <= LIMIAR_BURACO for v in perto)
    perigo = any(LIMIAR_BURACO < v <= LIMIAR_LETAL for v in perto)
    return int(buraco), int(perigo)


def razao(numerador, denominador):
    return numerador / denominador if denominador else None


def pct(numerador, denominador):
    return 100.0 * numerador / denominador if denominador else None


def media(valores: list):
    valores = [v for v in valores if v is not None]
    return sum(valores) / len(valores) if valores else None


def resolvidas(linhas: list) -> list:
    return [t for t in linhas if t["desfecho"] in ("saida", "morte")]


def agregar(linhas: list) -> dict:
    todas = list(linhas)
    feitas = resolvidas(todas)
    mortes = [t for t in feitas if t["desfecho"] == "morte"]
    mecanicas = Counter(t["mecanica"] or "?" for t in mortes)
    principal, vezes = mecanicas.most_common(1)[0] if mecanicas else ("", 0)
    com_itens = [t for t in feitas if t["itens_alcancados"] is not None]
    com_acao = [t for t in feitas if t["intervalos_parado_por_acao"] is not None]
    return {
        "entradas": len(todas),
        "resolvidas": len(feitas),
        "saidas": len(feitas) - len(mortes),
        "mortes": len(mortes),
        "truncadas": len(todas) - len(feitas),
        "mortes_por_entrada": razao(len(mortes), len(feitas)),
        "tempo_por_celula": razao(sum(t["segundos"] for t in feitas), sum(t["celulas_avancadas"] for t in feitas)),
        "espera_pct": pct(sum(t["intervalos_parado"] for t in feitas), sum(t["intervalos"] for t in feitas)),
        "espera_por_acao_pct": pct(sum(t["intervalos_parado_por_acao"] for t in com_acao),
                                   sum(t["intervalos"] for t in com_acao)),
        "recuo_por_entrada": razao(sum(t["recuo_celulas"] for t in feitas), len(feitas)),
        "buraco_ao_lado_pct": pct(sum(t["amostras_buraco_ao_lado"] for t in feitas), sum(t["amostras"] for t in feitas)),
        "perigo_ao_lado_pct": pct(sum(t["amostras_perigo_ao_lado"] for t in feitas), sum(t["amostras"] for t in feitas)),
        "pico_trauma": media([t["pico_trauma"] for t in feitas]),
        "coleta_pct": pct(sum(t["itens_pegos"] for t in com_itens), sum(t["itens_alcancados"] for t in com_itens)),
        "mecanica_principal": principal,
        "mecanica_principal_pct": pct(vezes, len(mortes)),
        "mecanicas": " ".join(f"{nome}:{n}" for nome, n in mecanicas.most_common()),
    }


def postos(valores: list) -> list:
    ordem = sorted(range(len(valores)), key=lambda i: valores[i])
    saida = [0.0] * len(valores)
    i = 0
    while i < len(ordem):
        j = i
        while j + 1 < len(ordem) and valores[ordem[j + 1]] == valores[ordem[i]]:
            j += 1
        for k in range(i, j + 1):
            saida[ordem[k]] = (i + j) / 2 + 1
        i = j + 1
    return saida


def pearson(a: list, b: list):
    n = len(a)
    if n < 3:
        return None
    ma = sum(a) / n
    mb = sum(b) / n
    saa = sum((x - ma) ** 2 for x in a)
    sbb = sum((y - mb) ** 2 for y in b)
    if saa == 0 or sbb == 0:
        return None
    return sum((x - ma) * (y - mb) for x, y in zip(a, b)) / math.sqrt(saa * sbb)


def spearman(a: list, b: list):
    return pearson(postos(a), postos(b)) if len(a) >= 3 else None


def p_permutacao(a: list, b: list, vezes: int = 10000, semente: int = 0):
    rho = spearman(a, b)
    if rho is None:
        return None
    pa = postos(a)
    pb = postos(b)
    sorteio = random.Random(semente)
    extremos = 0
    for _ in range(vezes):
        sorteio.shuffle(pb)
        r = pearson(pa, pb)
        if r is not None and abs(r) >= abs(rho) - 1e-12:
            extremos += 1
    return (extremos + 1) / (vezes + 1)
