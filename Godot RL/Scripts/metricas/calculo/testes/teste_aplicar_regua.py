from Scripts import caminhos
import json
import os
from collections import Counter

from Scripts.metricas.calculo import aplicar_regua as me
ORIGINAL_REGUA = me.REGUA
from Scripts.metricas.calculo.aplicar_regua import (ABILITY, DOWN, GRID_SIZE, GRID_W, LEFT, RIGHT, SELF_RC, TYPE_OF_SOURCE, UP, WAIT,
                            analyze_trajectories, build_record, classify_death, grid_for_decision, grid_from_stacked,
                            metrics, platform_exit, split_lives, summarize_life, sweep_from_stacked)

GAME_SOURCES = ["spike", "saw", "spinner_double", "pusher", "fire_shooter", "one_fire_shooter", "bat_on_spot",
                "bat_circle", "esquentadinho_horizontal", "esquentadinho_circle", "skeleton", "falling_platform",
                "void", "trauma"]

failures = []


def check(label: str, got, expected) -> None:
    if got != expected:
        failures.append(f"  {label}: esperado {expected!r}, veio {got!r}")
    else:
        print(f"  OK  {label} = {got!r}")


def rec(action=UP, map_name="S1", **cells) -> dict:
    record = {
        "action": action, "can_move": True, "web": False,
        "self": "CHAO", "front": "CHAO", "front2": "CHAO", "left": "CHAO", "right": "CHAO", "back": "CHAO",
        "dt_self": -1.0, "dt_front": -1.0, "dt_front2": -1.0, "dt_dest": -1.0,
        "val_self": 0.0, "val_dest": 0.0, "done": False, "died": False, "source": None, "cause": None,
        "trauma": 0.0, "map": map_name, "ability_charge": 0.5,
    }
    record.update(cells)
    return record


def death(source: str, action=UP, map_name="S1", **cells) -> dict:
    return rec(action, map_name, done=True, died=True, source=source, **cells)


def life_through(sections: list, last: dict) -> list:
    return [rec(map_name="SpawnPad")] + [rec(map_name=s) for s in sections] + [last]


def test_perfect_vs_terrible() -> None:
    print("\n[1] perfeito x pessimo")
    timeout = rec(map_name="S3", done=True)
    perfect = [life_through(["S1", "S2"], dict(timeout)) for _ in range(3)]
    totals = Counter()
    for life in perfect:
        totals.update(summarize_life(life)[0])
    check("perfeito: morte evitavel por 100 secoes", metrics(totals)["morte_evitavel/por_100_secoes"], 0.0)
    check("perfeito: secoes atravessadas (2 por vida)", totals["secoes"], 6)
    terrible = [life_through(["S1"], death("void", map_name="S2", front="GAP")) for _ in range(3)]
    totals = Counter()
    for life in terrible:
        totals.update(summarize_life(life)[0])
    check("pessimo: morte evitavel por 100 secoes", metrics(totals)["morte_evitavel/por_100_secoes"], 100.0)


def test_hole() -> None:
    print("\n[2a] buraco")
    d = classify_death([death("void", front="GAP")])
    check("buraco com chao em volta: coluna", (d["tipo"], d["coluna"], d["evitavel"]), ("buraco", "frente_lado_espera", True))
    d = classify_death([death("void", self="AVISO", front="GAP", left="GAP", right="GAP", back="CHAO")])
    check("buraco, so atras ha chao", (d["coluna"], d["evitavel"]), ("so_recuar", True))
    d = classify_death([death("void", self="AVISO", front="GAP", left="GAP", right="LETHAL", back="GAP")])
    check("buraco sem saida nenhuma: fora da regua", (d["coluna"], d["evitavel"]), ("nenhuma", False))
    d = classify_death([death("void", front="CHAO")])
    check("void com destino de chao (perigo invisivel): fora da regua", (d["visivel"], d["evitavel"]), (False, False))
    d = classify_death([death("void", action=DOWN, self="AVISO", back="GAP", front="GAP", left="GAP", right="GAP")])
    check("recuou para o buraco sem outra saida: recuar nao e saida de si mesmo", d["coluna"], "nenhuma")
    d = classify_death([death("void", self="AVISO", front="GAP", left="AVISO", right="GAP", back="GAP")])
    check("aviso nao e saida quando o proprio pe nao desaba", d["coluna"], "nenhuma")
    d = classify_death([death("void", self="PLAT_CAINDO", front="GAP", left="AVISO", right="GAP", back="LETHAL")])
    check("em cima de plataforma desabando, aviso ao lado e saida", (d["coluna"], d["evitavel"]), ("frente_lado_espera", True))


