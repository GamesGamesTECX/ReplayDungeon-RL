import argparse
import bisect
import csv
import json
import os
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from Scripts import caminhos
from Scripts.metricas.calculo import definicoes as d
from Scripts.metricas.calculo import conferir_partidas_evento as vle

FONTE_DO_MODO = {"logged": "pesquisa", "free": "jogo_livre", "agent": "agente_evento"}
ORDEM_DAS_FONTES = ("jogo_livre", "pesquisa", "agente_evento", "agente_treino")
METRICS = caminhos.CALCULO
COLUNAS = ["fonte", "modo", "build", "partida", "semente_politica", "semente_gerador", "vida", "ordem_na_vida",
           "secao", "origem", "tipo", "desfecho", "causa", "mecanica", "segundos", "celulas_avancadas",
           "profundidade_secao", "amostras", "amostras_buraco_ao_lado", "amostras_perigo_ao_lado", "intervalos",
           "intervalos_parado", "intervalos_parado_por_acao", "recuo_celulas", "pico_trauma", "itens_pegos",
           "itens_alcancados", "baus_abertos", "habilidade_usos", "habilidade_aproveitada", "capturas_teia"]
COLUNAS_SECAO = ["fonte", "secao", "origem", "tipo", "entradas", "resolvidas", "saidas", "mortes", "truncadas",
                 "mortes_por_entrada", "tempo_por_celula", "espera_pct", "espera_por_acao_pct", "recuo_por_entrada",
                 "buraco_ao_lado_pct", "perigo_ao_lado_pct", "pico_trauma", "coleta_pct", "mecanica_principal",
                 "mecanica_principal_pct", "mecanicas"]


def nova_travessia(**campos) -> dict:
    linha = {c: None for c in COLUNAS}
    linha.update(causa="", mecanica="", segundos=0.0, celulas_avancadas=0, amostras=0, amostras_buraco_ao_lado=0,
                 amostras_perigo_ao_lado=0, intervalos=0, intervalos_parado=0, recuo_celulas=0, itens_pegos=0,
                 baus_abertos=0, habilidade_usos=0, habilidade_aproveitada=0, capturas_teia=0)
    linha.update(campos)
    return linha


def denominador_de_itens(t: dict, cat: dict) -> None:
    meta = cat.get(t["secao"]) if t["origem"] in ("manual", "area_inicial") else None
    if meta is None:
        return
    fileira_max = meta["profundidade"] - 1 if t["desfecho"] == "saida" else t["celulas_avancadas"]
    t["itens_alcancados"] = d.itens_alcancados(meta, fileira_max)


def pastas_de_partida(raiz) -> list:
    sessoes = set(vle.NOMES["sessao"])
    return sorted(atual for atual, _, arquivos in os.walk(raiz) if sessoes & set(arquivos))


def ler_partida_evento(pasta, catalogos: dict, commit: str = None):
    defeitos = []
    nomes = vle.nomes_da_pasta(pasta)
    sessao = vle._ler_sessao(pasta, nomes["sessao"], defeitos)
    if sessao is None:
        return {"pasta": str(pasta), "sessao": {}, "fonte": "?", "travessias": [], "defeitos": defeitos or ["sem resumo"]}
    amostras = vle._ler_csv(pasta, nomes["amostras"], vle.COLUNAS, defeitos)
    eventos = vle._ler_eventos(pasta, nomes["eventos"], defeitos)
    passos = vle._ler_csv(pasta, nomes["passos"], vle.COLUNAS_PASSO, defeitos)
    fonte = FONTE_DO_MODO.get(sessao.get("mode"), "?")
    build = str(sessao.get("build_id", "?"))
    commit_mapa = commit or d.COMMIT_DO_BUILD.get(build)
    if commit_mapa is None:
        raise SystemExit(f"REPROVADO: o build {build!r} de {pasta} nao tem commit conhecido; passe --commit")
    if commit_mapa not in catalogos:
        catalogos[commit_mapa] = d.catalogo(commit_mapa)
    cat = catalogos[commit_mapa]
    procedural = bool(sessao.get("procedural"))
    base = {"fonte": fonte, "modo": "procedural" if procedural else "manual", "build": build,
            "partida": sessao.get("session_id") or os.path.basename(str(pasta)), "semente_politica": "",
            "semente_gerador": sessao.get("procedural_seed", "") if procedural else ""}
    travessias = _travessias_dos_eventos(eventos, base, cat, defeitos)
    _anexar_passos(travessias, passos, defeitos)
    _anexar_amostras(travessias, amostras, passos, fonte == "agente_evento", defeitos)
    for t in travessias:
        denominador_de_itens(t, cat)
    _conferir_totais(sessao, travessias, defeitos)
    return {"pasta": str(pasta), "sessao": sessao, "fonte": fonte, "travessias": travessias, "defeitos": defeitos}


