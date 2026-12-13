import argparse
import sys
from collections import defaultdict

from Scripts import caminhos
from Scripts.metricas.calculo import definicoes as d
from Scripts.metricas.calculo import calcular_indicadores as ind

RAIZ = d.PASTA.parent
PESSOAS_PADRAO = RAIZ / "build_evento" / "registros_do_evento" / "partidas"
AGENTE_PADRAO = RAIZ / "_medicoes" / "agente_evento_j_2026-11-11" / "registros_do_evento" / "partidas"
PARES = (("jogo_livre", "agente_evento"), ("pesquisa", "agente_evento"), ("jogo_livre", "pesquisa"))
PARES_BRUTO = (("jogo_livre", "agente_treino"), ("pesquisa", "agente_treino"), ("agente_evento", "agente_treino"))
LIMIARES = (1, 5, 10, 20, 30)
COLUNAS_ORDEM = ["par", "indicador", "secao", "tipo", "valor_a", "valor_b", "posto_a", "posto_b", "resolvidas_a",
                 "resolvidas_b"]
COLUNAS_RESUMO = ["par", "indicador", "secoes", "rho_spearman", "p_permutacao", "min_resolvidas"]


def tabela_por_grupo(travessias: list) -> dict:
    grupos = defaultdict(list)
    for t in travessias:
        if t["modo"] == "manual" and t["origem"] == "manual":
            grupos[(t["fonte"], t["secao"])].append(t)
    return {chave: {"tipo": ts[0]["tipo"], **d.agregar(ts)} for chave, ts in grupos.items()}


def secoes_elegiveis(tabela: dict, a: str, b: str, minimo: int, excluir=()) -> list:
    nomes = ({s for f, s in tabela if f == a} & {s for f, s in tabela if f == b}) - set(excluir)
    return sorted(s for s in nomes if tabela[(a, s)]["resolvidas"] >= minimo and tabela[(b, s)]["resolvidas"] >= minimo)


def celulas_das_secoes(texto_tscn: str) -> dict:
    saida = {}
    for nome, corpo in d.GRIDMAP_RE.findall(texto_tscn):
        achado = d.CELULAS_RE.search(corpo)
        saida[nome] = sorted(d.decodificar_celulas(achado.group(1))) if achado else []
    return saida


def secoes_diferentes(texto_a: str, texto_b: str) -> list:
    a = celulas_das_secoes(texto_a)
    b = celulas_das_secoes(texto_b)
    return sorted(s for s in set(a) | set(b) if a.get(s) != b.get(s))


def ler_brutos(caminhos: list, cat: dict, commit: str) -> tuple:
    travessias = []
    problemas = []
    for caminho in caminhos:
        lido = ind.ler_registro_bruto(caminho, cat)
        if lido["build"] != f"treino_{commit}":
            raise SystemExit(f"REPROVADO: {caminho} saiu do binário {lido['build']!r}, e o catálogo é do commit {commit}")
        travessias.extend(lido["travessias"])
        problemas.extend(f"{caminho}: {defeito}" for defeito in lido["defeitos"])
        print(f"  agente_treino  semente {lido['semente']}: travessias {len(lido['travessias'])}")
    return travessias, problemas


def comparar(tabela: dict, a: str, b: str, minimo: int, vezes: int, excluir=()) -> tuple:
    elegiveis = secoes_elegiveis(tabela, a, b, minimo, excluir)
    resumo = []
    ordem = []
    for chave, _ in d.INDICADORES:
        pares = [(s, tabela[(a, s)][chave], tabela[(b, s)][chave]) for s in elegiveis
                 if tabela[(a, s)][chave] is not None and tabela[(b, s)][chave] is not None]
        va = [x for _, x, _ in pares]
        vb = [y for _, _, y in pares]
        rho = d.spearman(va, vb)
        resumo.append({"par": f"{a} x {b}", "indicador": chave, "secoes": len(pares), "rho_spearman": rho,
                       "p_permutacao": d.p_permutacao(va, vb, vezes) if rho is not None else None,
                       "min_resolvidas": minimo})
        for (s, x, y), pa, pb in zip(pares, d.postos(va), d.postos(vb)):
            ordem.append({"par": f"{a} x {b}", "indicador": chave, "secao": s, "tipo": tabela[(a, s)]["tipo"],
                          "valor_a": x, "valor_b": y, "posto_a": pa, "posto_b": pb,
                          "resolvidas_a": tabela[(a, s)]["resolvidas"], "resolvidas_b": tabela[(b, s)]["resolvidas"]})
    return elegiveis, resumo, ordem


