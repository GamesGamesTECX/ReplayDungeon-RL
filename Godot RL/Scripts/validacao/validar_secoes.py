import argparse
import sys
from collections import Counter, defaultdict

import numpy as np

from Scripts import caminhos
from Scripts.metricas.calculo import definicoes as d
from Scripts.metricas.calculo import calcular_indicadores as ind
from Scripts.validacao import comparar_pessoas_agente as pa

COMMIT_EVENTO = "0fd6333"
COMMIT_MEDICAO = "37f1b96"
SEMENTES = (300, 304, 308, 312)
MEDICAO = caminhos.MEDICAO_37F1B96
PESSOAS = caminhos.PROJETO / "LOGS_EVENTO" / "extraido_2026-11-14" / "registros_do_evento" / "partidas"
GRUPO_DA_FONTE = {"jogo_livre": "pessoas", "pesquisa": "pessoas", "agente_treino": "agente"}
JEITO_DE_JOGAR = ("mortes_por_entrada", "tempo_por_celula", "espera_pct", "recuo_por_entrada", "pico_trauma")
DESENHO = ("perigo_ao_lado_pct", "coleta_pct")
COLUNAS_VEREDITO = ["grupo", "origem", "secao", "tipo", "sinal", "indicador", "valor", "faixa", "veredito",
                    "resolvidas", "mortes", "instavel", "vereditos_execucoes"]
COLUNAS_TIPOS = ["origem", "grupo", "tipo", "sinal", "secoes", "condiz", "neutra", "contraria", "outros"]
COLUNAS_ORDEM = ["indicador", "grupo_indicador", "secoes", "rho", "p", "rho_min_exec", "rho_max_exec", "pares",
                 "pares_concordam", "pares_discordam", "pares_min_exec", "pares_max_exec", "pares_acaso_max",
                 "pares_acaso_alcancam"]

SINAIS = (
    ("Transição", "quase nenhuma morte", "mortes_por_entrada", "baixo"),
    ("Transição", "pouca proximidade do perigo", "perigo_ao_lado_pct", "baixo"),
    ("Recompensa", "coleta alta", "coleta_pct", "alto"),
    ("Recompensa", "quase nenhuma morte", "mortes_por_entrada", "baixo"),
    ("Atraso", "muito tempo por célula", "tempo_por_celula", "alto"),
    ("Atraso", "pico de trauma alto", "pico_trauma", "alto"),
    ("Bifurcação", "recuo", "recuo_por_entrada", "alto"),
    ("Pressa", "pouco tempo por célula", "tempo_por_celula", "baixo"),
    ("Pressa", "pouca espera", "espera_pct", "baixo"),
    ("Pressa", "mortes por ameaça ou plataforma", "classe_principal", "enemy|trap|falling_platform"),
    ("Risco", "mortes em inimigos e armadilhas", "causa_principal", "enemy|trap"),
    ("Risco", "muita proximidade do perigo", "perigo_ao_lado_pct", "alto"),
)
OPOSTA = {"baixo": "alto", "alto": "baixo"}


def faixa(valor: float, regua: list) -> str:
    k = round(len(regua) / 3)
    if sum(x <= valor for x in regua) <= k:
        return "baixo"
    if sum(x >= valor for x in regua) <= k:
        return "alto"
    return "meio"


def sem_variacao(regua: list) -> bool:
    if not regua:
        return True
    return Counter(regua).most_common(1)[0][1] > len(regua) / 2


def veredito(valor, esperado: str, regua: list) -> str:
    if valor is None:
        return "sem dado"
    if sem_variacao(regua):
        return "sem variação"
    obtida = faixa(valor, regua)
    if obtida == esperado:
        return "condiz"
    if obtida == OPOSTA[esperado]:
        return "contraria"
    return "neutra"


def veredito_categoria(principal: str, mortes: int, esperado: str, minimo: int = 5) -> str:
    if mortes < minimo:
        return "sem leitura"
    return "condiz" if principal in esperado.split("|") else "contraria"


NUMERICOS = tuple(dict.fromkeys(s[2] for s in SINAIS if s[3] in OPOSTA))


