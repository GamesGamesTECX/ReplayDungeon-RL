import argparse
import json
import sys

from Scripts.metricas.calculo import definicoes as d
from Scripts.metricas.calculo import calcular_indicadores as ind
from Scripts.validacao import validar_secoes as vs
from Scripts.metricas.calculo import conferir_partidas_evento as vle

VIZINHAS = (1, 3, 4, 5)


def perigo_ativo(sonda) -> bool:
    if isinstance(sonda, str):
        sonda = [v for v in sonda.split(";") if v.strip()]
    if not sonda or len(sonda) < 6:
        return None
    return any(-0.95 < float(sonda[i]) <= -0.75 for i in VIZINHAS)


def itens_ate(meta: dict, fileira_max: int) -> int:
    return sum(n for fileira, n in meta["itens_por_fileira"].items() if fileira <= fileira_max)


def achar_travessia_evento(eventos: list, secao: str):
    for i, e in enumerate(eventos):
        if e.get("event") != "section_enter" or e.get("section") != secao:
            continue
        for f in eventos[i + 1:]:
            tipo = f.get("event")
            if tipo == "section_exit":
                return e, f, "saida"
            if tipo == "death":
                return e, f, "morte"
            if tipo in ("attempt_start", "run_end", "section_enter"):
                break
    return None


def conta_pessoas(pasta: str, secao: str, cat: dict, controle: bool) -> tuple:
    nomes = vle.nomes_da_pasta(pasta)
    defeitos = []
    eventos = vle._ler_eventos(pasta, nomes["eventos"], defeitos)
    achado = achar_travessia_evento(eventos, secao)
    if achado is None:
        return None
    entra, sai, desfecho = achado
    vida = int(entra.get("attempt", 0))
    q0, q1 = int(entra["frame"]), int(sai["frame"])
    passos = [p for p in vle._ler_csv(pasta, nomes["passos"], vle.COLUNAS_PASSO, defeitos) if int(p["attempt"]) == vida]
    amostras = {int(a["frame"]): a for a in vle._ler_csv(pasta, nomes["amostras"], vle.COLUNAS, defeitos)
                if int(a["attempt"]) == vida}
    L = [f"PESSOAS: partida {pasta}", f"  tentativa {vida}: entrou na {secao} no quadro {q0} (t = {float(entra['t']):.2f} s); "
         f"{'saiu' if desfecho == 'saida' else 'morreu'} no quadro {q1} (t = {float(sai['t']):.2f} s)"]
    segundos = float(sai["t"]) - float(entra["t"])
    meus = [p for p in passos if p["section"] == secao and q0 <= int(p["frame_end"]) <= q1]
    entrada = int(meus[0]["depth"])
    if desfecho == "saida":
        seguinte = next(p for p in passos if int(p["frame_end"]) > q1)
        fim = int(seguinte["depth"])
        L.append(f"  primeiro passo na seção: profundidade {entrada}; primeiro passo depois da saída: profundidade {fim}")
    else:
        fim = max([int(p["depth"]) for p in meus] + [int(sai.get("depth", 0))])
        L.append(f"  primeiro passo na seção: profundidade {entrada}; mais fundo antes da morte: {fim}")
    celulas = fim - entrada + (1 if controle else 0)
    L.append(f"  passos dentro da seção ({len(meus)}): " + ", ".join(
        f"{p['from_z']}->{p['to_z']}{' empurrado por ' + p['pushed_by'] if p['pushed_by'] else ''}" for p in meus))
    recuo = sum(int(p["to_z"]) - int(p["from_z"]) for p in meus if not p["pushed_by"] and int(p["to_z"]) > int(p["from_z"]))
    fins = sorted(int(p["frame_end"]) for p in passos)
    intervalos = parados = n_amostras = com_perigo = 0
    traumas = []
    for q in sorted(k for k in amostras if q0 < k <= q1):
        a = amostras[q]
        if a["state"] in ("FALLING", "DEAD") or a["map_name"] != secao:
            continue
        traumas.append(float(a["trauma"]))
        p = perigo_ativo(a["hazard"])
        if p is not None:
            n_amostras += 1
            com_perigo += int(p)
        ant = amostras.get(q - 24)
        presos = any(x["web"] == "true" or x["can_move"] == "false" for x in (a, ant) if x is not None)
        if ant is None or ant["state"] in ("FALLING", "DEAD") or presos:
            continue
        intervalos += 1
        parados += int(not any(q - 24 < f <= q for f in fins))
    if desfecho == "morte":
        traumas.append(float(sai.get("trauma", 0.0)))
    acumulado = pegos = 0
    for e in eventos:
        if e.get("event") == "attempt_start":
            acumulado = 0
        if e.get("event") != "pickup":
            continue
        ganho = int(e.get("pickups", 0)) - acumulado
        acumulado = int(e.get("pickups", 0))
        if int(e.get("attempt", 0)) == vida and q0 <= int(e["frame"]) <= q1 and e.get("section") == secao:
            pegos += max(0, ganho)
    meta = cat[secao]
    alcancados = itens_ate(meta, meta["profundidade"] - 1 if desfecho == "saida" else fim - entrada)
    mao = {"desfecho": desfecho, "segundos": segundos, "celulas_avancadas": celulas, "intervalos": intervalos,
           "intervalos_parado": parados, "recuo_celulas": recuo, "amostras": n_amostras,
           "amostras_perigo_ao_lado": com_perigo, "pico_trauma": max(traumas) if traumas else None,
           "itens_pegos": pegos, "itens_alcancados": alcancados, "mecanica": str(sai.get("source", "")) if desfecho == "morte" else ""}
    script = next(t for t in ind.ler_partida_evento(pasta, {vs.COMMIT_EVENTO: cat}, vs.COMMIT_EVENTO)["travessias"]
                  if t["secao"] == secao and t["desfecho"] in ("saida", "morte"))
    return L, mao, script


