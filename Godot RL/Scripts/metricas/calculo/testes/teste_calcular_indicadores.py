import copy
import csv
import json
import os
import sys
import tempfile
from collections import Counter

from Scripts.metricas.calculo import definicoes as d
from Scripts.metricas.calculo import calcular_indicadores as ind
from Scripts.validacao import comparar_pessoas_agente as pa
from Scripts.metricas.calculo import conferir_partidas_evento as vle

HZ = 60
A = "[TRANS]Section_A"
B = "[RISK]Section_B"
C = "[DELAY]Section_C"
CAT = {
    "Base": {"categoria": "TRANSITION", "profundidade": 3, "itens_por_fileira": Counter({1: 1}), "baus": 0},
    A: {"categoria": "TRANSITION", "profundidade": 4, "itens_por_fileira": Counter({0: 1, 2: 1, 3: 1}), "baus": 0},
    B: {"categoria": "RISK", "profundidade": 5, "itens_por_fileira": Counter({1: 1, 2: 1, 4: 2}), "baus": 0},
    C: {"categoria": "DELAY", "profundidade": 6, "itens_por_fileira": Counter(), "baus": 0},
}
PASSOS_1 = [(15, "Base", 1, -2, -3, ""), (39, "Base", 2, -3, -4, ""), (63, A, 3, -4, -5, ""), (87, A, 4, -5, -6, ""),
            (111, A, 3, -6, -5, ""), (135, A, 4, -5, -6, ""), (231, A, 5, -6, -7, ""), (255, A, 6, -7, -8, ""),
            (303, B, 7, -8, -9, ""), (327, B, 8, -9, -10, ""), (351, B, 9, -10, -11, "")]
PASSOS_2 = [(470, "Base", 1, -2, -3, ""), (494, "Base", 2, -3, -4, ""), (518, B, 3, -4, -5, ""), (542, B, 4, -5, -6, ""),
            (566, B, 3, -6, -5, "pusher"), (590, B, 4, -5, -6, ""), (614, B, 5, -6, -7, ""), (638, B, 6, -7, -8, ""),
            (662, B, 7, -8, -9, ""), (686, C, 8, -9, -10, ""), (710, C, 9, -10, -11, ""), (734, C, 10, -11, -12, "")]
SONDAS = {72: [0, 0, 0, -1, 0, 0], 96: [0, -0.8, 0, 0, 0, 0], 120: [0, 0, -0.8, 0, 0, 0], 144: [-1, 0, 0, 0, 0, 0],
          168: [0, 0, 0, -1, -0.8, 0], 216: [0, 0, 0, 0, -0.75, 0], 240: [0, 0, 0, 0, 0, -0.74],
          264: [0, 0, 0, 0, 0, -0.96], 336: [0, -0.85, 0, 0, 0, 0], 600: [0, 0, 0, -1, -1, 0]}
TRAUMAS = {216: 0.6, 312: 0.3, 336: 0.4, 576: 0.25}
falhas = []


def conferir(nome: str, obtido, esperado, tolerancia: float = 1e-3) -> None:
    if isinstance(esperado, float) and obtido is not None:
        certo = abs(obtido - esperado) <= tolerancia
    else:
        certo = obtido == esperado
    print(f"  [{'OK' if certo else 'FALHOU'}] {nome}: {obtido!r} (esperado {esperado!r})")
    if not certo:
        falhas.append(nome)


def evento(nome: str, quadro: int, tentativa: int, **campos) -> dict:
    return {"event": nome, "frame": quadro, "t": round(quadro / HZ, 3), "attempt": tentativa, **campos}