def causa_principal(travessias: list) -> str:
    causas = Counter(t["causa"] or "?" for t in travessias if t["desfecho"] == "morte")
    return causas.most_common(1)[0][0] if causas else ""


def classe_principal(travessias: list) -> str:
    mortes = [t for t in travessias if t["desfecho"] == "morte"]
    mecanicas = Counter(t["mecanica"] or "?" for t in mortes)
    if not mecanicas:
        return ""
    principal = mecanicas.most_common(1)[0][0]
    if principal == "falling_platform":
        return principal
    causas = Counter(t["causa"] or "?" for t in mortes if (t["mecanica"] or "?") == principal)
    return causas.most_common(1)[0][0]


def tabela(travessias: list, origem: str, por_execucao: bool = False) -> dict:
    grupos = defaultdict(list)
    for t in travessias:
        grupo = GRUPO_DA_FONTE.get(t["fonte"])
        if grupo is None or t["origem"] != origem or t["modo"] != origem:
            continue
        if origem == "procedural" and grupo != "agente":
            continue
        chave = (grupo, t["semente_politica"], t["secao"]) if por_execucao else (grupo, t["secao"])
        grupos[chave].append(t)
    return {chave: {"tipo": ts[0]["tipo"], **d.agregar(ts), "causa_principal": causa_principal(ts),
                    "classe_principal": classe_principal(ts)}
            for chave, ts in grupos.items()}


def reguas(tab: dict, grupo: str, minimo: int) -> dict:
    validas = [v for (g, *_), v in tab.items() if g == grupo and v["resolvidas"] >= minimo]
    return {i: [v[i] for v in validas if v[i] is not None] for i in NUMERICOS}


def julgar(v: dict, indicador: str, esperado: str, regua: dict, min_mortes: int) -> tuple:
    if esperado in OPOSTA:
        valor = v[indicador]
        dado = valor is not None and not sem_variacao(regua[indicador])
        return valor, faixa(valor, regua[indicador]) if dado else "", veredito(valor, esperado, regua[indicador])
    return v[indicador], "", veredito_categoria(v[indicador], v["mortes"], esperado, min_mortes)


def vereditos(tab: dict, grupo: str, origem: str, regua: dict, minimo: int, min_mortes: int = 5) -> list:
    linhas = []
    for (g, secao), v in sorted(tab.items()):
        if g != grupo:
            continue
        base = {"grupo": grupo, "origem": origem, "secao": secao, "tipo": v["tipo"], "resolvidas": v["resolvidas"],
                "mortes": v["mortes"], "instavel": False, "valor": None, "faixa": ""}
        sinais = [s for s in SINAIS if s[0] == v["tipo"]]
        if not sinais:
            rotulo = "não validada" if v["tipo"] == "Escolha" else "tipo desconhecido"
            linhas.append({**base, "sinal": "", "indicador": "", "veredito": rotulo})
            continue
        for _, sinal, indicador, esperado in sinais:
            linha = {**base, "sinal": sinal, "indicador": indicador}
            if v["resolvidas"] < minimo:
                linha.update(valor=v[indicador], veredito="poucas travessias")
            else:
                valor, obtida, decisao = julgar(v, indicador, esperado, regua, min_mortes)
                linha.update(valor=valor, faixa=obtida, veredito=decisao)
            linhas.append(linha)
    return linhas


def marcar_instaveis(linhas: list, tab_exec: dict, regua: dict, min_mortes: int = 5) -> None:
    esperado_de = {(s[0], s[2]): s[3] for s in SINAIS}
    por_secao = defaultdict(list)
    for (g, semente, secao), v in sorted(tab_exec.items(), key=lambda kv: str(kv[0])):
        por_secao[(g, secao)].append((semente, v))
    for linha in linhas:
        linha["vereditos_execucoes"] = ""
        if linha["veredito"] not in ("condiz", "neutra", "contraria"):
            continue
        execucoes = por_secao.get((linha["grupo"], linha["secao"]), [])
        esperado = esperado_de[(linha["tipo"], linha["indicador"])]
        decisoes = [(semente, julgar(v, linha["indicador"], esperado, regua, min_mortes)[2]) for semente, v in execucoes]
        linha["vereditos_execucoes"] = " ".join(f"{semente}:{d}" for semente, d in decisoes)
        linha["instavel"] = len({d for _, d in decisoes}) > 1