def mecanica_em_comum(tabela: dict, a: str, b: str, minimo: int, excluir=()) -> tuple:
    nomes = ({s for f, s in tabela if f == a} & {s for f, s in tabela if f == b}) - set(excluir)
    validas = [s for s in nomes if tabela[(a, s)]["mortes"] >= minimo and tabela[(b, s)]["mortes"] >= minimo]
    iguais = [s for s in validas if tabela[(a, s)]["mecanica_principal"] == tabela[(b, s)]["mecanica_principal"]]
    return len(iguais), len(validas)


def formatar(valor, casas: int = 2) -> str:
    return "—" if valor is None else f"{valor:.{casas}f}"


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Comparação pessoas x agente por seção: indicadores por seção e por "
                                                 "grupo e a ordem das seções em cada indicador (rho de Spearman).")
    parser.add_argument("--pessoas", action="append", default=None,
                        help=f"pasta com os registros das pessoas, em qualquer nível (padrão: {PESSOAS_PADRAO})")
    parser.add_argument("--agente", action="append", default=None,
                        help=f"pasta com os registros do agente no build do evento (padrão: {AGENTE_PADRAO})")
    parser.add_argument("--min_resolvidas", type=int, default=10,
                        help="mínimo de travessias resolvidas por seção nos dois grupos (proposta; não decidido)")
    parser.add_argument("--min_mortes", type=int, default=5, help="mínimo de mortes por seção para comparar a mecânica")
    parser.add_argument("--permutacoes", type=int, default=10000)
    parser.add_argument("--commit", default=None, help="commit do jogo, se o build do registro não for conhecido")
    parser.add_argument("--bruto", action="append", default=[],
                        help="registro bruto do gravar_registro.py (--dump_raw), lido como o grupo agente_treino")
    parser.add_argument("--commit_bruto", default=None, help="commit do jogo do binário do registro bruto")
    parser.add_argument("--rotulo", default="evento_j", help="nome dos arquivos de saída em resultados/validacao/")
    args = parser.parse_args()
    if args.bruto and not args.commit_bruto:
        raise SystemExit("REPROVADO: --bruto pede --commit_bruto, o commit do binário em que a medição rodou")
    raizes = [str(p) for p in (args.pessoas or [PESSOAS_PADRAO])] + [str(p) for p in (args.agente or [AGENTE_PADRAO])]
    partidas = ind.ler_eventos(raizes, args.commit)
    print(f"partidas lidas: {len(partidas)} em {len(raizes)} pasta(s)")
    problemas = ind.resumir_partidas(partidas)
    travessias = [t for p in partidas for t in p["travessias"]]
    excluidas = []
    if args.bruto:
        brutas, defeitos = ler_brutos(args.bruto, d.catalogo(args.commit_bruto), args.commit_bruto)
        travessias.extend(brutas)
        problemas.extend(defeitos)
        commits_evento = sorted({args.commit or d.COMMIT_DO_BUILD.get(str(p["sessao"].get("build_id"))) for p in partidas}
                                - {None})
        mapa_bruto = d.ler_do_git(args.commit_bruto, d.MAPS_TSCN)
        excluidas = sorted({s for c in commits_evento for s in secoes_diferentes(d.ler_do_git(c, d.MAPS_TSCN), mapa_bruto)})
        print(f"seções com mapa diferente entre o jogo do evento ({', '.join(commits_evento)}) e o da medição "
              f"({args.commit_bruto}), fora das comparações com agente_treino: {excluidas or 'nenhuma'}")
    fora = [t for t in travessias if t["modo"] == "procedural"]
    print(f"travessias: {len(travessias)}; fora da comparação por serem de partida procedural: {len(fora)} "
          f"(de {len({t['partida'] for t in fora})} partida(s))")
    tabela = tabela_por_grupo(travessias)
    linhas_secao = [{"fonte": f, "secao": s, "origem": "manual", **v} for (f, s), v in
                    sorted(tabela.items(), key=lambda kv: (ind.chave_fonte(kv[0][0]), kv[0][1]))]
    ind.gravar(travessias, ind.COLUNAS, caminhos.VALIDACAO / f"comparar_pessoas_agente_{args.rotulo}_travessias.csv")
    ind.gravar(linhas_secao, ind.COLUNAS_SECAO, caminhos.VALIDACAO / f"comparar_pessoas_agente_{args.rotulo}_secoes.csv")
    fontes = sorted({f for f, _ in tabela}, key=ind.chave_fonte)
    for f in fontes:
        secoes = [s for g, s in tabela if g == f]
        resolvidas = sum(tabela[(f, s)]["resolvidas"] for s in secoes)
        print(f"  {f:<14} seções manuais com travessia: {len(secoes):>2}; travessias resolvidas: {resolvidas}")
    resumo_total = []
    ordem_total = []
    for a, b in PARES + (PARES_BRUTO if args.bruto else ()):
        if a not in fontes or b not in fontes:
            print(f"\n{a} x {b}: sem dados de um dos grupos")
            continue
        excluir = excluidas if "agente_treino" in (a, b) else []
        contagem = ", ".join(f">={m}: {len(secoes_elegiveis(tabela, a, b, m, excluir))}" for m in LIMIARES)
        print(f"\n{a} x {b}: seções elegíveis por mínimo de resolvidas nos dois grupos: {contagem}"
              + (f" (sem {', '.join(excluir)})" if excluir else ""))
        elegiveis, resumo, ordem = comparar(tabela, a, b, args.min_resolvidas, args.permutacoes, excluir)
        print(f"  com mínimo {args.min_resolvidas}: {len(elegiveis)} seção(ões)")
        for r in resumo:
            print(f"    {r['indicador']:<20} n {r['secoes']:>2}  rho {formatar(r['rho_spearman']):>6}  "
                  f"p {formatar(r['p_permutacao'], 4):>7}")
        iguais, validas = mecanica_em_comum(tabela, a, b, args.min_mortes, excluir)
        print(f"    mecânica principal igual: {iguais} de {validas} seção(ões) com >= {args.min_mortes} mortes nos dois grupos")
        resumo.append({"par": f"{a} x {b}", "indicador": "mecanica_principal_igual", "secoes": validas,
                       "rho_spearman": None if not validas else iguais / validas, "p_permutacao": None,
                       "min_resolvidas": args.min_mortes})
        resumo_total.extend(resumo)
        ordem_total.extend(ordem)
    ind.gravar(ordem_total, COLUNAS_ORDEM, caminhos.VALIDACAO / f"comparar_pessoas_agente_{args.rotulo}_ordem.csv")
    ind.gravar(resumo_total, COLUNAS_RESUMO, caminhos.VALIDACAO / f"comparar_pessoas_agente_{args.rotulo}_resumo.csv")
    print(f"\narquivos: {caminhos.relativo(caminhos.VALIDACAO)}/comparar_pessoas_agente_{args.rotulo}_"
          "(travessias, secoes, ordem, resumo).csv")
    if problemas:
        print(f"REPROVADO: {len(problemas)} problema(s) de leitura (acima)")
        return 1
    print("APROVADO: leitura sem defeito; os totais de cada partida batem com as travessias")
    return 0


if __name__ == "__main__":
    sys.exit(main())