def test_spike() -> None:
    print("\n[2b] spike")
    d = classify_death([death("spike", front="SPIKE_CIMA")])
    check("andou para spike levantado com chao em volta", (d["tipo"], d["evitavel"]), ("spike", True))
    d = classify_death([death("spike", front="SPIKE_BAIXO", dt_dest=0.2, val_dest=-0.45)])
    check("spike abaixado que o telegrafo dizia que ia subir", d["evitavel"], True)
    d = classify_death([death("spike", front="SPIKE_BAIXO", dt_dest=0.2, val_dest=-0.36)])
    check("spike abaixado que o telegrafo dizia que dava tempo: invisivel", (d["visivel"], d["evitavel"]), (False, False))
    d = classify_death([death("spike", action=WAIT, self="SPIKE_BAIXO", dt_dest=0.1, val_dest=-0.46)])
    check("esperou em cima de spike prestes a subir, com chao em volta", (d["coluna"], d["evitavel"]),
          ("frente_lado_espera", True))
    d = classify_death([death("spike_double", front="LETHAL")])
    check("outra fonte fica fora da regua", (d["tipo"], d["evitavel"]), ("outro", False))
    entered = rec(UP, front="SPIKE_BAIXO", dt_dest=0.2, val_dest=-0.45)
    d = classify_death([entered, death("spike", RIGHT, self="SPIKE_CIMA", right="MOEDA")])
    check("ja em cima do spike tentando sair: julga a entrada, uma decisao antes (album, spike/_nao_evitavel/01)",
          (d["evitavel"], d["julgada"]), (True, -1))
    early = rec(UP, front="SPIKE_BAIXO", dt_dest=0.9, val_dest=-0.43)
    d = classify_death([early, rec(UP, self="SPIKE_BAIXO", front="GOLEM"), death("spike", UP, self="SPIKE_CIMA", front="GOLEM")])
    check("entrou com folga e ficou preso no golem: fora da regua (album, spike/_nao_evitavel/03)", d["evitavel"], False)
    stayed = rec(WAIT, self="SPIKE_BAIXO", dt_dest=0.2, val_dest=-0.46)
    d = classify_death([early, stayed, death("spike", UP, self="SPIKE_CIMA")])
    check("ficou parado em cima do spike que ia subir: conta a espera", (d["evitavel"], d["julgada"]), (True, -1))


def test_platform() -> None:
    print("\n[2c] plataforma que cai")
    on = {"self": "PLAT_CAINDO", "front": "LETHAL", "left": "GAP", "right": "GAP", "back": "GAP"}
    life = [rec(**on), rec(action=WAIT, **dict(on, left="CHAO")), rec(action=WAIT, **on),
            death("falling_platform", action=WAIT, **on)]
    d = classify_death(life)
    check("parado com chao ao lado no meio da janela", (d["tipo"], d["coluna"], d["evitavel"], d["janela"]),
          ("plataforma", "frente_lado_espera", True, 4))
    life = [rec(UP, **dict(on, left="CHAO")), death("falling_platform", action=WAIT, **on)]
    check("andar pela fileira nao conta como saida perdida", classify_death(life)["coluna"], "nenhuma")
    life = [rec(WAIT, **dict(on, front="PLATAFORMA")), death("falling_platform", action=WAIT, **on)]
    check("parado com plataforma intacta a frente (relogio novo): conta", classify_death(life)["evitavel"], True)
    life = [rec(WAIT, **dict(on, front="AVISO")), death("falling_platform", action=WAIT, **dict(on, front="AVISO"))]
    check("esperou com o caminho a frente aberto em aviso (o spinner liberou)", classify_death(life)["coluna"],
          "frente_lado_espera")
    life = [rec(**dict(on, back="CHAO")), death("falling_platform", action=WAIT, **dict(on, back="CHAO"))]
    check("so recuar salvava", classify_death(life)["coluna"], "so_recuar")
    life = [rec(**on), death("falling_platform", action=WAIT, **on)]
    check("sem saida nenhuma", classify_death(life)["evitavel"], False)
    life = [rec(**on), death("falling_platform", action=LEFT, **dict(on, left="CHAO"))]
    check("tomou a saida na ultima decisao e caiu no caminho: nao conta como perdida", classify_death(life)["coluna"], "nenhuma")
    life = [rec(**dict(on, right="CHAO")), rec(action=WAIT, **dict(on, self="GAP")), death("falling_platform", action=WAIT, **dict(on, self="GAP"))]
    check("janela atravessa as decisoes em que o pe ja le buraco", classify_death(life)["janela"], 3)


