import sys

from Scripts.metricas.calculo import calcular_indicadores as ind
from Scripts.validacao import comparar_pessoas_agente as pa
from Scripts.validacao import validar_secoes as vs

falhas = []
R = [1, 2, 3, 4, 5, 6, 7, 8, 9]
E = [0, 0, 0, 0, 5, 6, 7, 8, 9]
SEM_VARIACAO = [0, 0, 0, 0, 0, 1, 2, 3, 4]


def conferir(nome: str, obtido, esperado, tolerancia: float = 1e-3) -> None:
    if isinstance(esperado, float) and obtido is not None:
        certo = abs(obtido - esperado) <= tolerancia
    else:
        certo = obtido == esperado
    print(f"  [{'OK' if certo else 'FALHOU'}] {nome}: {obtido!r} (esperado {esperado!r})")
    if not certo:
        falhas.append(nome)


def testar_faixas() -> None:
    conferir("faixa 3", vs.faixa(3, R), "baixo")
    conferir("faixa 4", vs.faixa(4, R), "meio")
    conferir("faixa 6", vs.faixa(6, R), "meio")
    conferir("faixa 7", vs.faixa(7, R), "alto")
    conferir("fora da lista abaixo", vs.faixa(0.5, R), "baixo")
    conferir("fora da lista acima", vs.faixa(10, R), "alto")
    conferir("entre 3 e 4", vs.faixa(3.5, R), "baixo")
    conferir("entre 4 e 5", vs.faixa(4.5, R), "meio")
    conferir("empate cruza a fronteira", vs.faixa(0, E), "meio")
    conferir("empate sem variação: não", vs.sem_variacao(E), False)
    conferir("empate sem variação: sim", vs.sem_variacao(SEM_VARIACAO), True)


def testar_vereditos() -> None:
    conferir("condiz", vs.veredito(2, "baixo", R), "condiz")
    conferir("contraria", vs.veredito(8, "baixo", R), "contraria")
    conferir("neutra", vs.veredito(5, "alto", R), "neutra")
    conferir("sem dado", vs.veredito(None, "alto", R), "sem dado")
    conferir("sem variação", vs.veredito(0, "alto", SEM_VARIACAO), "sem variação")
    conferir("mecânica condiz", vs.veredito_categoria("falling_platform", 6, "falling_platform"), "condiz")
    conferir("mecânica contraria", vs.veredito_categoria("void", 6, "falling_platform"), "contraria")
    conferir("mecânica sem leitura", vs.veredito_categoria("falling_platform", 4, "falling_platform"), "sem leitura")
    conferir("causa enemy", vs.veredito_categoria("enemy", 5, "enemy|trap"), "condiz")
    conferir("causa trap", vs.veredito_categoria("trap", 5, "enemy|trap"), "condiz")
    pressa = [s[3] for s in vs.SINAIS if s[0] == "Pressa" and s[2] == "classe_principal"][0]
    conferir("Pressa: inimigo condiz", vs.veredito_categoria("enemy", 5, pressa), "condiz")
    conferir("Pressa: armadilha condiz", vs.veredito_categoria("trap", 5, pressa), "condiz")
    conferir("Pressa: plataforma condiz", vs.veredito_categoria("falling_platform", 5, pressa), "condiz")
    conferir("Pressa: buraco contraria", vs.veredito_categoria("fall", 5, pressa), "contraria")
    conferir("Pressa: trauma contraria", vs.veredito_categoria("trauma", 5, pressa), "contraria")
    mortes_de = lambda n, mecanica, causa: bloco(n, "agente_treino", "S", "Pressa", desfecho="morte", mecanica=mecanica,
                                                 causa=causa)
    conferir("classe: armadilha", vs.classe_principal(mortes_de(3, "spike", "trap") + mortes_de(2, "void", "fall")), "trap")
    conferir("classe: inimigo", vs.classe_principal(mortes_de(2, "bat_circle", "enemy") + mortes_de(1, "void", "fall")),
             "enemy")
    conferir("classe: plataforma", vs.classe_principal(mortes_de(3, "falling_platform", "fall")
                                                       + mortes_de(2, "void", "fall")), "falling_platform")
    conferir("classe: buraco", vs.classe_principal(mortes_de(3, "void", "fall") + mortes_de(2, "spike", "trap")), "fall")
    conferir("classe: sem mortes", vs.classe_principal(bloco(2, "agente_treino", "S", "Pressa")), "")
    conferir("sinais", len(vs.SINAIS), 12)
    conferir("Escolha sem sinal", [s for s in vs.SINAIS if s[0] == "Escolha"], [])