def achar_travessia_bruta(registros: list, secao: str):
    novo_episodio = True
    for i, r in enumerate(registros):
        comeca = r.get("map_name") == secao and not r.get("done") and (
            novo_episodio or registros[i - 1].get("map_name") != secao)
        novo_episodio = bool(r.get("done"))
        if not comeca:
            continue
        j = i
        while not registros[j].get("done") and j + 1 < len(registros) and registros[j + 1].get("map_name") == secao:
            j += 1
        if registros[j].get("done"):
            if registros[j].get("died"):
                return i, j, "morte", novo_comeco(registros, i)
            continue
        return i, j, "saida", novo_comeco(registros, i)
    return None


def novo_comeco(registros: list, i: int) -> bool:
    return i == 0 or bool(registros[i - 1].get("done"))


def conta_agente(caminho, secao: str, cat: dict, controle: bool) -> tuple:
    dados = json.loads(open(caminho, encoding="utf-8").read())
    regs = dados["trajectories"][0]
    s, j, desfecho, comeco = achar_travessia_bruta(regs, secao)
    L = [f"AGENTE: {caminho.name}, jogo 0", f"  registros {s} a {j}: {j - s + 1} decisões na {secao}; "
         f"{'o registro seguinte já é de outra seção' if desfecho == 'saida' else 'o último é a morte'}"]
    trecho = regs[s:j + 1]
    decisoes = sum(1 for r in trecho if not r.get("done"))
    segundos = decisoes * 0.4
    entrada = int(regs[s]["distance"])
    fim = int(regs[j + 1]["distance"]) if desfecho == "saida" else max(int(r["distance"]) for r in trecho)
    celulas = fim - entrada + (1 if controle else 0)
    L.append(f"  profundidade ao entrar {entrada}, {'ao entrar na seguinte' if desfecho == 'saida' else 'máxima'} {fim}; "
             f"{decisoes} decisões x 0,4 s = {segundos:.2f} s")
    L.append("  ações executadas (prev_action) e profundidade: " + ", ".join(
        f"{regs[i + 1].get('prev_action')}@{regs[i + 1].get('distance')}" for i in range(s, j + 1) if i + 1 < len(regs)
        and not regs[i].get("done")))
    intervalos = parados = recuo = pegos = n_amostras = com_perigo = 0
    for i in range(s, j + 1):
        r = regs[i]
        if not r.get("done"):
            p = perigo_ativo(r.get("hazard"))
            if p is not None:
                n_amostras += 1
                com_perigo += int(p)
        if (i > s or not comeco) and not regs[i - 1].get("done"):
            pegos += max(0, int(r.get("pickups") or 0) - int(regs[i - 1].get("pickups") or 0))
        if r.get("done") or i + 1 >= len(regs):
            continue
        prox = regs[i + 1]
        acao = prox.get("prev_action")
        acao = int(acao) if acao is not None else -1
        if acao >= 0 and r.get("can_move", True) and not r.get("web"):
            intervalos += 1
            parados += int(acao in (4, 5) or (acao in (0, 1) and prox["distance"] == r["distance"]))
        queda = int(r["distance"]) - int(prox["distance"])
        if acao == 1 and 0 < queda <= 3:
            recuo += queda
    meta = cat[secao]
    alcancados = itens_ate(meta, meta["profundidade"] - 1 if desfecho == "saida" else fim - entrada)
    mao = {"desfecho": desfecho, "segundos": segundos, "celulas_avancadas": celulas, "intervalos": intervalos,
           "intervalos_parado": parados, "recuo_celulas": recuo, "amostras": n_amostras,
           "amostras_perigo_ao_lado": com_perigo, "pico_trauma": max(float(r.get("trauma") or 0) for r in trecho),
           "itens_pegos": pegos, "itens_alcancados": alcancados,
           "mecanica": str(regs[j].get("death_source") or "") if desfecho == "morte" else ""}
    lido = ind.ler_registro_bruto(caminho, cat)
    script = next(t for t in lido["travessias"] if t["partida"].endswith("_amb0") and t["secao"] == secao
                  and t["desfecho"] in ("saida", "morte"))
    return L, mao, script