def test_moving() -> None:
    print("\n[2d] perigos que se movem (regua v2)")
    d = classify_death([death("esquentadinho_horizontal", front="LETHAL", val_dest=-0.8)])
    check("andou para o inimigo (ou a proxima celula dele no trilho) com chao em volta", (d["tipo"], d["evitavel"]),
          ("inimigo", True))
    d = classify_death([death("bat_circle", front="AVISO", val_dest=-0.33)])
    check("pisar na rota do inimigo (aviso -0,33) e jogada legal: invisivel", (d["visivel"], d["evitavel"]),
          (False, False))
    d = classify_death([death("esquentadinho_circle", action=WAIT, self="LETHAL", val_self=-0.8, val_dest=-0.8)])
    check("esperou com a propria celula marcada como a proxima do inimigo", (d["coluna"], d["evitavel"]),
          ("frente_lado_espera", True))
    entered = rec(UP, front="AVISO", val_dest=-0.46)
    d = classify_death([entered, death("saw", RIGHT, self="AVISO", val_self=-0.46, right="AVISO", val_dest=-0.33)])
    check("entrou onde a serra chega ja e morreu na seguinte: julga a entrada", (d["tipo"], d["evitavel"], d["julgada"]),
          ("serra", True, -1))
    d = classify_death([death("saw", front="AVISO", val_dest=-0.34)])
    check("previsao longe (a serra chega em 5 decisoes): invisivel", d["evitavel"], False)
    d = classify_death([rec(UP, front="AVISO", val_dest=-0.46), death("skeleton", UP, front="CHAO", val_dest=0.0)])
    check("nao julga a decisao anterior se ele nao estava em cima do perigo", (d["visivel"], d["evitavel"]),
          (False, False))
    d = classify_death([death("spinner_double", front="AVISO", val_dest=-0.45)])
    check("andou para o quadrante que o spinner varre agora", (d["tipo"], d["evitavel"]), ("spinner_pusher", True))
    d = classify_death([death("pusher", action=WAIT, self="LETHAL", val_self=-0.82, val_dest=-0.82)])
    check("ficou no caminho do braco do pusher com chao ao lado", (d["tipo"], d["evitavel"]), ("spinner_pusher", True))
    d = classify_death([death("bat_circle", self="AVISO", val_self=-0.33, front="LETHAL", val_dest=-0.8,
                              left="GAP", right="GAP", back="GAP")])
    check("inimigo a frente e buraco no resto: nenhuma saida, fora", (d["coluna"], d["evitavel"]), ("nenhuma", False))