def trav(fonte: str, secao: str, tipo: str, segundos: float = 1.0, desfecho: str = "saida", semente="",
         modo: str = "manual", origem: str = "manual", **campos) -> dict:
    return ind.nova_travessia(fonte=fonte, modo=modo, origem=origem, tipo=tipo, secao=secao, desfecho=desfecho,
                              segundos=segundos, celulas_avancadas=1, semente_politica=semente, **campos)


def bloco(n: int, *args, **kwargs) -> list:
    return [trav(*args, **kwargs) for _ in range(n)]


def testar_grupos() -> None:
    ts = (bloco(3, "jogo_livre", "[RISK]Section_1", "Risco") + bloco(2, "pesquisa", "[RISK]Section_1", "Risco")
          + bloco(4, "agente_evento", "[RISK]Section_1", "Risco")
          + bloco(3, "jogo_livre", "[RISK]Section_2", "Risco", modo="procedural")
          + bloco(3, "jogo_livre", "ProceduralSection_1_risco", "Risco", modo="procedural", origem="procedural")
          + bloco(2, "jogo_livre", "Base", "Área inicial", origem="area_inicial"))
    manual = vs.tabela(ts, "manual")
    conferir("pessoas somam livre e pesquisa", manual[("pessoas", "[RISK]Section_1")]["resolvidas"], 5)
    conferir("agente do evento fora", [k for k in manual if k[0] not in ("pessoas", "agente")], [])
    conferir("seção manual de partida procedural fora", ("pessoas", "[RISK]Section_2") in manual, False)
    conferir("Base fora", ("pessoas", "Base") in manual, False)
    conferir("procedural das pessoas fora", vs.tabela(ts, "procedural"), {})


def testar_geradas() -> None:
    ts = (bloco(2, "agente_treino", "ProceduralSection_3_rush_s12", "Pressa", modo="procedural", origem="procedural")
          + bloco(2, "agente_treino", "ProceduralSection_3_rush_s47", "Pressa", modo="procedural", origem="procedural"))
    conferir("geradas por semente separadas", len(vs.tabela(ts, "procedural")), 2)


def testar_minimo() -> None:
    ts = (bloco(9, "jogo_livre", "[REWARD]Section_9", "Recompensa", itens_pegos=1, itens_alcancados=2)
          + bloco(10, "jogo_livre", "[REWARD]Section_10", "Recompensa", itens_pegos=1, itens_alcancados=2)
          + bloco(10, "jogo_livre", "[REWARD]Section_11", "Recompensa"))
    tab = vs.tabela(ts, "manual")
    regua = vs.reguas(tab, "pessoas", 10)
    conferir("régua da coleta sem None e sem a de 9", regua["coleta_pct"], [50.0])
    linhas = vs.vereditos(tab, "pessoas", "manual", regua, 10)
    por = {(l["secao"], l["indicador"]): l["veredito"] for l in linhas}
    conferir("9 resolvidas", por[("[REWARD]Section_9", "coleta_pct")], "poucas travessias")
    conferir("10 resolvidas recebe veredito", por[("[REWARD]Section_10", "mortes_por_entrada")] != "poucas travessias", True)
    conferir("coleta None", por[("[REWARD]Section_11", "coleta_pct")], "sem dado")


def testar_escolha() -> None:
    tab = vs.tabela(bloco(10, "agente_treino", "[CHOICE]Section_5", "Escolha"), "manual")
    linhas = vs.vereditos(tab, "agente", "manual", vs.reguas(tab, "agente", 0), 0)
    conferir("Escolha não validada", [l["veredito"] for l in linhas], ["não validada"])


def tabela_de_tempos(tempos_pessoas: list, tempos_agente: dict) -> tuple:
    ts = []
    for i, t in enumerate(tempos_pessoas):
        ts += bloco(10, "jogo_livre", f"[DELAY]Section_{i}", "Atraso", segundos=t)
    for semente, tempos in tempos_agente.items():
        for i, t in enumerate(tempos):
            ts += bloco(10, "agente_treino", f"[DELAY]Section_{i}", "Atraso", segundos=t, semente=semente)
    return vs.tabela(ts, "manual"), vs.tabela(ts, "manual", por_execucao=True)


