import argparse
import json
import os
import re

from Scripts import caminhos

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap
from matplotlib.patches import Patch, Rectangle

from Scripts.album.desenhar_album_grade import DARK, KIND_STYLE
from Scripts.metricas.calculo.aplicar_regua import cell_kind

PADRAO_JSON = os.path.join(os.environ.get("APPDATA", ""), "Godot", "app_userdata", "ReplayDungeon (4.2) - RL Agent",
                           "probe_canais_album.json")
DECISOES_NO_HORIZONTE = 5
ENTRAR = {-1.0: ("#555555", "×", "nao entra"), -0.5: ("#7f7f3f", "G", "golem que se mexe (empurra)"), 0.0: ("#1a1a1a", "", "buraco"),
          0.5: ("#c8a165", "P", "plataforma que desaba"), 1.0: ("#d9d9d9", "", "chao")}
MATA = {0.0: ("#f7f7f7", "", "nunca"), 0.5: ("#ff66ff", "½", "um perigo aparece ali em algum momento"),
        1.0: ("#d62728", "X", "mata agora ou na proxima decisao")}
GANHO = {-1.0: ("#9467bd", "W", "teia (perde)"), 0.0: ("#f7f7f7", "", "nada"), 1.0: ("#ffbf00", "$", "moeda / bau que paga")}
TEMPO = LinearSegmentedColormap.from_list("tempo", ["#7f0000", "#ef6548", "#fdd49e", "#ffffff"])
ESCUROS = {"#555555", "#1a1a1a", "#d62728", "#9467bd", "#7f0000"}


def _quadrado(ax, linha: int, coluna: int, cor: str, texto: str, tamanho: float) -> None:
    ax.add_patch(Rectangle((coluna, linha), 1, 1, facecolor=cor, edgecolor="#777777", linewidth=0.4))
    if texto:
        ax.text(coluna + 0.5, linha + 0.5, texto, ha="center", va="center", fontsize=tamanho,
                color="white" if cor in ESCUROS else "black", fontweight="bold")


def _categoria(tabela: dict, valor: float) -> tuple:
    chave = min(tabela, key=lambda k: abs(k - valor))
    return tabela[chave]