def partida_sintetica() -> dict:
    eventos = [evento("run_start", 0, 1, mode="free"), evento("attempt_start", 0, 1),
               evento("section_enter", 1, 1, section="Base"),
               evento("pickup", 15, 1, section="Base", pickups=1),
               evento("section_exit", 60, 1), evento("section_enter", 60, 1, section=A),
               evento("pickup", 63, 1, section=A, pickups=2),
               evento("web_start", 170, 1, section=A), evento("web_end", 215, 1, section=A),
               evento("pickup", 231, 1, section=A, pickups=3),
               evento("section_exit", 300, 1), evento("section_enter", 300, 1, section=B),
               evento("pickup", 327, 1, section=B, pickups=4),
               evento("death", 360, 1, section=B, cause="trap", source="spike", depth=9, trauma=0.7),
               evento("attempt_start", 450, 2), evento("section_enter", 451, 2, section="Base"),
               evento("section_exit", 515, 2), evento("section_enter", 515, 2, section=B),
               evento("pickup", 590, 2, section=B, pickups=1), evento("pickup", 662, 2, section=B, pickups=3),
               evento("section_exit", 684, 2), evento("section_enter", 684, 2, section=C),
               evento("run_end", 750, 2, reason="time_up")]
    passos = []
    for tentativa, lista in ((1, PASSOS_1), (2, PASSOS_2)):
        for fim, secao, prof, z0, z1, empurrao in lista:
            passos.append({"frame_start": fim - 5, "t_start": f"{(fim - 5) / HZ:.3f}", "frame_end": fim,
                           "t_end": f"{fim / HZ:.3f}", "attempt": tentativa, "lap": -1, "seq_index": -1,
                           "section": secao, "from_x": 22, "from_z": z0, "to_x": 22, "to_z": z1, "depth": prof,
                           "pushed_by": empurrao, "hazard_before": "0;0;0;0;0;0", "target_before": "0.0000",
                           "spike_dt_to": "-1.0000"})
    amostras = []
    for quadro in range(24, 751, 24):
        tentativa = 1 if quadro < 450 else 2
        if tentativa == 1:
            secao = "Base" if quadro <= 60 else (A if quadro <= 300 else B)
        else:
            secao = "Base" if quadro <= 515 else (B if quadro <= 684 else C)
        linha = {c: "0" for c in vle.COLUNAS}
        linha.update({"frame": str(quadro), "t": f"{quadro / HZ:.3f}", "attempt": str(tentativa), "lap": "-1",
                      "seq_index": "-1", "pos_x": "22.500", "pos_z": "-3.500", "input": "NONE", "map_name": secao,
                      "state": "DEAD" if tentativa == 1 and quadro >= 360 else "IDLE",
                      "trauma": f"{TRAUMAS.get(quadro, 0.05):.4f}",
                      "hazard": ";".join(f"{v:.4f}" for v in SONDAS.get(quadro, [0] * 6)),
                      "web": "true" if quadro == 192 else "false", "can_move": "false" if quadro == 192 else "true"})
        amostras.append(linha)
    sessao = {"build_id": "teste", "session_id": "free_sintetica", "mode": "free", "status": "ended",
              "procedural": False, "procedural_seed": 0, "end_reason": "time_up",
              "totals": {"deaths": {"trap": 1}, "section_exits": 4, "pickups": 7}}
    return {"sessao": sessao, "eventos": eventos, "passos": passos, "amostras": amostras}


def gravar_partida(partida: dict, pasta: str) -> None:
    os.makedirs(pasta)
    with open(os.path.join(pasta, "resumo_da_partida.json"), "w", encoding="utf-8") as fh:
        json.dump(partida["sessao"], fh)
    with open(os.path.join(pasta, "eventos_mortes_moedas_teclas.jsonl"), "w", encoding="utf-8") as fh:
        for e in partida["eventos"]:
            fh.write(json.dumps(e) + "\n")
    with open(os.path.join(pasta, "amostras_a_cada_0.4s.csv"), "w", encoding="utf-8", newline="") as fh:
        escritor = csv.writer(fh)
        escritor.writerow(vle.COLUNAS)
        for a in partida["amostras"]:
            escritor.writerow([a[c] for c in vle.COLUNAS])
    with open(os.path.join(pasta, "passos_casa_a_casa.csv"), "w", encoding="utf-8", newline="") as fh:
        escritor = csv.writer(fh)
        escritor.writerow(vle.COLUNAS_PASSO)
        for p in partida["passos"]:
            escritor.writerow([p[c] for c in vle.COLUNAS_PASSO])


