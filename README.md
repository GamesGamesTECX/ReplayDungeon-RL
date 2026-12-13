# ReplayDungeon RL

Código do trabalho de conclusão de curso *Desenvolvimento de agente autônomo baseado em aprendizado por reforço para
teste automatizado de seções em um jogo endless runner*, de Vinícius Hallmann.

*ReplayDungeon* é um jogo *endless runner* feito em Godot, em que o caminho é montado com seções de tipos diferentes. O
agente, treinado com PPO, joga todas as seções como um jogador competente, e as medidas de cada seção (mortes, tempo,
espera, proximidade do perigo, coleta) servem para ver se a experiência que ela entrega é a que o tipo dela promete.

## Estrutura

```
ReplayDungeon/       o jogo, em GDScript (Godot 4.2.2)
  ai/                o agente dentro do jogo: rede em GDScript e pesos exportados (policy_weights.json)
  addons/            plugin godot_rl_agents, que liga o jogo ao Python
  core/main/         as cenas principais (abaixo)
Godot RL/
  Scripts/           treinamento, medição e validação, em Python
  modelos/           o modelo treinado usado no trabalho
  requirements.txt   as bibliotecas do Python, com as versões
```

## Requisitos

- Godot 4.2.2 stable e, para exportar o jogo, os modelos de exportação da mesma versão.
- Python 3.11 (o trabalho usou o 3.11.9).
- Windows. Os comandos abaixo são do PowerShell.

## Jogar e ver o agente jogar dentro do jogo

Abra a pasta `ReplayDungeon/` no Godot 4.2.2. A cena principal do projeto é a do treinamento
(`core/main/main_agent.tscn`), que se conecta ao Python. Para jogar, abra e rode outra cena:

- `core/main/Main.tscn`: o jogo;
- `core/main/main_event.tscn`: a versão usada com o público, com as telas do evento;
- `core/main/main_agent_play.tscn`: o agente jogando sozinho, com os pesos de `ai/policy_weights.json`, sem Python.

## Preparar o Python

De dentro de `Godot RL/`:

```powershell
py -3.11 -m venv rl
.\rl\Scripts\python.exe -m pip install -r requirements.txt
```

Os scripts rodam como módulos, de dentro de `Godot RL/` (`-m Scripts.<pasta>.<script>`). Para ver as opções de qualquer
um, use `--help`.

## Exportar o jogo para o treinamento

O treinamento e a medição rodam o jogo exportado, não o editor. Com os modelos de exportação instalados, de dentro da
raiz do repositório:

```powershell
$GODOT = "C:\caminho\para\Godot_v4.2.2-stable_win64.exe"
New-Item -ItemType Directory -Force "Godot RL\binarios\treino" | Out-Null
& $GODOT --headless --path ReplayDungeon --export-release "Windows Treino" "../Godot RL/binarios/treino/ReplayDungeon_Treino.exe"
```

## Treinar

De dentro de `Godot RL/`:

```powershell
.\rl\Scripts\python.exe -m Scripts.treino.treinar --env_path binarios\treino\ReplayDungeon_Treino.exe --n_parallel 4 --speedup 16 --max_minutes 60 --experiment_name teste --save_model_path modelos\teste\meu_modelo.zip
```

Para parar e salvar antes do tempo, crie o arquivo `resultados\treino\_PARAR_treino.txt` ou use Ctrl+C. As curvas do
treinamento ficam em `curvas\` e abrem no TensorBoard:

```powershell
.\rl\Scripts\python.exe -m tensorboard.main --logdir curvas
```

## Ver o modelo treinado jogar

```powershell
.\rl\Scripts\python.exe -m Scripts.treino.treinar --inference --env_path binarios\treino\ReplayDungeon_Treino.exe --model_path modelos\v10_obs438_act6\2026-10-30_v10c3-run2-continuo.zip --viz --n_parallel 1 --speedup 1
```

O modelo usa ações amostradas da política, como na medição. A opção `--argmax` escolhe sempre a ação mais provável, e o
agente passa a travar e a morrer mais.

## Medir um modelo

A medição grava as decisões do modelo congelado em duas sementes e depois calcula as medidas de cada vida:

```powershell
.\rl\Scripts\python.exe -m Scripts.metricas.gravacao.gravar_registro_regua --env_path binarios\treino\ReplayDungeon_Treino.exe --model_path modelos\v10_obs438_act6\2026-10-30_v10c3-run2-continuo.zip --steps 48000 --seed 300 --speedup 16 --dump_raw resultados\gravacao\regua_s300.json
.\rl\Scripts\python.exe -m Scripts.metricas.gravacao.gravar_registro_regua --env_path binarios\treino\ReplayDungeon_Treino.exe --model_path modelos\v10_obs438_act6\2026-10-30_v10c3-run2-continuo.zip --steps 48000 --seed 301 --speedup 16 --dump_raw resultados\gravacao\regua_s301.json
.\rl\Scripts\python.exe -m Scripts.metricas.calculo.aplicar_regua --raw resultados\gravacao\regua_s300.json resultados\gravacao\regua_s301.json --modelo v10c3 --album
```

O ambiente não é reprodutível: a mesma semente não repete a mesma sequência de jogo.

## Levar um modelo para dentro do jogo

```powershell
.\rl\Scripts\python.exe -m Scripts.jogo.exportar_pesos modelos\v10_obs438_act6\2026-10-30_v10c3-run2-continuo.zip --out ..\ReplayDungeon\ai\policy_weights.json
```

## O que não está aqui

O repositório traz o código e o modelo, sem os dados. Ficam de fora os registros das partidas das pessoas no evento, os
registros do agente usados na monografia e as tabelas tiradas deles. Por isso, os scripts que comparam o agente com as
pessoas (`Scripts/validacao/` e `Scripts/metricas/calculo/conferir_partidas_evento.py`) e alguns testes não rodam sem
esses arquivos.

Esta é a versão mais recente do jogo. O modelo foi treinado e medido em uma versão um pouco anterior, e depois disso
mudaram o gerador de seções procedurais (a seção de risco), o tamanho do esqueleto, o mapa da seção 11 e a biblioteca de
peças do mapa. As medidas
feitas nesta versão podem não repetir as da monografia.

## Licença

O código está sob a licença MIT (`LICENSE`). Os modelos 3D, as imagens, as fontes, os sons, um shader e o plugin
godot_rl_agents são de terceiros ou da equipe, com a licença de cada um em `CREDITOS.md`.