def test_regua_v3() -> None:
    print("\n[2h] regua v3 (30 Out): o erro antes da decisao fatal")
    trapped = {"self": "AVISO", "front": "GAP", "left": "GAP", "right": "GAP", "back": "GAP"}
    life = [rec(UP, front="AVISO"), rec(UP, **dict(trapped, front="AVISO")), death("void", UP, **trapped)]
    d = classify_death(life)
    check("buraco sem saida: saiu do chao firme para o aviso e nao voltou", (d["evitavel"], d["coluna"], d["julgada"]),
          (True, "frente_lado_espera", -2))
    me.REGUA = 2
    check("controle: a regua v2 deixa o mesmo caso de fora", classify_death(life)["evitavel"], False)
    me.REGUA = ORIGINAL_REGUA
    life = [rec(UP, front="PLATAFORMA"), rec(UP, **dict(trapped, self="PLATAFORMA", front="AVISO")),
            death("void", UP, **trapped)]
    check("saiu do chao firme para plataforma intacta: nao conta (e a regra da entrada fechada)",
          classify_death(life)["evitavel"], False)
    life = [rec(UP, front="AVISO")] + [rec(UP, **dict(trapped, front="AVISO")) for _ in range(9)] + [death("void", UP, **trapped)]
    check("chao firme fora da janela de 8 decisoes: nao conta", classify_death(life)["evitavel"], False)
    life = [rec(UP, front="SPIKE_BAIXO", val_dest=-0.45), death("void", LEFT, **dict(trapped, self="SPIKE_BAIXO"))]
    check("entrou no spike que o telegrafo dizia que ia subir e fugiu para o buraco", classify_death(life)["evitavel"], True)
    life = [rec(UP, front="SPIKE_BAIXO", val_dest=-0.36), death("void", LEFT, **dict(trapped, self="SPIKE_BAIXO"))]
    check("entrou no spike com folga: nao conta", classify_death(life)["evitavel"], False)
    r, c = SELF_RC
    near = _grid({(r - 1, c): -0.33, (r - 1, c - 2): -0.8})
    far = _grid({(r - 1, c): -0.33, (r - 4, c - 2): -0.8})
    entered = rec(UP, self="PLAT_CAINDO", front="AVISO", back="CHAO", left="GAP", right="GAP", val_dest=-0.33, grid=near)
    d = classify_death([entered, death("esquentadinho_horizontal", UP, self="LETHAL", val_self=-0.8, front="CHAO",
                                       left="GAP", right="GAP", back="PLAT_CAINDO")])
    check("caso 10: pisou na rota com o esquentadinho a 2 casas, chao atras", (d["evitavel"], d["coluna"], d["julgada"]),
          (True, "so_recuar", -1))
    d = classify_death([rec(UP, front="AVISO", val_dest=-0.33, grid=near),
                        death("bat_circle", WAIT, self="AVISO", val_self=-0.33, left="GAP", right="GAP", back="GAP")])
    check("morreu ja em cima da rota: julga a entrada", (d["evitavel"], d["julgada"]), (True, -1))
    d = classify_death([rec(UP, front="AVISO", val_dest=-0.33, grid=far),
                        death("bat_circle", WAIT, self="AVISO", val_self=-0.33, left="GAP", right="GAP", back="GAP")])
    check("pisou na rota com o inimigo a 5 casas: jogada legal", d["evitavel"], False)
    me.REGUA = 2
    d = classify_death([entered, death("esquentadinho_horizontal", UP, self="LETHAL", val_self=-0.8, front="CHAO",
                                       left="GAP", right="GAP", back="PLAT_CAINDO")])
    check("controle: a regua v2 julga o caso 10 como antes (nao evitavel)", d["evitavel"], False)
    me.REGUA = ORIGINAL_REGUA


def test_regua_v31() -> None:
    print("\n[2i] regua v3.1 (30 Out): opcao = o que nao mata na proxima decisao")
    r, c = SELF_RC
    clear = _grid({(r, c + 1): -0.34, (r - 1, c + 1): 0.0})
    on_warning = {"self": "AVISO", "front": "GAP", "left": "GAP", "right": "AVISO", "back": "PLAT_CAINDO"}
    vals = [-0.34, -1.0, 0.0, -1.0, -0.34, -0.617]
    d = classify_death([death("void", UP, vals=vals, grid=clear, **on_warning)])
    check("secao 62: em cima de armadilha desativada, outra ao lado e buraco a frente", (d["evitavel"], d["coluna"]),
          (True, "frente_lado_espera"))
    me.REGUA = 3
    check("controle: a v3 deixava o mesmo caso de fora", classify_death([death("void", UP, vals=vals, grid=clear, **on_warning)])["evitavel"], False)
    me.REGUA = ORIGINAL_REGUA
    imminent = [-0.44, -1.0, 0.0, -1.0, -0.44, -0.617]
    d = classify_death([death("void", UP, vals=imminent, grid=clear, **on_warning)])
    check("perigo chegando na proxima decisao (abaixo de -0,40): nao e opcao", d["evitavel"], False)
    near = _grid({(r, c + 1): -0.34, (r - 1, c + 1): 0.0, (r - 1, c + 2): -0.8})
    d = classify_death([death("void", UP, vals=vals, grid=near, **on_warning)])
    check("letal a ate 3 casas: nao e opcao", d["evitavel"], False)
    d = classify_death([death("void", UP, vals=vals, **on_warning)])
    check("sem grade nao da para ver o inimigo: nao conta", d["evitavel"], False)
    web = dict(on_warning, right="WEB")
    d = classify_death([death("void", UP, vals=[-0.44, -1.0, 0.0, -1.0, -0.3, -0.617], grid=clear, **web)])
    check("pe em perigo chegando, teia ao lado: so a teia salva, e conta", (d["evitavel"], d["coluna"]),
          (True, "frente_lado_espera"))
    held = dict(on_warning, self="WEB", right="WEB")
    d = classify_death([death("void", UP, vals=[-0.25, -1.0, 0.0, -1.0, -0.25, -0.617], grid=clear, **held)])
    check("armadilha desativada pela habilidade (-0,25): conta como opcao", d["evitavel"], True)