def resumo_tipos(linhas: list) -> list:
    contas = defaultdict(Counter)
    for linha in linhas:
        chave = (linha["origem"], linha["grupo"], linha["tipo"], linha["sinal"])
        contas[chave]["secoes"] += 1
        decisao = linha["veredito"]
        contas[chave][decisao if decisao in ("condiz", "neutra", "contraria") else "outros"] += 1
    return [{"origem": o, "grupo": g, "tipo": t, "sinal": s, **{c: n[c] for c in COLUNAS_TIPOS[4:]}}
            for (o, g, t, s), n in sorted(contas.items())]


def pares_validos(a: dict, b: dict, secoes: list, indicador: str) -> tuple:
    pares = [(a[s][indicador], b[s][indicador]) for s in secoes
             if s in a and s in b and a[s][indicador] is not None and b[s][indicador] is not None]
    return [x for x, _ in pares], [y for _, y in pares]


def sinais_dos_pares(valores: list) -> np.ndarray:
    v = np.asarray(valores, dtype=float)
    return np.sign(v[:, None] - v[None, :])


def contar_pares(sa: np.ndarray, sb: np.ndarray) -> tuple:
    produto = (sa * sb)[np.triu_indices(len(sa), 1)]
    return int((produto > 0).sum()), int((produto < 0).sum())


def concordancia(a: list, b: list):
    if len(a) < 3:
        return None
    concordam, discordam = contar_pares(sinais_dos_pares(a), sinais_dos_pares(b))
    return concordam / (concordam + discordam) if concordam + discordam else None


def concordancia_ao_acaso(a: list, b: list, vezes: int, semente: int = 0) -> tuple:
    observada = concordancia(a, b)
    if observada is None:
        return None, None
    sa, sb = sinais_dos_pares(a), sinais_dos_pares(b)
    sorteio = np.random.default_rng(semente)
    maior, alcancam = 0.0, 0
    for _ in range(vezes):
        ordem = sorteio.permutation(len(b))
        concordam, discordam = contar_pares(sa, sb[ordem][:, ordem])
        fracao = concordam / (concordam + discordam) if concordam + discordam else 0.0
        maior = max(maior, fracao)
        alcancam += fracao >= observada - 1e-12
    return maior, alcancam


def baus_abertos(travessias: list, cat: dict, tipo: str) -> dict:
    saida = {}
    for grupo in ("agente", "pessoas"):
        ts = [t for t in travessias if GRUPO_DA_FONTE.get(t["fonte"]) == grupo and t["origem"] == "manual"
              and t["modo"] == "manual" and t["tipo"] == tipo and t["desfecho"] in ("saida", "morte")
              and cat.get(t["secao"], {}).get("baus", 0) > 0]
        abertos = sum(1 for t in ts if float(t["baus_abertos"] or 0) > 0)
        saida[grupo] = (abertos, len(ts), len({t["secao"] for t in ts}))
    return saida