def _travessias_dos_eventos(eventos: list, base: dict, cat: dict, defeitos: list) -> list:
    feitas = []
    estado = {"aberta": None, "vida": 0, "ordem": 0, "na_vida": 0, "pickups": 0, "chests_opened": 0}

    def fechar(desfecho: str, e: dict) -> None:
        t = estado["aberta"]
        t["desfecho"] = desfecho
        t["quadro_fim"] = int(e.get("frame", t["quadro_inicio"]))
        t["segundos"] = round(float(e.get("t", t["t_inicio"])) - t["t_inicio"], 4)
        feitas.append(t)
        estado["aberta"] = None

    for e in eventos:
        tipo = e.get("event")
        aberta = estado["aberta"]
        if tipo == "attempt_start":
            if aberta is not None:
                fechar("truncada", e)
            estado.update(vida=int(e.get("attempt", estado["vida"] + 1)), ordem=0, na_vida=0, pickups=0,
                          chests_opened=0)
        elif tipo == "section_enter":
            if aberta is not None:
                defeitos.append(f"entrada em {e.get('section')} sem saida de {aberta['secao']} (quadro {e.get('frame')})")
                fechar("truncada", e)
            secao = str(e.get("section", ""))
            origem, tipo_secao = d.origem_e_tipo(secao, cat)
            if origem != "area_inicial":
                estado["ordem"] += 1
            meta = cat.get(secao) if origem == "manual" else None
            estado["aberta"] = nova_travessia(
                **base, vida=estado["vida"], ordem_na_vida=0 if origem == "area_inicial" else estado["ordem"],
                secao=secao, origem=origem, tipo=tipo_secao,
                profundidade_secao=meta["profundidade"] if meta else None,
                quadro_inicio=int(e.get("frame", 0)), t_inicio=float(e.get("t", 0.0)),
                primeira_da_vida=estado["na_vida"] == 0)
            estado["na_vida"] += 1
        elif tipo == "section_exit":
            if aberta is not None:
                fechar("saida", e)
        elif tipo == "death":
            if aberta is None:
                defeitos.append(f"morte fora de travessia (quadro {e.get('frame')})")
                continue
            if e.get("section") != aberta["secao"]:
                defeitos.append(f"morte em {e.get('section')} durante a travessia de {aberta['secao']}")
            aberta.update(causa=str(e.get("cause", "")), mecanica=str(e.get("source", "")),
                          profundidade_morte=int(e.get("depth", 0)), trauma_morte=float(e.get("trauma", 0.0)))
            fechar("morte", e)
        elif tipo == "run_end":
            if aberta is not None:
                fechar("truncada", e)
        elif tipo in ("pickup", "chest"):
            chave = "pickups" if tipo == "pickup" else "chests_opened"
            atual = int(e.get(chave, 0))
            ganho = atual - estado[chave]
            estado[chave] = atual
            if aberta is None or e.get("section") != aberta["secao"]:
                defeitos.append(f"{tipo} fora da travessia aberta (quadro {e.get('frame')})")
                continue
            aberta["itens_pegos" if tipo == "pickup" else "baus_abertos"] += max(0, ganho)
        elif tipo in ("ability_used", "ability_useful", "web_start") and aberta is not None:
            campo = {"ability_used": "habilidade_usos", "ability_useful": "habilidade_aproveitada",
                     "web_start": "capturas_teia"}[tipo]
            aberta[campo] += 1
    if estado["aberta"] is not None:
        ultimo = eventos[-1] if eventos else {}
        defeitos.append("registro sem run_end: a ultima travessia ficou truncada")
        fechar("truncada", ultimo)
    return feitas