def test_projectile() -> None:
    print("\n[2e] projetil")
    d = classify_death([death("one_fire_shooter", front="AVISO", val_dest=-0.33)])
    check("andou para o caminho marcado do tiro em voo", (d["tipo"], d["evitavel"]), ("projetil", True))
    d = classify_death([death("fire_shooter", front="LETHAL", val_dest=-0.8)])
    check("andou para a celula do projetil", d["evitavel"], True)
    totals, _ = summarize_life([rec(map_name="S0"), death("one_fire_shooter", front="CHAO", val_dest=0.0)])
    check("tiro que nao aparecia na visao: fora da regua, no numero proprio",
          (totals["evitavel"], totals["tiro_nao_visivel"]), (0, 1))


def test_trauma() -> None:
    print("\n[2f] trauma")
    blocked = {"front": "LETHAL", "left": "GAP", "right": "GAP"}
    life = [rec(WAIT, front="CHAO")] + [rec(WAIT, **blocked) for _ in range(5)] + [death("trauma", WAIT, **blocked)]
    d = classify_death(life)
    check("ficou parado com a frente livre nas ultimas 10 decisoes", (d["tipo"], d["evitavel"], d["julgada"]),
          ("trauma", True, -6))
    life = [rec(WAIT, front="CHAO")] + [rec(WAIT, **blocked) for _ in range(12)] + [death("trauma", WAIT, **blocked)]
    check("passo livre fora da janela de 10 decisoes nao conta", classify_death(life)["evitavel"], False)
    life = [rec(LEFT, **blocked), rec(WAIT, **dict(blocked, left="CHAO")), death("trauma", WAIT, **blocked)]
    check("parado com o lado livre", classify_death(life)["evitavel"], True)
    life = [rec(LEFT, **dict(blocked, front="CHAO")), death("trauma", RIGHT, **blocked)]
    check("andou de lado com a frente livre", classify_death(life)["evitavel"], True)
    r, c = SELF_RC
    closed = _grid({(r - 1, c): 0.5, (r - 2, c): 0.5, (r - 3, c): -0.8})
    opened = _grid({(r - 1, c): 0.5, (r - 2, c): 0.5, (r - 3, c): 0.0})
    life = [rec(WAIT, **dict(blocked, front="PLATAFORMA"), grid=closed), death("trauma", WAIT, **blocked)]
    check("plataforma a frente com a saida fechada nao e passo livre: esperar era o certo",
          classify_death(life)["evitavel"], False)
    life = [rec(WAIT, **dict(blocked, front="PLATAFORMA"), grid=opened), death("trauma", WAIT, **blocked)]
    check("plataforma a frente com a saida aberta e passo livre", classify_death(life)["evitavel"], True)