def ler(partida: dict, raiz: str, nome: str) -> dict:
    pasta = os.path.join(raiz, nome)
    gravar_partida(partida, pasta)
    return ind.ler_partida_evento(pasta, {"teste": CAT}, "teste")


def travessia(lida: dict, secao: str, vida: int) -> dict:
    return next(t for t in lida["travessias"] if t["secao"] == secao and t["vida"] == vida)


def testar_evento(raiz: str) -> None:
    print("\n1. Partida sintética do evento (conteúdo conhecido)")
    lida = ler(partida_sintetica(), raiz, "perfeita")
    conferir("defeitos de leitura", lida["defeitos"], [])
    conferir("travessias", [(t["secao"], t["vida"], t["desfecho"]) for t in lida["travessias"]],
             [("Base", 1, "saida"), (A, 1, "saida"), (B, 1, "morte"), ("Base", 2, "saida"), (B, 2, "saida"),
              (C, 2, "truncada")])
    ta = travessia(lida, A, 1)
    for campo, esperado in (("segundos", 4.0), ("celulas_avancadas", 4), ("recuo_celulas", 1), ("amostras", 10),
                            ("amostras_buraco_ao_lado", 3), ("amostras_perigo_ao_lado", 3), ("intervalos", 8),
                            ("intervalos_parado", 2), ("pico_trauma", 0.6), ("itens_pegos", 2),
                            ("itens_alcancados", 3), ("capturas_teia", 1), ("tipo", "Transição"), ("ordem_na_vida", 1)):
        conferir(f"A, {campo}", ta[campo], esperado)
    tb = travessia(lida, B, 1)
    for campo, esperado in (("segundos", 1.0), ("celulas_avancadas", 2), ("amostras", 2), ("amostras_perigo_ao_lado", 1),
                            ("intervalos", 2), ("intervalos_parado", 0), ("pico_trauma", 0.7), ("itens_pegos", 1),
                            ("itens_alcancados", 2), ("causa", "trap"), ("mecanica", "spike")):
        conferir(f"B (vida 1, morte), {campo}", tb[campo], esperado)
    tb2 = travessia(lida, B, 2)
    for campo, esperado in (("segundos", 2.8167), ("celulas_avancadas", 5), ("recuo_celulas", 0), ("intervalos", 7),
                            ("intervalos_parado", 0), ("amostras_buraco_ao_lado", 1), ("pico_trauma", 0.25),
                            ("itens_pegos", 3), ("itens_alcancados", 4)):
        conferir(f"B (vida 2, empurrado para trás), {campo}", tb2[campo], esperado)
    conferir("Base (vida 1), células avançadas", travessia(lida, "Base", 1)["celulas_avancadas"], 3)
    conferir("C (truncada), células avançadas", travessia(lida, C, 2)["celulas_avancadas"], 2)
    print("   agregado por seção (só as resolvidas; a truncada fica fora)")
    secoes = {l["secao"]: l for l in ind.por_secao(lida["travessias"])}
    for campo, esperado in (("mortes_por_entrada", 0.0), ("tempo_por_celula", 1.0), ("espera_pct", 25.0),
                            ("recuo_por_entrada", 1.0), ("buraco_ao_lado_pct", 30.0), ("perigo_ao_lado_pct", 30.0),
                            ("pico_trauma", 0.6), ("coleta_pct", 200.0 / 3)):
        conferir(f"A agregado, {campo}", secoes[A][campo], esperado)
    for campo, esperado in (("resolvidas", 2), ("mortes_por_entrada", 0.5), ("tempo_por_celula", 3.8167 / 7),
                            ("espera_pct", 0.0), ("recuo_por_entrada", 0.0), ("buraco_ao_lado_pct", 100.0 / 9),
                            ("perigo_ao_lado_pct", 100.0 / 9), ("pico_trauma", 0.475), ("coleta_pct", 200.0 / 3),
                            ("mecanica_principal", "spike"), ("mecanica_principal_pct", 100.0)):
        conferir(f"B agregado, {campo}", secoes[B][campo], esperado)
    conferir("C agregado, resolvidas e tempo", (secoes[C]["resolvidas"], secoes[C]["tempo_por_celula"]), (0, None))

    print("\n2. Defeitos plantados (cada um muda UMA coisa da partida sintética)")
    sem_item = partida_sintetica()
    sem_item["eventos"] = [e for e in sem_item["eventos"] if e["frame"] != 662]
    lida = ler(sem_item, raiz, "sem_item")
    conferir("último item da partida perdido: acusa a diferença com o resumo",
             any(x.startswith("itens: 5 nas travessias, 7") for x in lida["defeitos"]), True)
    no_meio = partida_sintetica()
    no_meio["eventos"] = [e for e in no_meio["eventos"] if e["frame"] != 231]
    lida = ler(no_meio, raiz, "item_no_meio")
    conferir("item do meio perdido: o contador acumulado credita o ganho no evento seguinte",
             (lida["defeitos"], travessia(lida, A, 1)["itens_pegos"], travessia(lida, B, 1)["itens_pegos"]), ([], 1, 2))
    passo_solto = partida_sintetica()
    passo_solto["passos"].append(dict(passo_solto["passos"][4], frame_start=395, frame_end=400))
    lida = ler(passo_solto, raiz, "passo_solto")
    conferir("passo depois da morte: acusa passo fora de travessia", "1 passo(s) fora de toda travessia" in lida["defeitos"],
             True)
    conferir("moeda na fileira 4 se alcança na fileira 4", d.fileira_de_alcance(10, 6, 2), 4)
    conferir("baú na fileira 4 se abre da fileira 3, a da frente", d.fileira_de_alcance(10, 6, d.ITEM_BAU), 3)
    conferir("seção desconhecida sai sem tipo", d.origem_e_tipo("[NOVO]Section_999", CAT), ("?", "?"))
    conferir("seção do gerador sai com o tipo do texto", d.origem_e_tipo("ProceduralSection_4_bifurcacao", CAT),
             ("procedural", "Bifurcação"))
    conferir("seção do gerador com a semente no nome sai com o tipo do texto",
             d.origem_e_tipo("ProceduralSection_0_risco_s17", CAT), ("procedural", "Risco"))
    conferir("semente sem número não passa como seção do gerador",
             d.origem_e_tipo("ProceduralSection_0_risco_s", CAT), ("?", "?"))