def _anexar_passos(travessias: list, passos: list, defeitos: list) -> None:
    por_vida = defaultdict(list)
    for p in passos:
        por_vida[int(p["attempt"])].append(p)
    for lista in por_vida.values():
        lista.sort(key=lambda p: int(p["frame_end"]))
    usados = set()
    trav_por_vida = defaultdict(list)
    for t in travessias:
        trav_por_vida[t["vida"]].append(t)
    for vida, ts in trav_por_vida.items():
        lista = por_vida.get(vida, [])
        for t in ts:
            meus = [p for p in lista
                    if p["section"] == t["secao"] and t["quadro_inicio"] <= int(p["frame_end"]) <= t["quadro_fim"]]
            usados.update(id(p) for p in meus)
            t["recuo_celulas"] = sum(int(p["to_z"]) - int(p["from_z"]) for p in meus
                                     if not p["pushed_by"] and int(p["to_z"]) > int(p["from_z"]))
            profundidades = [int(p["depth"]) for p in meus]
            t["_entrada"] = 0 if t["primeira_da_vida"] else (profundidades[0] if profundidades else None)
            t["_prof_max"] = max(profundidades + [t["_entrada"] or 0])
        for t, seguinte in zip(ts, ts[1:] + [None]):
            entrada = t["_entrada"]
            if entrada is None:
                defeitos.append(f"travessia de {t['secao']} sem passo de entrada (vida {vida})")
                continue
            if t["desfecho"] == "saida":
                fim = seguinte["_entrada"] if seguinte is not None and seguinte["_entrada"] is not None else None
                if fim is None:
                    defeitos.append(f"saida de {t['secao']} sem o passo que entra na seguinte (vida {vida})")
                    fim = t["_prof_max"] + 1
            elif t["desfecho"] == "morte":
                fim = max(t["_prof_max"], t.get("profundidade_morte", 0))
            else:
                fim = t["_prof_max"]
            t["celulas_avancadas"] = max(0, fim - entrada)
    sobra = sum(1 for p in passos if id(p) not in usados)
    if sobra:
        defeitos.append(f"{sobra} passo(s) fora de toda travessia")


def _na_teia(amostra: dict) -> bool:
    return amostra["web"] == "true" or amostra["can_move"] == "false"


def _anexar_amostras(travessias: list, amostras: list, passos: list, eh_agente: bool, defeitos: list) -> None:
    fins = defaultdict(list)
    for p in passos:
        fins[int(p["attempt"])].append(int(p["frame_end"]))
    for lista in fins.values():
        lista.sort()
    por_vida = defaultdict(dict)
    for a in amostras:
        por_vida[int(a["attempt"])][int(a["frame"])] = a
    fora = 0
    for t in travessias:
        quadros = por_vida.get(t["vida"], {})
        fins_vida = fins.get(t["vida"], [])
        picos = []
        if eh_agente:
            t["intervalos_parado_por_acao"] = 0
        for q in sorted(k for k in quadros if t["quadro_inicio"] < k <= t["quadro_fim"]):
            a = quadros[q]
            if a["state"] in d.ESTADOS_MORTO:
                continue
            if a["map_name"] != t["secao"]:
                fora += 1
                continue
            picos.append(float(a["trauma"]))
            leitura = d.sonda(a["hazard"])
            if leitura is not None:
                buraco, perigo = d.vizinhas(leitura)
                t["amostras"] += 1
                t["amostras_buraco_ao_lado"] += buraco
                t["amostras_perigo_ao_lado"] += perigo
            anterior = quadros.get(q - d.QUADROS_POR_AMOSTRA)
            if anterior is None or anterior["state"] in d.ESTADOS_MORTO or _na_teia(a) or _na_teia(anterior):
                continue
            andou = bisect.bisect_right(fins_vida, q) > bisect.bisect_right(fins_vida, q - d.QUADROS_POR_AMOSTRA)
            t["intervalos"] += 1
            t["intervalos_parado"] += int(not andou)
            if eh_agente:
                acao = a["input"].split("|")[-1]
                parado = acao in d.NOMES_PARADO or (acao in d.NOMES_VERTICAIS and a["distance"] == anterior["distance"])
                t["intervalos_parado_por_acao"] += int(parado)
        if t["desfecho"] == "morte" and t.get("trauma_morte") is not None:
            picos.append(t["trauma_morte"])
        t["pico_trauma"] = max(picos) if picos else None
    if fora:
        defeitos.append(f"{fora} amostra(s) com seção diferente da travessia aberta")