def test_closed_entry() -> None:
    print("\n[2g] entrada na plataforma com a saida fechada")
    r, c = SELF_RC
    closed = _grid({(r - 1, c): 0.5, (r - 2, c): 0.5, (r - 3, c): -0.8})
    opened = _grid({(r - 1, c): 0.5, (r - 2, c): 0.5, (r - 3, c): 0.0})
    stuck = {"front": "LETHAL", "left": "GAP", "right": "GAP"}
    entry = rec(UP, front="PLATAFORMA", grid=closed)
    back_off = rec(DOWN, self="PLAT_CAINDO", **stuck)
    d = classify_death([entry, back_off, rec(LEFT, **stuck), rec(RIGHT, **stuck), death("trauma", WAIT, **stuck)])
    check("pisou com a saida fechada, recuou e morreu de trauma: julga a ENTRADA (album pisou_saida_fechada/10)",
          (d["tipo"], d["source"], d["evitavel"], d["julgada"]), ("entrada_fechada", "trauma", True, -4))
    crossed = [entry, rec(UP, self="PLAT_CAINDO", front="CHAO"), rec(UP, **stuck), death("trauma", WAIT, **stuck)]
    check("passou da fileira depois de entrar: a morte seguinte nao e culpa da entrada",
          classify_death(crossed)["evitavel"], False)
    other_map = [entry, back_off, death("trauma", WAIT, map_name="S2", **stuck)]
    check("morte em outra secao nao e culpa da entrada", classify_death(other_map)["evitavel"], False)
    opened_life = [rec(UP, front="PLATAFORMA", grid=opened), back_off, death("trauma", WAIT, **stuck)]
    check("entrada com a saida aberta nao conta", classify_death(opened_life)["evitavel"], False)
    d = classify_death([entry, back_off, death("void", front="GAP")])
    check("morte que a propria regra ja julga evitavel continua no tipo dela", (d["tipo"], d["evitavel"]),
          ("buraco", True))


def test_coverage() -> None:
    print("\n[3b] cobertura")
    check("toda fonte de morte do jogo tem regra", [s for s in GAME_SOURCES if s not in TYPE_OF_SOURCE], [])
    totals = Counter()
    for life in ([rec(map_name="S0"), death("skeleton", map_name="S1")],
                 [rec(map_name="S0"), death("algo_novo", map_name="S1")]):
        totals.update(summarize_life(life)[0])
    check("cobertura: 1 de 2 mortes tem regra", metrics(totals)["morte_evitavel/cobertura_pct_mortes"], 50.0)
    check("fonte sem regra conta no fora da regua", totals["fora"], 1)


def test_counters() -> None:
    print("\n[3] habilidade, parado, secoes")
    life = [rec(map_name="SpawnPad"), rec(ABILITY, ability_charge=0.5), rec(ABILITY, ability_charge=1.0),
            rec(WAIT), rec(map_name="S2"), rec(map_name="S1"), rec(map_name="S2"),
            rec(map_name="S3", can_move=False), death("skeleton", map_name="S3")]
    totals, _ = summarize_life(life)
    check("decisoes vivas (can_move falso fica fora)", totals["decisoes"], 8)
    check("ability sem carga", totals["ability_sem_carga"], 1)
    check("parado = WAIT + ability sem carga", totals["parado"], 2)
    check("secoes atravessadas (S1, S2; a da morte nao)", totals["secoes"], 2)
    born_in_base = [rec(map_name="Base"), rec(map_name="S1"), rec(map_name="Base"), death("skeleton", map_name="S2")]
    check("a Base onde a vida nasce nao conta, nem quando ele volta a ela (desde 17 Out)",
          summarize_life(born_in_base)[0]["secoes"], 1)


def _grid(cells: dict) -> list:
    grid = [-1.0] * GRID_SIZE
    for (row, col), value in cells.items():
        grid[row * GRID_W + col] = value
    grid[SELF_RC[0] * GRID_W + SELF_RC[1]] = 0.0
    return grid


def test_platform_exit() -> None:
    print("\n[4] saida da fileira de plataformas")
    r, c = SELF_RC
    chain = {(r - 1, c): 0.5, (r - 2, c): 0.5}
    check("fileira com letal no fim: fechada", platform_exit(_grid({**chain, (r - 3, c): -0.8}), UP), False)
    check("fileira com chao no fim: aberta", platform_exit(_grid({**chain, (r - 3, c): 0.0}), UP), True)
    check("fileira com chao ao lado: aberta", platform_exit(_grid({**chain, (r - 2, c - 1): 0.0}), UP), True)
    check("fileira com aviso (varredura) no fim: aberta", platform_exit(_grid({**chain, (r - 3, c): -0.4}), UP), True)
    long_chain = {(row, c): 0.5 for row in range(0, r)}
    check("fileira que sai da visao: desconhecida", platform_exit(_grid(long_chain), UP), None)
    check("sem grade: desconhecida", platform_exit(None, UP), None)
    entry = rec(UP, front="PLATAFORMA", grid=_grid({**chain, (r - 3, c): -0.8}))
    blind = rec(UP, front="PLATAFORMA")
    totals, _ = summarize_life([entry, blind, death("skeleton")])
    check("entradas em plataforma / lidas / com saida fechada",
          (totals["entradas_plataforma"], totals["entradas_lidas"], totals["pisou_saida_fechada"]), (2, 1, 1))