def registro(secao: str, dist: int, acao: int, pegos: int = 0, trauma: float = 0.1, sonda=None, **extra) -> dict:
    base = {"map_name": secao, "distance": dist, "prev_action": acao, "pickups": pegos, "trauma": trauma,
            "hazard": sonda or [0, 0, 0, 0, 0, 0], "died": False, "done": False, "web": False, "can_move": True,
            "chests_opened": 0, "ability_uses": 0, "ability_useful": 0, "death_cause": "none", "death_source": "none"}
    base.update(extra)
    return base


def trajetoria_sintetica() -> list:
    return [registro("Base", 0, 2, done=True, completed=True),
            registro("Base", 0, -1), registro("Base", 1, 0), registro("Base", 2, 0, pegos=1),
            registro(A, 3, 0, pegos=1), registro(A, 3, 4, pegos=1), registro(A, 4, 0, pegos=1, sonda=[0, 0, 0, -1, 0, 0]),
            registro(A, 4, 0, pegos=1, sonda=[0, -0.8, 0, 0, 0, 0]), registro(A, 4, 2, pegos=1),
            registro(A, 3, 1, pegos=1), registro(A, 4, 0, pegos=2),
            registro(A, 5, 0, pegos=2, web=True, can_move=False), registro(A, 5, 0, pegos=2, trauma=0.5),
            registro(A, 6, 0, pegos=2, sonda=[0, 0, 0, 0, -0.9, -1]),
            registro(B, 7, 0, pegos=3), registro(B, 8, 0, pegos=3), registro(B, 8, 5, pegos=3, ability_uses=1),
            registro(B, 9, 0, pegos=3, trauma=0.9, ability_uses=1, died=True, done=True, death_cause="trap",
                     death_source="spike"),
            registro("Base", 0, -1), registro("Base", 1, 0), registro("Base", 2, 0),
            registro(B, 3, 0), registro(B, 4, 0, trauma=0.3), registro(B, 4, 0, done=True, completed=True)]


