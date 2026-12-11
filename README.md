# Controlador de Três Elevadores

## Compilar e simular o prédio

Use Python 3.10 ou posterior com GHDL. A suíte foi executada com GHDL 6.1.0, backend mcode, em VHDL-2008. Se o executável estiver fora do PATH, use a variável de ambiente GHDL ou passe o caminho com --ghdl.

~~~sh
python sim/run.py analyze
python sim/run.py test
python sim/run.py test --scenario 8
python sim/run.py test-unit
~~~

O Makefile oferece os atalhos make analyze, make test, make test CASE=8 e make test-unit. Os logs e o resumo de cada rodada ficam em sim/logs/<execução> e as ondas em sim/waveforms/<execução>. Um teste que falha ou fica bloqueado faz o comando retornar código diferente de zero.

Veja [os comandos de simulação e captura](sim/scripts_de_simulacao.txt) e [a seção de integração e verificação para o relatório](docs/report/secao_integrante4.md).

### Atribuições externas durante a manutenção

`building_controller.out_of_service(i)` chega à PC, à PO e ao escalonador.
Na borda que amostra a manutenção, a PO limpa seus dois vetores externos e
ignora qualquer atribuição em trânsito. O escalonador torna a cabine
inelegível e libera suas atribuições, mantendo os pedidos de hall pendentes
para novo despacho. A limpeza não altera `r_local_req`, que continua
aceitando pedidos locais. O reset global tem prioridade sobre a manutenção.

Em operação, uma atribuição em trânsito para o andar cuja abertura é
confirmada na mesma borda já conta como atendida no escalonador. O controlador
local impede que esse pulso volte a registrar o pedido na PO. Os demais
pedidos simultâneos continuam sendo registrados normalmente.

`elevator_datapath` e `global_scheduler` têm a entrada `out_of_service` com
valor padrão inativo. As portas públicas do prédio e do controlador local
mantêm suas interfaces. Além da rajada original, o cenário C08 verifica a
reatribuição, o retorno antes e depois do atendimento, a concorrência com o
despacho e os dois sentidos de uma chamada no mesmo andar.

## Relatório em Typst

O [arquivo principal](docs/report/main.typ) usa o modelo IEEE do relatório anterior. Execute o comando abaixo a partir da raiz do repositório. Para reproduzir a tipografia do modelo, instale as fontes TeX Gyre Termes e TeX Gyre Cursor ou forneça a pasta das fontes com `--font-path`.

~~~sh
typst compile --root . docs/report/main.typ relatorio-rascunho.pdf
~~~

O fonte inclui os resultados da rodada com a Parte Operativa integrada e indica onde inserir as seções dos integrantes 1, 2 e 3. O PDF de entrega será gerado depois da consolidação das seções e da validação final.

## Contrato do Controlador Local e PC (Integrante 2)

> **Situação:** as interfaces de `elevator_control_unit` e `elevator_controller` estão congeladas, e a `architecture rtl` da PC (`src/elevator_control_unit.vhd`) está implementada. Com a PO de `src/elevator_datapath.vhd`, o testbench `tb/tb_elevator_controller.vhd` passa em todos os cenários: 1, 2, 3, 4 e a parte local do 10.

**Arquivos do Integrante 2:**