def test_record_and_grid() -> None:
    print("\n[4b] registro e grade da obs")
    per = 124
    stacked = [0.0] * (per * 3) + [float(i) for i in range(per)]
    check("grade = os primeiros 105 do quadro mais novo", grid_from_stacked(stacked, 4)[:3] + grid_from_stacked(stacked, 4)[-1:],
          [0.0, 1.0, 2.0, 104.0])
    ctx = {"hazard": [0.0] * 6, "spike_dt": [-1.0] * 6, "map_name": "S1"}
    check("registro sem grade nao ganha o campo (dumps antigos continuam iguais)", "grid" in build_record(ctx, UP, {}, False), False)
    check("registro com grade leva a grade", len(build_record(ctx, UP, {}, False, [0.0] * GRID_SIZE)["grid"]), GRID_SIZE)
    frame = [0.0] * (per - 7) + [0.1, 0.2, 0.3, 0.4, 0.5] + [0.8, 0.9]
    check("marcas de varredura = os 5 valores antes dos 2 da habilidade", sweep_from_stacked([0.0] * (per * 3) + frame, 4),
          [0.1, 0.2, 0.3, 0.4, 0.5])


def test_grid_candidate2() -> None:
    print("\n[4c] grade do candidato 2 (obs em canais, 438 por quadro)")
    per = 438
    unico = [round(-i / 1000.0, 3) for i in range(GRID_SIZE)]
    canais = [1.0] * (4 * GRID_SIZE) + [0.0] * 11 + [0.1, 0.2, 0.3, 0.4, 0.5] + [0.8, 0.9]
    stacked = [0.0] * (per * 3) + canais
    check("info com vision_grid: a grade e a do info", grid_for_decision({"vision_grid": unico}, stacked, 4), unico)
    check("CONTROLE: os 105 primeiros do quadro de 438 sao o canal entrar, nao a grade",
          grid_from_stacked(stacked, 4) == unico, False)
    old = [0.0] * (124 * 3) + [float(i) for i in range(124)]
    check("candidato 1 (info sem vision_grid): a grade e a do quadro", grid_for_decision({"map_name": "S1"}, old, 4),
          grid_from_stacked(old, 4))
    check("sem info: a grade e a do quadro", grid_for_decision(None, old, 4), grid_from_stacked(old, 4))
    check("varredura no quadro de 438 = os 5 antes dos 2 da habilidade", sweep_from_stacked(stacked, 4),
          [0.1, 0.2, 0.3, 0.4, 0.5])


def _session_platform_count(trajectories: list) -> tuple:
    safe = {"CHAO", "MOEDA", "BAU", "PLATAFORMA"}
    forward = back_only = none = 0
    for env in trajectories:
        for i, r in enumerate(env):
            if not (r["died"] and r["source"] == "falling_platform"):
                continue
            j = i
            while j - 1 >= 0 and env[j - 1]["self"] == "PLAT_CAINDO" and not env[j - 1]["died"]:
                j -= 1
            window = [env[x] for x in range(max(j, i - 8), i + 1) if env[x]["self"] == "PLAT_CAINDO"] or [env[i]]
            if any(w[k] in safe for w in window for k in ("front", "left", "right")):
                forward += 1
            elif any(w["back"] in safe for w in window):
                back_only += 1
            else:
                none += 1
    return forward, back_only, none