def testar_bruto(raiz: str) -> None:
    print("\n3. Registro bruto sintético do gravar_registro.py (conteúdo conhecido)")
    caminho = os.path.join(raiz, "_raw_eval_sintetico_seed777.json")
    with open(caminho, "w", encoding="utf-8") as fh:
        json.dump({"config": {"env_path": "EXPORTS\\treino_teste\\ReplayDungeon_Treino.exe"},
                   "trajectories": [trajetoria_sintetica()]}, fh)
    lido = ind.ler_registro_bruto(caminho, CAT)
    ts = lido["travessias"]
    conferir("travessias", [(t["secao"], t["vida"], t["desfecho"]) for t in ts],
             [("Base", 1, "saida"), (A, 1, "saida"), (B, 1, "morte"), ("Base", 2, "saida"), (B, 2, "truncada")])
    conferir("registro final isolado no começo é ignorado", lido["contas"]["registro_final_isolado"], 1)
    conferir("semente e build lidos do arquivo", (lido["semente"], lido["build"]), (777, "treino_teste"))
    conferir("registro sem a chave procedural no config sai como manual", {t["modo"] for t in ts}, {"manual"})
    caminho_proc = os.path.join(raiz, "_raw_eval_sintetico_procedural_seed778.json")
    with open(caminho_proc, "w", encoding="utf-8") as fh:
        json.dump({"config": {"env_path": "EXPORTS\\treino_teste\\ReplayDungeon_Treino.exe", "procedural": True},
                   "trajectories": [trajetoria_sintetica()]}, fh)
    conferir("registro com procedural no config sai como procedural",
             {t["modo"] for t in ind.ler_registro_bruto(caminho_proc, CAT)["travessias"]}, {"procedural"})
    ta = ts[1]
    for campo, esperado in (("segundos", 4.0), ("celulas_avancadas", 4), ("intervalos", 9), ("intervalos_parado", 2),
                            ("recuo_celulas", 1), ("amostras", 10), ("amostras_buraco_ao_lado", 2),
                            ("amostras_perigo_ao_lado", 2), ("itens_pegos", 1), ("itens_alcancados", 3),
                            ("capturas_teia", 1), ("pico_trauma", 0.5)):
        conferir(f"A, {campo}", ta[campo], esperado)
    tb = ts[2]
    for campo, esperado in (("segundos", 1.2), ("celulas_avancadas", 2), ("intervalos", 3), ("intervalos_parado", 1),
                            ("amostras", 3), ("habilidade_usos", 1), ("itens_pegos", 1), ("itens_alcancados", 2),
                            ("pico_trauma", 0.9), ("mecanica", "spike")):
        conferir(f"B (morte), {campo}", tb[campo], esperado)
    conferir("Base, segundos e células", (ts[0]["segundos"], ts[0]["celulas_avancadas"], ts[0]["itens_pegos"]),
             (1.2, 3, 1))
    csv_bom = os.path.join(raiz, "sections_sintetico.csv")
    with open(csv_bom, "w", encoding="utf-8", newline="") as fh:
        escritor = csv.writer(fh)
        escritor.writerow(["section", "entries", "exits", "deaths", "timeouts"])
        escritor.writerows([["Base", 2, 2, 0, 0], [A, 1, 1, 0, 0], [B, 2, 0, 1, 1]])
    conferir("contagens iguais às de um CSV do gravar_registro.py com o mesmo conteúdo",
             ind.conferir_com_evaluate(ts, csv_bom), [])
    csv_ruim = os.path.join(raiz, "sections_errado.csv")
    with open(csv_ruim, "w", encoding="utf-8", newline="") as fh:
        escritor = csv.writer(fh)
        escritor.writerow(["section", "entries", "exits", "deaths", "timeouts"])
        escritor.writerows([["Base", 2, 2, 0, 0], [A, 1, 1, 0, 0], [B, 2, 0, 2, 1]])
    conferir("CSV com uma morte a mais: acusa uma diferença", len(ind.conferir_com_evaluate(ts, csv_ruim)), 1)