def testar_instavel() -> None:
    tab, tab_exec = tabela_de_tempos([1, 2, 3, 4, 5, 6, 7, 8, 9],
                                     {300: [1, 2, 3, 4, 5, 6, 7, 8, 9], 304: [9, 2, 3, 4, 5, 6, 7, 8, 1]})
    regua = vs.reguas(tab, "agente", 0)
    linhas = vs.vereditos(tab, "agente", "manual", regua, 0)
    vs.marcar_instaveis(linhas, tab_exec, regua)
    por = {(l["secao"], l["indicador"]): l["instavel"] for l in linhas}
    conferir("seção que troca de terço entre execuções", por[("[DELAY]Section_0", "tempo_por_celula")], True)
    conferir("seção que fica no mesmo terço", por[("[DELAY]Section_4", "tempo_por_celula")], False)
    execucoes = {(l["secao"], l["indicador"]): l["vereditos_execucoes"] for l in linhas}
    conferir("esperado pelo tipo (Atraso: tempo alto)", execucoes[("[DELAY]Section_7", "tempo_por_celula")],
             "300:condiz 304:condiz")


def testar_ordem_igual() -> None:
    tab, tab_exec = tabela_de_tempos([1, 2, 3, 4, 5], {300: [2, 1, 3, 5, 4], 304: [5, 4, 3, 2, 1]})
    nova = {r["indicador"]: r for r in vs.comparar_ordem(tab, tab_exec, ("tempo_por_celula",), 10, [], 200)}
    _, antiga, _ = pa.comparar(tab, "pessoas", "agente", 10, 200)
    antiga = {r["indicador"]: r for r in antiga}
    conferir("rho igual ao do pessoas_agente", nova["tempo_por_celula"]["rho"], antiga["tempo_por_celula"]["rho_spearman"])
    conferir("rho mínimo entre execuções", nova["tempo_por_celula"]["rho_min_exec"], -1.0)
    conferir("rho máximo entre execuções", nova["tempo_por_celula"]["rho_max_exec"], 0.8)
    conferir("grupo do indicador", nova["tempo_por_celula"]["grupo_indicador"], "jeito de jogar")


def testar_pares() -> None:
    conferir("pares: mesma ordem", vs.concordancia([1, 2, 3, 4], [10, 20, 30, 40]), 1.0)
    conferir("pares: ordem invertida", vs.concordancia([1, 2, 3, 4], [4, 3, 2, 1]), 0.0)
    conferir("pares: uma troca em seis pares", vs.concordancia([1, 2, 3, 4], [2, 1, 3, 4]), 5 / 6)
    conferir("pares: empate fica fora da conta", vs.concordancia([1, 2, 3], [1, 1, 2]), 1.0)
    conferir("pares: contagem com empate", vs.contar_pares(vs.sinais_dos_pares([1, 2, 3]), vs.sinais_dos_pares([1, 1, 2])),
             (2, 0))
    maior, alcancam = vs.concordancia_ao_acaso(list(range(30)), list(range(30)), 500)
    conferir("acaso: nenhum sorteio alcança a ordem idêntica de 30 seções", alcancam, 0)
    conferir("acaso: o maior sorteio fica abaixo de 1", maior < 1.0, True)
    tab, tab_exec = tabela_de_tempos([1, 2, 3, 4, 5], {300: [2, 1, 3, 5, 4], 304: [5, 4, 3, 2, 1]})
    r = vs.comparar_ordem(tab, tab_exec, ("tempo_por_celula",), 10, [], 200)[0]
    conferir("pares: mínimo entre execuções (304 invertida)", r["pares_min_exec"], 0.0)
    conferir("pares: máximo entre execuções (300, duas trocas em dez pares)", r["pares_max_exec"], 0.8)


def testar_excluir() -> None:
    ts = []
    for i in range(1, 12):
        ts += bloco(10, "jogo_livre", f"[RISK]Section_{i}", "Risco", segundos=i)
        ts += bloco(10, "agente_treino", f"[RISK]Section_{i}", "Risco", segundos=i, semente=300)
    tab = vs.tabela(ts, "manual")
    tab_exec = vs.tabela(ts, "manual", por_execucao=True)
    r = vs.comparar_ordem(tab, tab_exec, ("tempo_por_celula",), 10, ["[RISK]Section_11"], 200)[0]
    conferir("Section_11 fora da comparação", r["secoes"], 10)
    linhas = vs.vereditos(tab, "agente", "manual", vs.reguas(tab, "agente", 0), 0)
    conferir("Section_11 nos vereditos", any(l["secao"] == "[RISK]Section_11" for l in linhas), True)


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    testar_faixas()
    testar_vereditos()
    testar_grupos()
    testar_geradas()
    testar_minimo()
    testar_escolha()
    testar_instavel()
    testar_ordem_igual()
    testar_pares()
    testar_excluir()
    if falhas:
        print(f"\nREPROVADO: {len(falhas)} conferência(s) falharam: {falhas}")
        return 1
    print("\nAPROVADO: os terços, os empates e os vereditos dão a resposta conhecida")
    return 0


if __name__ == "__main__":
    sys.exit(main())