def test_real_dumps() -> None:
    print("\n[5] CONTROLE nos dumps reais do v7zero-run2")
    expected_session = {300: (73, 21, 6), 301: (80, 43, 7)}
    for seed, expected in expected_session.items():
        path = os.path.join(caminhos.ARQUIVO_2026_11_20, "metrics", f"_raw_v7zero-run2_seed{seed}.json")
        if not os.path.exists(path):
            print(f"  (pulado: {path} nao existe)")
            continue
        with open(path, encoding="utf-8") as f:
            trajectories = json.load(f)
        totals, cases = analyze_trajectories(trajectories)
        died = [r for env in trajectories for r in env if r["died"]]
        check(f"s{seed} mortes da regua = mortes do arquivo", totals["mortes"], len(died))
        sources = Counter(r["source"] for r in died)
        check(f"s{seed} mortes por fonte iguais as do arquivo",
              {k: totals["fonte:" + k] for k in sources}, dict(sources))
        check(f"s{seed} vidas = episodios encerrados", totals["vidas"], sum(len(split_lives(t)) for t in trajectories))
        check(f"s{seed} contagem de plataforma da sessao de 21 Out", _session_platform_count(trajectories), expected)
        platform = Counter(c["death"]["coluna"] for c in cases if c["death"] and c["death"]["tipo"] == "plataforma")
        print(f"      (definicao da regua, plataforma: {dict(platform)})")


class _FakeLogger:
    def __init__(self):
        self.values = {}

    def record(self, key, value):
        self.values[key] = value


def _info(map_name: str, hazard=None, **extra) -> dict:
    info = {"map_name": map_name, "hazard": hazard or [0.0] * 6, "spike_dt": [-1.0] * 6, "can_move": True,
            "ability_charge": 0.5}
    info.update(extra)
    return info


def test_training_callback() -> None:
    print("\n[6] callback do treino (familia treino/), com passos simulados")
    from types import SimpleNamespace

    import numpy as np

    from Scripts.treino.treinar import MorteEvitavelCallback

    callback = MorteEvitavelCallback(n_stack=4)
    env = SimpleNamespace(num_envs=1)
    callback.model = SimpleNamespace(logger=_FakeLogger(), get_env=lambda: env)
    callback._on_training_start()
    obs = {"obs": np.zeros((1, 124 * 4))}
    gap_right = [0.0, 0.0, 0.0, 0.0, -1.0, 0.0]
    steps = [
        (UP, _info("SpawnPad"), False),
        (UP, _info("S1"), False),
        (UP, _info("S2", hazard=gap_right), False),
        (RIGHT, _info("S2", died=True, death_source="void", death_cause="fall"), True),
    ]
    for index, (action, info, done) in enumerate(steps):
        callback.locals = {"actions": np.array([[action]]), "infos": [info], "dones": np.array([done]), "new_obs": obs}
        callback._on_step()
        if index == 2:
            check("a decisao gravada leva a grade do quadro mais novo", len(callback.open_lives[0][-1]["grid"]), GRID_SIZE)
    callback._on_rollout_end()
    values = callback.model.logger.values
    check("vidas na janela", values.get("treino/contagem/vidas"), 1)
    check("andou para o buraco com chao em volta: evitavel por 100 secoes (1 morte, 1 secao)",
          values.get("treino/morte_evitavel/por_100_secoes"), 100.0)

    print("\n[6b] callback do treino no candidato 2: a grade gravada vem do info, nao do quadro de 438")
    callback = MorteEvitavelCallback(n_stack=4)
    callback.model = SimpleNamespace(logger=_FakeLogger(), get_env=lambda: env)
    callback._on_training_start()
    obs = {"obs": np.ones((1, 438 * 4))}
    unico = [round(-i / 1000.0, 3) for i in range(GRID_SIZE)]
    for action, info, done in [(UP, _info("S1", vision_grid=unico), False), (UP, _info("S1", vision_grid=unico), False)]:
        callback.locals = {"actions": np.array([[action]]), "infos": [info], "dones": np.array([done]), "new_obs": obs}
        callback._on_step()
    check("grade gravada = info[vision_grid]", callback.open_lives[0][-1]["grid"], unico)


def main() -> int:
    test_perfect_vs_terrible()
    test_hole()
    test_spike()
    test_platform()
    test_moving()
    test_regua_v3()
    test_regua_v31()
    test_projectile()
    test_trauma()
    test_closed_entry()
    test_coverage()
    test_counters()
    test_platform_exit()
    test_record_and_grid()
    test_grid_candidate2()
    test_real_dumps()
    test_training_callback()
    if failures:
        print(f"\nFALHOU ({len(failures)}):")
        print("\n".join(failures))
        return 1
    print("\nTODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