def razao(a, b, fator=1.0):
    return None if not b else fator * a / b


def derivados(x: dict) -> dict:
    return {"tempo_por_celula": razao(x["segundos"], x["celulas_avancadas"]),
            "espera_pct": razao(x["intervalos_parado"], x["intervalos"], 100),
            "perigo_ao_lado_pct": razao(x["amostras_perigo_ao_lado"], x["amostras"], 100),
            "coleta_pct": razao(x["itens_pegos"], x["itens_alcancados"], 100)}


def comparar(L: list, mao: dict, script: dict) -> list:
    diferentes = []
    contas = {**mao, **derivados(mao)}
    dele = {**{k: script.get(k) for k in mao}, **derivados(script)}
    L.append(f"  {'conta':<26}{'à mão':>12}{'calcular_indicadores.py':>16}")
    for k, v in contas.items():
        w = dele[k]
        igual = (abs(v - w) < 1e-3) if isinstance(v, (int, float)) and isinstance(w, (int, float)) else v == w
        L.append(f"  {k:<26}{_t(v):>12}{_t(w):>16}  {'' if igual else '<- DIFERE'}")
        if not igual:
            diferentes.append(k)
    return diferentes


def _t(v) -> str:
    return "—" if v is None else (f"{v:.3f}" if isinstance(v, float) else str(v))


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description="Refaz à mão os indicadores de uma travessia (pessoas e agente) e compara "
                                                 "com o calcular_indicadores.py.")
    parser.add_argument("--secao", required=True)
    parser.add_argument("--controle", action="store_true", help="soma 1 às células da conta à mão: tem que dar DIFERE")
    args = parser.parse_args()
    linhas = []
    diferentes = []
    cat_evento = d.catalogo(vs.COMMIT_EVENTO)
    for pasta in ind.pastas_de_partida(str(vs.PESSOAS)):
        feito = conta_pessoas(pasta, args.secao, cat_evento, args.controle)
        if feito is not None:
            L, mao, script = feito
            diferentes += comparar(L, mao, script)
            linhas += L + [""]
            break
    L, mao, script = conta_agente(vs.brutos("manual")[0], args.secao, d.catalogo(vs.COMMIT_MEDICAO), args.controle)
    diferentes += comparar(L, mao, script)
    linhas += L
    print("\n".join(linhas))
    total = 2 * (len(mao) + 4)
    if diferentes:
        print(f"\nDIFERE: {', '.join(diferentes)}")
        return 1
    print(f"\nCONFERE: {total} de {total} contas iguais às do calcular_indicadores.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