def _conferir_totais(sessao: dict, travessias: list, defeitos: list) -> None:
    if sessao.get("status") != "ended":
        defeitos.append("partida nao fechou: sem totais para conferir")
        return
    totais = sessao.get("totals") or {}
    contas = (("mortes", sum(1 for t in travessias if t["desfecho"] == "morte"), sum((totais.get("deaths") or {}).values())),
              ("saidas", sum(1 for t in travessias if t["desfecho"] == "saida"), totais.get("section_exits")),
              ("itens", sum(t["itens_pegos"] for t in travessias), totais.get("pickups")))
    for nome, nossa, do_resumo in contas:
        if do_resumo is None or nossa != int(do_resumo):
            defeitos.append(f"{nome}: {nossa} nas travessias, {do_resumo} no resumo da partida")


def ler_eventos(raizes: list, commit: str = None, catalogos: dict = None) -> list:
    catalogos = {} if catalogos is None else catalogos
    partidas = []
    for raiz in raizes:
        if not os.path.isdir(raiz):
            raise SystemExit(f"REPROVADO: pasta nao encontrada: {raiz}")
        partidas.extend(ler_partida_evento(p, catalogos, commit) for p in pastas_de_partida(raiz))
    return partidas


def ler_registro_bruto(caminho, cat: dict) -> dict:
    caminho = Path(caminho)
    achado = re.search(r"(?:seed|_s)(\d+)", caminho.name)
    semente = int(achado.group(1)) if achado else ""
    dados = json.loads(caminho.read_text(encoding="utf-8"))
    build = Path(str(dados.get("config", {}).get("env_path", ""))).parent.name
    modo = "procedural" if dados.get("config", {}).get("procedural") else "manual"
    defeitos = []
    contas = Counter()
    travessias = []
    for k, trajetoria in enumerate(dados["trajectories"]):
        base = {"fonte": "agente_treino", "modo": modo, "build": build, "partida": f"seed{semente}_amb{k}",
                "semente_politica": semente, "semente_gerador": ""}
        travessias.extend(_travessias_brutas(trajetoria, base, cat, defeitos, contas))
    for t in travessias:
        denominador_de_itens(t, cat)
    return {"arquivo": str(caminho), "semente": semente, "build": build, "travessias": travessias,
            "defeitos": defeitos, "contas": contas}


def _inteiro(r: dict, chave: str) -> int:
    valor = r.get(chave)
    return int(valor) if valor is not None else 0