def linha_comparacao(fonte: str, secao: str, desfecho: str, segundos: float, mecanica: str = "") -> dict:
    return ind.nova_travessia(fonte=fonte, modo="manual", origem="manual", tipo="Risco", secao=secao,
                              desfecho=desfecho, segundos=segundos, celulas_avancadas=1, mecanica=mecanica)


def testar_ordem() -> None:
    print("\n4. Ordem das seções (rho de Spearman) em grupos sintéticos")
    conferir("postos com empate", d.postos([10, 20, 20, 30]), [1.0, 2.5, 2.5, 4.0])
    conferir("mesma ordem", d.spearman([1, 2, 3, 4, 5], [10, 20, 30, 40, 50]), 1.0)
    conferir("ordem invertida", d.spearman([1, 2, 3, 4, 5], [5, 4, 3, 2, 1]), -1.0)
    conferir("menos de 3 seções não tem rho", d.spearman([1, 2], [1, 2]), None)
    p = d.p_permutacao([1, 2, 3, 4, 5], [10, 20, 30, 40, 50], 4000)
    conferir("p da ordem perfeita com 5 seções (exato: 2/120 = 0,0167)", 0.008 < p < 0.03, True)
    linhas = []
    for k in range(1, 6):
        secao = f"[RISK]Section_{k}"
        for i in range(10):
            linhas.append(linha_comparacao("jogo_livre", secao, "morte" if i < k else "saida", float(k), "spike"))
            linhas.append(linha_comparacao("agente_evento", secao, "morte" if i < k + 1 else "saida", float(6 - k),
                                           "void" if k == 5 else "spike"))
    for i in range(10):
        linhas.append(linha_comparacao("jogo_livre", "[RISK]Section_6", "saida", 1.0))
    for i in range(3):
        linhas.append(linha_comparacao("agente_evento", "[RISK]Section_6", "saida", 1.0))
    tabela = pa.tabela_por_grupo(linhas)
    elegiveis, resumo, _ = pa.comparar(tabela, "jogo_livre", "agente_evento", 10, 2000)
    rhos = {r["indicador"]: r["rho_spearman"] for r in resumo}
    conferir("seção com 3 travessias do agente fica fora (mínimo 10)", elegiveis, [f"[RISK]Section_{k}" for k in range(1, 6)])
    conferir("mortes por entrada na mesma ordem: rho", rhos["mortes_por_entrada"], 1.0)
    conferir("tempo por célula na ordem invertida: rho", rhos["tempo_por_celula"], -1.0)
    conferir("indicador sem dado não tem rho", rhos["espera_pct"], None)
    conferir("mecânica principal igual", pa.mecanica_em_comum(tabela, "jogo_livre", "agente_evento", 1), (4, 5))


def episodio_bruto(secao: str, morre: bool) -> list:
    inicio = [registro("Base", 0, -1), registro("Base", 1, 0), registro(secao, 2, 0), registro(secao, 3, 0)]
    if morre:
        return inicio + [registro(secao, 3, 0, died=True, done=True, death_cause="trap", death_source="spike")]
    return inicio + [registro("[TRANS]Section_X", 4, 0), registro("[TRANS]Section_X", 4, 0, done=True, completed=True)]