def _grade(ax, valores: list, largura: int, frente: int, desenhar, titulo: str) -> None:
    altura = len(valores) // largura
    for indice, valor in enumerate(valores):
        linha, coluna = divmod(indice, largura)
        desenhar(ax, linha, coluna, valor)
    ax.add_patch(Rectangle((largura // 2 + 0.05, frente + 0.05), 0.9, 0.9, fill=False, edgecolor="#0057b7", linewidth=2.2))
    ax.set_xlim(0, largura)
    ax.set_ylim(altura, 0)
    ax.set_aspect("equal")
    ax.axis("off")
    ax.set_title(titulo, fontsize=8)


def _unico(ax, linha, coluna, valor):
    tipo = cell_kind(valor, -1.0)
    cor = KIND_STYLE.get(tipo, ("#ffffff", "?", tipo))[0]
    ax.add_patch(Rectangle((coluna, linha), 1, 1, facecolor=cor, edgecolor="#777777", linewidth=0.4))
    if valor != 0.0:
        ax.text(coluna + 0.5, linha + 0.5, f"{valor:+.2f}".replace("+", "").replace("0.", ".").replace(".", ","),
                ha="center", va="center", fontsize=4.6, color="white" if tipo in DARK else "black")


def _entrar(ax, linha, coluna, valor):
    cor, letra, _ = _categoria(ENTRAR, valor)
    _quadrado(ax, linha, coluna, cor, letra, 6)


def _mata(ax, linha, coluna, valor):
    cor, letra, _ = _categoria(MATA, valor)
    _quadrado(ax, linha, coluna, cor, letra, 6)


def _tempo(ax, linha, coluna, valor):
    valor = float(valor)
    cor = matplotlib.colors.to_hex(TEMPO(valor))
    texto = f"{valor * DECISOES_NO_HORIZONTE:.1f}".replace(".", ",") if valor < 1.0 else ""
    ax.add_patch(Rectangle((coluna, linha), 1, 1, facecolor=cor, edgecolor="#777777", linewidth=0.4))
    if texto:
        ax.text(coluna + 0.5, linha + 0.5, texto, ha="center", va="center", fontsize=5.2,
                color="white" if valor < 0.35 else "black")


def _ganho(ax, linha, coluna, valor):
    cor, letra, _ = _categoria(GANHO, valor)
    _quadrado(ax, linha, coluna, cor, letra, 6)


def _desenhar(instantaneo: dict, secao: str, caminho: str) -> None:
    largura = instantaneo["largura"]
    frente = instantaneo["frente"]
    celulas = len(instantaneo["vision"])
    canais = instantaneo["channels"]
    blocos = [canais[c * celulas:(c + 1) * celulas] for c in range(4)]
    fig, eixos = plt.subplots(1, 5, figsize=(11.5, 6.4))
    _grade(eixos[0], instantaneo["vision"], largura, frente, _unico, "numero unico\n(candidato 1, obs v8)")
    _grade(eixos[1], blocos[0], largura, frente, _entrar, "canal 1: entrar")
    _grade(eixos[2], blocos[1], largura, frente, _mata, "canal 2: mata")
    _grade(eixos[3], blocos[2], largura, frente, _tempo, "canal 3: tempo\n(decisoes ate mudar)")
    _grade(eixos[4], blocos[3], largura, frente, _ganho, "canal 4: ganho")
    legenda = ([Patch(facecolor=c, edgecolor="#777777", label=f"entrar: {n}") for c, _, n in ENTRAR.values()]
               + [Patch(facecolor=c, edgecolor="#777777", label=f"mata: {n}") for c, _, n in MATA.values()]
               + [Patch(facecolor=matplotlib.colors.to_hex(TEMPO(0.0)), label="tempo: muda agora"),
                  Patch(facecolor=matplotlib.colors.to_hex(TEMPO(0.5)), label="tempo: 2,5 decisoes"),
                  Patch(facecolor="#ffffff", edgecolor="#777777", label="tempo: 5+ ou nunca")]
               + [Patch(facecolor=c, edgecolor="#777777", label=f"ganho: {n}") for c, _, n in GANHO.values() if n != "nada"]
               + [Patch(facecolor="white", edgecolor="#0057b7", linewidth=2, label="centro da janela (a mecanica; no anel e no trilho, o centro deles)")])
    fig.legend(handles=legenda, loc="lower center", ncol=5, fontsize=6.5, frameon=False)
    x, z = instantaneo["celula"]
    legenda_imagem = instantaneo.get("legenda", "")
    fig.suptitle(f"{instantaneo['rotulo']}\n{legenda_imagem}\n{secao} · celula do centro ({x}, {z}) · frente do agente para cima",
                 fontsize=9)
    fig.tight_layout(rect=(0, 0.1, 1, 0.9))
    fig.savefig(caminho, dpi=120)
    plt.close(fig)


def _slug(texto: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]+", "-", texto).strip("-")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("json", nargs="?", default=PADRAO_JSON)
    parser.add_argument("--saida", default=os.path.join(caminhos.ALBUM, "canais_c2"))
    args = parser.parse_args()
    with open(args.json, encoding="utf-8") as arquivo:
        bruto = json.load(arquivo)
    os.makedirs(args.saida, exist_ok=True)
    for nome in os.listdir(args.saida):
        if nome.endswith(".png"):
            os.remove(os.path.join(args.saida, nome))
    for n, instantaneo in enumerate(sorted(bruto["instantaneos"], key=lambda i: i.get("ordem", 0)), start=1):
        caminho = os.path.join(args.saida, f"{n:02d}_{_slug(instantaneo['rotulo'])}.png")
        _desenhar(instantaneo, bruto["secao"], caminho)
        print(caminho)


if __name__ == "__main__":
    main()