def _travessias_brutas(trajetoria: list, base: dict, cat: dict, defeitos: list, contas: Counter) -> list:
    feitas = []
    episodio = 0
    em_episodio = False
    aberta = None
    anterior = None
    trav_anterior = None
    ordem = 0
    for r in trajetoria:
        if not em_episodio:
            if r.get("done"):
                contas["registro_final_isolado"] += 1
                continue
            em_episodio = True
            episodio += 1
            ordem = 0
            aberta = None
            anterior = None
            trav_anterior = None
        secao = r.get("map_name") or ""
        if not secao:
            contas["registro_sem_secao"] += 1
        dist = _inteiro(r, "distance")
        terminal = bool(r.get("done"))
        if aberta is None or secao != aberta["secao"]:
            if aberta is not None:
                aberta["desfecho"] = "saida"
                aberta["_fim"] = dist
                if terminal and r.get("died"):
                    contas["saida_no_registro_da_morte"] += 1
                    aberta["_saida_na_morte"] = True
                feitas.append(aberta)
            origem, tipo = d.origem_e_tipo(secao, cat)
            if origem != "area_inicial":
                ordem += 1
            meta = cat.get(secao) if origem == "manual" else None
            aberta = nova_travessia(**base, vida=episodio, ordem_na_vida=0 if origem == "area_inicial" else ordem,
                                    secao=secao, origem=origem, tipo=tipo,
                                    profundidade_secao=meta["profundidade"] if meta else None)
            aberta.update(_entrada=dist, _prof_max=dist, _decisoes=0, _picos=[])
        aberta["_prof_max"] = max(aberta["_prof_max"], dist)
        aberta["_picos"].append(float(r.get("trauma") or 0.0))
        if not terminal:
            aberta["_decisoes"] += 1
            leitura = d.sonda(r.get("hazard"))
            if leitura is not None:
                buraco, perigo = d.vizinhas(leitura)
                aberta["amostras"] += 1
                aberta["amostras_buraco_ao_lado"] += buraco
                aberta["amostras_perigo_ao_lado"] += perigo
        if anterior is not None:
            for chave, campo in (("pickups", "itens_pegos"), ("chests_opened", "baus_abertos"),
                                 ("ability_uses", "habilidade_usos"), ("ability_useful", "habilidade_aproveitada")):
                aberta[campo] += max(0, _inteiro(r, chave) - _inteiro(anterior, chave))
            if r.get("web") and not anterior.get("web"):
                aberta["capturas_teia"] += 1
            bruta = r.get("prev_action")
            acao = int(bruta) if bruta is not None else -1
            dist_antes = _inteiro(anterior, "distance")
            if acao >= 0 and anterior.get("can_move", True) and not anterior.get("web"):
                parado = acao in d.ACOES_PARADO or (acao in d.ACOES_VERTICAIS and dist == dist_antes)
                trav_anterior["intervalos"] += 1
                trav_anterior["intervalos_parado"] += int(parado)
            queda = dist_antes - dist
            if acao == d.ACAO_BAIXO and 0 < queda <= d.RECUO_MAX_CELULAS:
                trav_anterior["recuo_celulas"] += queda
        if terminal:
            if r.get("died"):
                aberta.update(desfecho="morte", causa=str(r.get("death_cause") or ""),
                              mecanica=str(r.get("death_source") or ""))
            else:
                aberta.update(desfecho="truncada", _motivo="tempo")
            aberta["_fim"] = aberta["_prof_max"]
            feitas.append(aberta)
            aberta = None
            em_episodio = False
            continue
        anterior = r
        trav_anterior = aberta
    if aberta is not None:
        aberta.update(desfecho="truncada", _motivo="fim_do_registro", _fim=aberta["_prof_max"])
        feitas.append(aberta)
    for t in feitas:
        t["segundos"] = round(t["_decisoes"] * d.SEGUNDOS_POR_DECISAO, 4)
        t["celulas_avancadas"] = max(0, t["_fim"] - t["_entrada"])
        t["pico_trauma"] = max(t["_picos"]) if t["_picos"] else None
    return feitas


def conferir_com_evaluate(travessias: list, caminho_csv) -> list:
    with open(caminho_csv, encoding="utf-8") as fh:
        linhas = {r["section"]: r for r in csv.DictReader(fh)}
    nossas = defaultdict(Counter)
    for t in travessias:
        c = nossas[t["secao"]]
        c["entries"] += 1
        if t["desfecho"] == "saida" and not t.get("_saida_na_morte"):
            c["exits"] += 1
        elif t["desfecho"] == "morte":
            c["deaths"] += 1
        elif t["desfecho"] == "truncada" and t.get("_motivo") == "tempo":
            c["timeouts"] += 1
    diferencas = []
    for secao in sorted(set(linhas) | set(nossas)):
        for campo in ("entries", "exits", "deaths", "timeouts"):
            do_csv = int(linhas[secao][campo]) if secao in linhas else 0
            if nossas[secao][campo] != do_csv:
                diferencas.append(f"{secao} {campo}: {nossas[secao][campo]} aqui, {do_csv} no CSV")
    return diferencas


def chave_fonte(fonte: str) -> int:
    return ORDEM_DAS_FONTES.index(fonte) if fonte in ORDEM_DAS_FONTES else len(ORDEM_DAS_FONTES)