def testar_bruto_na_comparacao(raiz: str) -> None:
    print("\n5. Registro bruto do gravar_registro.py na comparação (opção --bruto do comparar_pessoas_agente.py)")
    secoes = [f"[RISK]Section_{k}" for k in range(1, 6)]
    cat = {"Base": CAT["Base"], "[TRANS]Section_X": dict(CAT[A])}
    cat.update({s: {"categoria": "RISK", "profundidade": 4, "itens_por_fileira": Counter(), "baus": 0} for s in secoes})
    trajetoria = [registro("Base", 0, 2, done=True, completed=True)]
    for k, secao in enumerate(secoes, start=1):
        for i in range(10):
            trajetoria += episodio_bruto(secao, i < k + 1)
    caminho = os.path.join(raiz, "_raw_c3_teste_manual_eval_seed900.json")
    with open(caminho, "w", encoding="utf-8") as fh:
        json.dump({"config": {"env_path": "EXPORTS\\treino_teste\\ReplayDungeon_Treino.exe"},
                   "trajectories": [trajetoria]}, fh)
    brutas, defeitos = pa.ler_brutos([caminho], cat, "teste")
    conferir("registro bruto lido sem defeito, como agente_treino",
             (defeitos, {t["fonte"] for t in brutas}), ([], {"agente_treino"}))
    livre = [linha_comparacao("jogo_livre", secao, "morte" if i < k else "saida", float(k), "spike")
             for k, secao in enumerate(secoes, start=1) for i in range(10)]
    tabela = pa.tabela_por_grupo(livre + brutas)
    conferir("mortes do agente_treino por seção", [tabela[("agente_treino", s)]["mortes"] for s in secoes],
             [2, 3, 4, 5, 6])
    elegiveis, resumo, _ = pa.comparar(tabela, "jogo_livre", "agente_treino", 10, 2000)
    rhos = {r["indicador"]: r["rho_spearman"] for r in resumo}
    conferir("as 5 seções entram; mortes por entrada na mesma ordem: rho", (elegiveis, rhos["mortes_por_entrada"]),
             (secoes, 1.0))
    elegiveis, _, _ = pa.comparar(tabela, "jogo_livre", "agente_treino", 10, 2000, excluir=[secoes[-1]])
    conferir("seção com mapa diferente fica fora", elegiveis, secoes[:-1])
    try:
        pa.ler_brutos([caminho], cat, "outro")
        recusou = False
    except SystemExit:
        recusou = True
    conferir("registro de outro binário é recusado", recusou, True)
    mapa = ('[node name="[RISK]Section_1" type="GridMap" parent="."]\ndata = {\n"cells": PackedInt32Array(22, 65534, 1, '
            '21, 65535, 1)\n}\n[node name="[RISK]Section_2" type="GridMap" parent="."]\ndata = {\n"cells": '
            'PackedInt32Array(22, 65534, 1)\n}\n')
    outro = mapa.replace("PackedInt32Array(22, 65534, 1)\n", "PackedInt32Array(22, 65534, 15)\n")
    conferir("mapa igual: nenhuma seção diferente", pa.secoes_diferentes(mapa, mapa), [])
    conferir("uma peça trocada numa seção: só ela sai como diferente", pa.secoes_diferentes(mapa, outro),
             ["[RISK]Section_2"])


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    with tempfile.TemporaryDirectory() as raiz:
        testar_evento(raiz)
        testar_bruto(raiz)
        testar_bruto_na_comparacao(raiz)
    testar_ordem()
    if falhas:
        print(f"\nREPROVADO: {len(falhas)} conferência(s) falharam: {falhas}")
        return 1
    print("\nAPROVADO: a tabela de travessias reproduz o conteúdo conhecido, as conferências acusam os defeitos "
          "plantados e o rho reproduz a ordem igual e a invertida")
    return 0


if __name__ == "__main__":
    sys.exit(main())