def comparar_ordem(tab: dict, tab_exec: dict, indicadores: tuple, minimo: int, excluir: list, vezes: int) -> list:
    pessoas = {s: v for (g, s), v in tab.items() if g == "pessoas"}
    agente = {s: v for (g, s), v in tab.items() if g == "agente"}
    secoes = sorted(s for s in set(pessoas) & set(agente) - set(excluir)
                    if pessoas[s]["resolvidas"] >= minimo and agente[s]["resolvidas"] >= minimo)
    execucoes = defaultdict(dict)
    for (g, semente, s), v in tab_exec.items():
        if g == "agente":
            execucoes[semente][s] = v
    saida = []
    for indicador in indicadores:
        va, vb = pares_validos(pessoas, agente, secoes, indicador)
        rho = d.spearman(va, vb)
        por_exec = [d.spearman(*pares_validos(pessoas, e, secoes, indicador)) for _, e in sorted(execucoes.items())]
        por_exec = [r for r in por_exec if r is not None]
        pares_exec = [concordancia(*pares_validos(pessoas, e, secoes, indicador)) for _, e in sorted(execucoes.items())]
        pares_exec = [r for r in pares_exec if r is not None]
        concordam, discordam = contar_pares(sinais_dos_pares(va), sinais_dos_pares(vb)) if len(va) >= 3 else (0, 0)
        acaso_max, acaso_alcancam = concordancia_ao_acaso(va, vb, vezes)
        saida.append({"indicador": indicador,
                      "grupo_indicador": "jeito de jogar" if indicador in JEITO_DE_JOGAR else "desenho",
                      "secoes": len(va), "rho": rho, "p": d.p_permutacao(va, vb, vezes) if rho is not None else None,
                      "rho_min_exec": min(por_exec) if por_exec else None,
                      "rho_max_exec": max(por_exec) if por_exec else None,
                      "pares": concordancia(va, vb), "pares_concordam": concordam, "pares_discordam": discordam,
                      "pares_min_exec": min(pares_exec) if pares_exec else None,
                      "pares_max_exec": max(pares_exec) if pares_exec else None,
                      "pares_acaso_max": acaso_max, "pares_acaso_alcancam": acaso_alcancam})
    return saida


def brutos(modo: str) -> list:
    return [MEDICAO / f"gravar_registro_c3_37f1b96_{modo}_s{s}.json" for s in SEMENTES]


def ler_tudo(pasta_pessoas) -> tuple:
    partidas = ind.ler_eventos([str(pasta_pessoas)], COMMIT_EVENTO)
    print(f"partidas das pessoas lidas: {len(partidas)} em {pasta_pessoas}")
    problemas = ind.resumir_partidas(partidas)
    travessias = [t for p in partidas for t in p["travessias"]]
    cat = d.catalogo(COMMIT_MEDICAO)
    for caminho in brutos("manual") + brutos("procedural"):
        lido = ind.ler_registro_bruto(caminho, cat)
        if lido["build"] != f"treino_{COMMIT_MEDICAO}":
            raise SystemExit(f"REPROVADO: {caminho} saiu do binário {lido['build']!r}")
        travessias.extend(lido["travessias"])
        problemas.extend(f"{caminho}: {x}" for x in lido["defeitos"])
        print(f"  agente  {caminho.name}: travessias {len(lido['travessias'])}")
    return travessias, problemas


def contar(tab: dict, rotulo: str) -> None:
    for grupo in ("pessoas", "agente"):
        valores = [v for (g, *_), v in tab.items() if g == grupo]
        if valores:
            print(f"  {rotulo:<10} {grupo:<8} seções {len(valores):>3}  "
                  f"travessias terminadas {sum(v['resolvidas'] for v in valores)}")