def por_secao(travessias: list) -> list:
    grupos = defaultdict(list)
    for t in travessias:
        grupos[(t["fonte"], t["secao"])].append(t)
    linhas = []
    for (fonte, secao), ts in sorted(grupos.items(), key=lambda kv: (chave_fonte(kv[0][0]), kv[0][1])):
        linhas.append({"fonte": fonte, "secao": secao, "origem": ts[0]["origem"], "tipo": ts[0]["tipo"], **d.agregar(ts)})
    return linhas


def _texto(valor) -> str:
    if valor is None:
        return ""
    if isinstance(valor, float):
        return f"{valor:.4f}"
    return str(valor)


def gravar(linhas: list, colunas: list, caminho) -> None:
    Path(caminho).parent.mkdir(parents=True, exist_ok=True)
    with open(caminho, "w", newline="", encoding="utf-8") as fh:
        escritor = csv.writer(fh)
        escritor.writerow(colunas)
        for linha in linhas:
            escritor.writerow([_texto(linha.get(c)) for c in colunas])


def resumir_partidas(partidas: list) -> list:
    problemas = []
    for p in partidas:
        ts = p["travessias"]
        sessao = p["sessao"]
        print(f"  {p['fonte']:<14} {str(sessao.get('session_id', '?')):<22} modo {'procedural' if sessao.get('procedural') else 'manual':<10} "
              f"fim {str(sessao.get('end_reason', '?')):<9} travessias {len(ts):>4}  mortes {sum(t['desfecho'] == 'morte' for t in ts):>3}  "
              + ("OK" if not p["defeitos"] else f"{len(p['defeitos'])} defeito(s)"))
        for defeito in p["defeitos"]:
            print(f"      - {defeito}")
            problemas.append(f"{os.path.basename(p['pasta'])}: {defeito}")
        desconhecidas = sorted({t["secao"] for t in ts if t["tipo"] == "?"})
        if desconhecidas:
            problemas.append(f"{os.path.basename(p['pasta'])}: seção sem tipo {desconhecidas}")
    return problemas


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Tabela de travessias (uma linha por travessia de seção) e indicadores "
                                                 "por seção, a partir do registro do evento e do registro bruto do gravar_registro.py.")
    parser.add_argument("--evento", action="append", default=[], help="pasta com registros do evento (qualquer nível)")
    parser.add_argument("--bruto", action="append", default=[], help="registro bruto do gravar_registro.py (--dump_raw)")
    parser.add_argument("--commit_bruto", default="d2e203a", help="commit do jogo do binário do registro bruto")
    parser.add_argument("--commit", default=None, help="commit do jogo para os registros do evento (padrão: pelo build)")
    parser.add_argument("--rotulo", required=True, help="nome dos arquivos de saída em resultados/calculo/")
    args = parser.parse_args()
    partidas = ler_eventos(args.evento, args.commit)
    travessias = [t for p in partidas for t in p["travessias"]]
    problemas = resumir_partidas(partidas)
    if args.bruto:
        cat = d.catalogo(args.commit_bruto)
        for caminho in args.bruto:
            lido = ler_registro_bruto(caminho, cat)
            travessias.extend(lido["travessias"])
            print(f"  agente_treino  semente {lido['semente']}: travessias {len(lido['travessias'])}  {dict(lido['contas'])}")
            problemas.extend(f"{caminho}: {defeito}" for defeito in lido["defeitos"])
    saida_t = METRICS / f"calcular_indicadores_{args.rotulo}_travessias.csv"
    saida_s = METRICS / f"calcular_indicadores_{args.rotulo}_secoes.csv"
    gravar(travessias, COLUNAS, saida_t)
    gravar(por_secao(travessias), COLUNAS_SECAO, saida_s)
    print(f"travessias: {len(travessias)} -> {saida_t.name}; por seção -> {saida_s.name}")
    if problemas:
        print(f"REPROVADO: {len(problemas)} problema(s) de leitura")
        return 1
    print("APROVADO")
    return 0


if __name__ == "__main__":
    sys.exit(main())