| Arquivo | Conteúdo |
|---|---|
| [docs/diagrams/fsm_elevator.md](docs/diagrams/fsm_elevator.md) | Especificação completa da FSM: transições, ações por estado e exemplo ciclo a ciclo |
| [docs/diagrams/fsm_elevator.png](docs/diagrams/fsm_elevator.png) | Diagrama final de estados, gerado a partir de [docs/diagrams/fsm_elevator.dot](docs/diagrams/fsm_elevator.dot) |
| [src/elevator_control_unit.vhd](src/elevator_control_unit.vhd) | PC do elevador (`architecture rtl`) |
| [src/elevator_controller.vhd](src/elevator_controller.vhd) | Controlador local: liga a PO e a PC |
| [tb/tb_elevator_controller.vhd](tb/tb_elevator_controller.vhd) | Testbench do controlador local (ver [Testbench do controlador local](#testbench-do-controlador-local)) |
| [docs/diagrams/fsm_elevator_artigo.dot](docs/diagrams/fsm_elevator_artigo.dot) | Versão compacta do diagrama para o relatório (figura `fsm_pc.svg`) |
| [scripts/waveforms/generate_local_controller_waveform.py](scripts/waveforms/generate_local_controller_waveform.py) | Gera a forma de onda do cenário 2 para o relatório (figura `onda_pc.svg`) |
| `controle-local.typ`, no projeto Typst do grupo | Seção "Parte de Controle e controlador local" do relatório |

### Interfaces congeladas

Nenhuma porta abaixo deve mudar. As duas entidades já estão instanciadas e ligadas em `src/elevator_controller.vhd` e `src/building_controller.vhd`.

#### `elevator_control_unit`: PC ↔ PO

| Grupo | Porta | Dir. | Tipo | Significado |
|---|---|---|---|---|
| Controle | `clk` | in | `std_logic` | Clock (borda de subida) |
| | `reset` | in | `std_logic` | Síncrono, ativo em `'1'` |
| | `start` | in | `std_logic` | Habilita a operação (nível) |
| | `out_of_service` | in | `std_logic` | Manutenção |
| Status da PO | `current_floor` | in | `floor_valid_t` | Andar atual |
| | `current_dir` | in | `direction_t` | Direção registrada na PO |
| | `has_req_here` | in | `std_logic` | Existe pedido no andar atual |
| | `has_req_above` | in | `std_logic` | Existe pedido acima |
| | `has_req_below` | in | `std_logic` | Existe pedido abaixo |
| | `door_timer_done` | in | `std_logic` | Fim do tempo de porta aberta |
| Comandos para a PO | `cmd_inc_floor` | out | `std_logic` | Sobe 1 andar na próxima borda |
| | `cmd_dec_floor` | out | `std_logic` | Desce 1 andar na próxima borda |
| | `cmd_set_dir` | out | `direction_t` | Direção a carregar |
| | `cmd_load_dir` | out | `std_logic` | Carrega `cmd_set_dir` na próxima borda |
| | `cmd_clear_floor` | out | `std_logic` | Apaga o pedido de `current_floor` |
| | `cmd_door_cnt_rst` | out | `std_logic` | Zera o contador da porta |
| | `cmd_door_cnt_en` | out | `std_logic` | Habilita a contagem da porta |
| Saídas externas | `fsm_state` | out | `elevator_state_t` | Estado atual da FSM |
| | `service_done` | out | `std_logic` | Pulso de 1 ciclo: atendimento concluído |
| | `serviced_floor` | out | `floor_valid_t` | Andar atendido (válido com `service_done = '1'`) |
| | `serviced_dir` | out | `direction_t` | Direção atendida (válida com `service_done = '1'`) |

#### `elevator_controller`: Elevador ↔ Escalonador/Top-level

| Porta | Dir. | Tipo | Ligação em `building_controller` | Vai/vem de |
|---|---|---|---|---|
| `clk`, `reset`, `start` | in | `std_logic` | portas do top-level | PO e PC (`start` só PC) |
| `out_of_service` | in | `std_logic` | `out_of_service(i)` | PC |
| `local_req_floor` | in | `floor_raw_t` | `local_req_floor` (barramento comum aos 3) | PO |
| `local_req_valid` | in | `std_logic` | demux de `local_req_valid` por `local_req_elev` | PO |
| `ext_assign_floor` | in | `floor_valid_t` | `global_scheduler.assign_floor(i)` | PO |
| `ext_assign_dir` | in | `direction_t` | `global_scheduler.assign_dir(i)` | PO |
| `ext_assign_valid` | in | `std_logic` | `global_scheduler.assign_valid(i)` | PO |
| `current_floor` | out | `floor_valid_t` | `elev_floor(i)` | PO |
| `current_dir` | out | `direction_t` | `elev_dir(i)` | PO |
| `fsm_state` | out | `elevator_state_t` | `elev_state(i)` | PC |
| `service_done` | out | `std_logic` | `elev_service_done(i)` | PC |
| `serviced_floor` | out | `floor_valid_t` | `elev_serviced_flr(i)` | PC |
| `serviced_dir` | out | `direction_t` | `elev_serviced_dir(i)` | PC |
| `invalid_floor_err` | out | `std_logic` | OR em `invalid_floor_err` do top-level | PO |

### Decisões de comportamento fechadas

- **`reset`:** síncrono e ativo em `'1'`. Leva a FSM para `ST_IDLE`.
- **`start`:** enquanto estiver em `'0'`, a FSM permanece em `ST_IDLE` sem emitir comandos de movimento ou de porta. Em `'1'`, opera normalmente.
- **Movimento:** `cmd_inc_floor` e `cmd_dec_floor` valem 1 andar por ciclo de clock. A PO garante o travamento nos limites 0 e 32.
- **Sequência de porta:**
  1. `ST_DOOR_OPENING`, 1 ciclo: ativa `cmd_door_cnt_rst` e `cmd_clear_floor`.
  2. `ST_DOOR_OPEN`: mantém `cmd_door_cnt_en` até `door_timer_done = '1'`.
  3. `ST_DOOR_CLOSING`, 1 ciclo: fecha a porta e decide a próxima direção.
- **Confirmação ao escalonador:** `service_done` é um pulso de 1 ciclo em `ST_DOOR_OPENING`, com `serviced_floor <= current_floor` e `serviced_dir <= current_dir`.
- **Manutenção:** com `out_of_service = '1'`, a FSM entra em `ST_OUT_OF_SERVICE` com todos os comandos zerados. Volta para `ST_IDLE` quando `out_of_service = '0'`.

### Detalhes definidos na especificação da FSM

Estes pontos completam as decisões acima. Estão detalhados em [docs/diagrams/fsm_elevator.md](docs/diagrams/fsm_elevator.md).

- **Prioridade em todos os estados:** primeiro `reset = '1'`, depois `out_of_service = '1'`, depois `start = '0'` e, por último, as transições locais. Comandos e `service_done` só saem quando `reset = '0'`, `out_of_service = '0'` e `start = '1'`.
- **`start = '0'` no meio da operação:** leva qualquer estado para `ST_IDLE`. Os pedidos continuam guardados na PO.
- **Política de movimento:**
  - continua subindo enquanto `has_req_above = '1'` e continua descendo enquanto `has_req_below = '1'`;
  - para em todo andar com `has_req_here = '1'`;
  - só inverte o sentido quando não há mais pedidos à frente;
  - volta para `ST_IDLE` quando não há pedidos;
  - partindo de `ST_IDLE` com pedidos acima e abaixo, sobe primeiro.
- **Direção:** `cmd_set_dir` carrega a direção do próximo estado. Assim, `current_dir` vale `DIR_UP` em `ST_MOVING_UP`, `DIR_DOWN` em `ST_MOVING_DOWN` e `DIR_IDLE` em `ST_IDLE`.
- **Reabertura:** se, em `ST_DOOR_CLOSING`, houver pedido novo no mesmo andar (`has_req_here = '1'`), a FSM volta para `ST_DOOR_OPENING` e emite outro `service_done`.

### O que a PC espera da PO (Integrante 1)

1. **Status combinacionais:** `has_req_here`, `has_req_above`, `has_req_below` e `door_timer_done` devem ser calculados combinacionalmente a partir dos registradores da PO, no mesmo ciclo. Com 1 ciclo de atraso, a cabine passaria do andar de destino.
2. **Sem laço combinacional:** esses status não podem depender combinacionalmente dos `cmd_*`. Algumas saídas da PC dependem dos status no mesmo ciclo, então isso criaria um laço.
3. **Andar:** `cmd_inc_floor`/`cmd_dec_floor` somam ou subtraem 1 de `current_floor` na borda de subida, com saturação em 0 e 32.
4. **Direção:** `cmd_load_dir = '1'` carrega `cmd_set_dir` na borda. `current_dir` é a saída desse registrador.
5. **Limpeza de pedido:** `cmd_clear_floor = '1'` apaga o pedido de `current_floor`. Se um pedido novo para o mesmo andar chegar na mesma borda, recomendamos que o registro vença a limpeza; a FSM reabre a porta em `ST_DOOR_CLOSING`.
6. **Contador da porta:** `cmd_door_cnt_rst` zera, `cmd_door_cnt_en` incrementa e `door_timer_done = '1'` indica que o limite foi atingido.
7. **Reset:** recomendamos usar a mesma convenção da PC (síncrono, ativo em `'1'`), com `current_floor = 0`, `current_dir = DIR_IDLE`, pedidos zerados e contador zerado.

### Avisos ao escalonador (Integrante 3)

- **Leitura:** `service_done` dura 1 ciclo. Leia `serviced_floor` e `serviced_dir` somente nesse ciclo.
- **⚠️ Atendimento parado:** quando o elevador atende parado no mesmo andar (`ST_IDLE` → `ST_DOOR_OPENING`), `serviced_dir` será `DIR_IDLE`. O escalonador precisa decidir qual pendência limpar nesse caso, por exemplo consultando o registro de chamadas atribuídas àquele elevador.
- **Direção de deslocamento:** `serviced_dir` é a direção em que o elevador estava se movendo, não a direção da chamada de hall. Exemplo: uma chamada de descida no andar 10, atendida por um elevador que subia e tinha o 10 como último pedido, gera `serviced_dir = DIR_UP`.
- **Confirmações extras:** `service_done` também acontece em paradas causadas só por chamada de cabine (andares que o escalonador não atribuiu) e pode se repetir para o mesmo andar (reabertura). O escalonador deve aceitar `service_done` sem pendência correspondente.
- **Manutenção:** não atribua chamadas a elevador com `fsm_state = ST_OUT_OF_SERVICE`. Ao sair da manutenção, ele volta em `ST_IDLE`.

### Testbench do controlador local

`tb/tb_elevator_controller.vhd` testa o `elevator_controller` (PO + PC) só pelas portas. Cobre os cenários 1 (inicialização), 2 (pedido local para o andar 10), 3 (pedidos para 5, 12 e 20), 4 (pedidos em direções opostas) e a parte local do cenário 10 (andares 0 e 32 e pedidos inválidos 33 e 63). Um processo monitor confere regras em todo ciclo, por exemplo: no máximo 1 andar por ciclo e `service_done` só em `ST_DOOR_OPENING`.

```sh
ghdl -a --std=08 src/elevator_pkg.vhd src/elevator_datapath.vhd src/elevator_control_unit.vhd src/elevator_controller.vhd tb/tb_elevator_controller.vhd
ghdl -e --std=08 tb_elevator_controller
ghdl -r --std=08 tb_elevator_controller --wave=sim/waveforms/tb_elevator_controller.ghw
```

A simulação termina com `Simulacao concluida com sucesso.` ou informa o número de falhas e sai com código diferente de zero. Com a PO atual, termina com sucesso em 3591 ns. Da PO, o testbench aceita qualquer tempo de porta de até 1000 ciclos e `invalid_floor_err` combinacional ou registrado.

As figuras da seção do relatório saem desta simulação e do diagrama compacto. O script usa o `ghwdump`, que acompanha o GHDL, e o matplotlib. No diagrama, o `sed` só afasta um rótulo que o `dot` sobrepõe a um laço, e o `neato -n2` desenha com as posições calculadas pelo `dot`.

```sh
python3 scripts/waveforms/generate_local_controller_waveform.py --ghw sim/waveforms/tb_elevator_controller.ghw --output sim/waveforms/images/controlador_local_c02
dot -Tdot docs/diagrams/fsm_elevator_artigo.dot | sed 's/lp="35,106.5"/lp="45,90"/' | neato -n2 -Tsvg:cairo -o fsm_pc.svg
```

### Decisões resolvidas após a Etapa 3

- **Simulação com a PO real:** a PO de `src/elevator_datapath.vhd` foi implementada pelo Integrante 1, e o testbench do controlador local passa com ela.
- **Tempo de porta:** `DOOR_OPEN_TIME = 3` em `elevator_pkg.vhd`. A porta fica 4 ciclos em `ST_DOOR_OPEN`: 3 com contagem e 1 com `door_timer_done = '1'`.
- **Pedidos durante a manutenção:** a PO descarta as chamadas externas e preserva os pedidos locais, e o escalonador libera as atribuições da cabine. Os detalhes estão em [Atribuições externas durante a manutenção](#atribuições-externas-durante-a-manutenção).