def formatar(valor, casas: int = 2) -> str:
    return "—" if valor is None else f"{valor:.{casas}f}"


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Validação seção a seção: o veredito de cada sinal esperado (regra dos "
                                                 "terços) e a ordem das seções entre pessoas e agente.")
    parser.add_argument("--rotulo", required=True)
    parser.add_argument("--pessoas", default=str(PESSOAS), help=f"pasta dos registros das pessoas (padrão: {PESSOAS})")
    parser.add_argument("--min_resolvidas", type=int, default=10)
    parser.add_argument("--min_mortes", type=int, default=5)
    parser.add_argument("--permutacoes", type=int, default=10000)
    args = parser.parse_args()
    travessias, problemas = ler_tudo(args.pessoas)
    manual = tabela(travessias, "manual")
    manual_exec = tabela(travessias, "manual", por_execucao=True)
    gerada = tabela(travessias, "procedural")
    contar(manual, "manuais")
    contar(gerada, "geradas")
    regua_agente = reguas(manual, "agente", 0)
    regua_pessoas = reguas(manual, "pessoas", args.min_resolvidas)
    for nome, regua in (("agente", regua_agente), ("pessoas", regua_pessoas)):
        sem = [i for i, r in regua.items() if sem_variacao(r)]
        print(f"  régua {nome}: {len(regua['tempo_por_celula'])} seções; sem variação: {sem or 'nenhum indicador'}")
    linhas_agente = vereditos(manual, "agente", "manual", regua_agente, 0, args.min_mortes)
    marcar_instaveis(linhas_agente, manual_exec, regua_agente, args.min_mortes)
    linhas = (linhas_agente
              + vereditos(manual, "pessoas", "manual", regua_pessoas, args.min_resolvidas, args.min_mortes)
              + vereditos(gerada, "agente", "procedural", regua_agente, args.min_resolvidas, args.min_mortes))
    excluir = pa.secoes_diferentes(d.ler_do_git(COMMIT_EVENTO, d.MAPS_TSCN), d.ler_do_git(COMMIT_MEDICAO, d.MAPS_TSCN))
    print(f"  fora da comparação pessoas x agente (mapa diferente): {excluir or 'nenhuma'}")
    ordem = comparar_ordem(manual, manual_exec, JEITO_DE_JOGAR + DESENHO, args.min_resolvidas, excluir,
                           args.permutacoes)
    iguais, validas = pa.mecanica_em_comum(manual, "pessoas", "agente", args.min_mortes, excluir)
    print("\npessoas x agente (ordem das seções):")
    for r in ordem:
        print(f"  {r['indicador']:<20} {r['grupo_indicador']:<15} n {r['secoes']:>2}  rho {formatar(r['rho']):>6} "
              f"(execuções {formatar(r['rho_min_exec'])} a {formatar(r['rho_max_exec'])})  p {formatar(r['p'], 4)}")
        print(f"  {'':<20} {'':<15} pares concordam {formatar(r['pares'], 3)} ({r['pares_concordam']} de "
              f"{r['pares_concordam'] + r['pares_discordam']} sem empate; execuções {formatar(r['pares_min_exec'], 3)} a "
              f"{formatar(r['pares_max_exec'], 3)}); ao acaso, maior {formatar(r['pares_acaso_max'], 3)} em "
              f"{args.permutacoes} sorteios, {r['pares_acaso_alcancam']} alcançam")
    print(f"  mecânica principal igual: {iguais} de {validas} seções com >= {args.min_mortes} mortes nos dois grupos")
    cat = d.catalogo(COMMIT_MEDICAO)
    print("\nbaú aberto (travessias terminadas, só nas seções do tipo que têm baú):")
    for tipo in ("Escolha", "Recompensa"):
        contas = baus_abertos(travessias, cat, tipo)
        print("  " + f"{tipo:<11}" + "  ".join(f"{g} {a} de {n} em {s} seções" for g, (a, n, s) in contas.items()))
    ordem.append({"indicador": "mecanica_principal_igual", "grupo_indicador": "jeito de jogar", "secoes": validas,
                  "rho": iguais / validas if validas else None, "p": None, "rho_min_exec": None, "rho_max_exec": None})
    tipos = resumo_tipos(linhas)
    print("\nvereditos por tipo (condiz / neutra / contraria / outros):")
    for r in tipos:
        print(f"  {r['origem']:<10} {r['grupo']:<8} {r['tipo']:<11} {r['sinal']:<32} "
              f"{r['condiz']:>3} {r['neutra']:>3} {r['contraria']:>3} {r['outros']:>3}")
    saidas = ((linhas, COLUNAS_VEREDITO, f"validar_secoes_{args.rotulo}.csv"),
              (tipos, COLUNAS_TIPOS, f"validar_secoes_{args.rotulo}_tipos.csv"),
              (ordem, COLUNAS_ORDEM, f"validar_secoes_{args.rotulo}_pessoas_agente.csv"))
    for dados, colunas, nome in saidas:
        ind.gravar(dados, colunas, caminhos.VALIDACAO / nome)
    print(f"\narquivos: {', '.join(caminhos.relativo(caminhos.VALIDACAO / n) for _, _, n in saidas)}")
    if problemas:
        print(f"leitura: {len(problemas)} defeito(s) nos registros (acima); decidido em 15/11 usar todas as partidas")
    print("APROVADO")
    return 0


if __name__ == "__main__":
    sys.exit(main())
