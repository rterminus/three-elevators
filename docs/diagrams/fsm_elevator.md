# FSM do elevador (`elevator_control_unit`)

Especificação da Parte de Controle (PC) de cada elevador, feita pelo Integrante 2. Ela foi definida na Etapa 1, implementada na Etapa 2 (`architecture rtl` de `src/elevator_control_unit.vhd`) e conferida na Etapa 3 com o testbench `tb/tb_elevator_controller.vhd`. O documento descreve o comportamento final da implementação.

As interfaces congeladas e as decisões combinadas com o grupo estão no [README](../../README.md#contrato-do-controlador-local-e-pc-integrante-2).

Todos os nomes de estados, tipos e sinais abaixo são os de `src/elevator_pkg.vhd` e `src/elevator_control_unit.vhd`.

---

## 1. Visão geral

- **Estados:** os 7 de `elevator_state_t`: `ST_IDLE`, `ST_MOVING_UP`, `ST_MOVING_DOWN`, `ST_DOOR_OPENING`, `ST_DOOR_OPEN`, `ST_DOOR_CLOSING` e `ST_OUT_OF_SERVICE`.
- **Registrador de estado:** atualizado na borda de subida de `clk`, com `reset` síncrono ativo em `'1'`.
- **Saídas:** dependem principalmente do estado (Moore). Algumas também dependem das entradas no mesmo ciclo (Mealy). É o caso de `cmd_inc_floor`/`cmd_dec_floor`, que só são emitidos quando o elevador vai continuar se movendo. Sem isso, a cabine passaria do andar de destino.
- **Regra PO/PC:** a PC só lê status da PO e emite comandos. Ela não guarda andar, direção nem pedidos.

### Entradas da PC

| Sinal | Tipo | Origem | Uso na FSM |
|---|---|---|---|
| `reset` | `std_logic` | top-level | Volta para `ST_IDLE` (síncrono, ativo em `'1'`) |
| `start` | `std_logic` | top-level | `'0'` mantém ou força `ST_IDLE`; `'1'` libera a operação |
| `out_of_service` | `std_logic` | top-level | `'1'` força `ST_OUT_OF_SERVICE` |
| `current_floor` | `floor_valid_t` | PO | Repassado em `serviced_floor` |
| `current_dir` | `direction_t` | PO | Decide a direção em `ST_DOOR_CLOSING`; repassado em `serviced_dir` |
| `has_req_here` | `std_logic` | PO | Existe pedido no andar atual |
| `has_req_above` | `std_logic` | PO | Existe pedido acima |
| `has_req_below` | `std_logic` | PO | Existe pedido abaixo |
| `door_timer_done` | `std_logic` | PO | Fim do tempo de porta aberta |

**Notação:** `has_req_* = '0'` significa `has_req_here = '0'`, `has_req_above = '0'` e `has_req_below = '0'` (nenhum pedido).

---

## 2. Prioridades globais

As condições abaixo são avaliadas em toda borda de subida, em qualquer estado, nesta ordem:

| Prioridade | Condição | Próximo estado |
|---|---|---|
| 1 | `reset = '1'` | `ST_IDLE` |
| 2 | `out_of_service = '1'` | `ST_OUT_OF_SERVICE` |
| 3 | `start = '0'` | `ST_IDLE` |
| 4 | caso contrário | transição local do estado (seção 4) |

Na implementação, essa condição é o sinal interno **`s_op_en`**:

```
s_op_en = '1'  quando  reset = '0'  e  out_of_service = '0'  e  start = '1'
```

**Com `s_op_en = '0'`, todos os comandos para a PO e o `service_done` ficam inativos.** Ou seja: `cmd_inc_floor = '0'`, `cmd_dec_floor = '0'`, `cmd_set_dir = DIR_IDLE`, `cmd_load_dir = '0'`, `cmd_clear_floor = '0'`, `cmd_door_cnt_rst = '0'`, `cmd_door_cnt_en = '0'` e `service_done = '0'`. Isso vale inclusive no ciclo em que o reset, a manutenção ou o `start = '0'` acabaram de chegar e o estado ainda não mudou.

---

## 3. Diagrama de estados

```mermaid
stateDiagram-v2
    [*] --> EM_OPERACAO : reset = '1'

    state EM_OPERACAO {
        [*] --> ST_IDLE

        ST_IDLE --> ST_DOOR_OPENING : has_req_here = '1'
        ST_IDLE --> ST_MOVING_UP : has_req_here = '0' e has_req_above = '1'
        ST_IDLE --> ST_MOVING_DOWN : has_req_here = '0' e has_req_above = '0' e has_req_below = '1'
        ST_IDLE --> ST_IDLE : start = '0' ou has_req_* = '0'

        ST_MOVING_UP --> ST_MOVING_UP : has_req_here = '0' e has_req_above = '1'
        ST_MOVING_UP --> ST_DOOR_OPENING : has_req_here = '1'
        ST_MOVING_UP --> ST_MOVING_DOWN : has_req_here = '0' e has_req_above = '0' e has_req_below = '1'
        ST_MOVING_UP --> ST_IDLE : start = '0' ou has_req_* = '0'

        ST_MOVING_DOWN --> ST_MOVING_DOWN : has_req_here = '0' e has_req_below = '1'
        ST_MOVING_DOWN --> ST_DOOR_OPENING : has_req_here = '1'
        ST_MOVING_DOWN --> ST_MOVING_UP : has_req_here = '0' e has_req_below = '0' e has_req_above = '1'
        ST_MOVING_DOWN --> ST_IDLE : start = '0' ou has_req_* = '0'

        ST_DOOR_OPENING --> ST_DOOR_OPEN : start = '1' (1 ciclo)
        ST_DOOR_OPENING --> ST_IDLE : start = '0'

        ST_DOOR_OPEN --> ST_DOOR_OPEN : door_timer_done = '0'
        ST_DOOR_OPEN --> ST_DOOR_CLOSING : door_timer_done = '1'
        ST_DOOR_OPEN --> ST_IDLE : start = '0'

        ST_DOOR_CLOSING --> ST_DOOR_OPENING : has_req_here = '1' (reabre)
        ST_DOOR_CLOSING --> ST_MOVING_UP : has_req_here = '0' e has_req_above = '1' e (current_dir /= DIR_DOWN ou has_req_below = '0')
        ST_DOOR_CLOSING --> ST_MOVING_DOWN : has_req_here = '0' e has_req_below = '1' e (current_dir = DIR_DOWN ou has_req_above = '0')
        ST_DOOR_CLOSING --> ST_IDLE : start = '0' ou has_req_* = '0'
    }

    EM_OPERACAO --> ST_OUT_OF_SERVICE : out_of_service = '1'
    ST_OUT_OF_SERVICE --> ST_OUT_OF_SERVICE : out_of_service = '1'
    ST_OUT_OF_SERVICE --> EM_OPERACAO : out_of_service = '0' ou reset = '1'

    note right of ST_OUT_OF_SERVICE
        Prioridade global em todos os estados
        1 reset = '1' leva a ST_IDLE
        2 out_of_service = '1' leva a ST_OUT_OF_SERVICE
        3 start = '0' leva a ST_IDLE
    end note
```

**Como ler o diagrama:**

- `EM_OPERACAO` é só um agrupamento visual dos 6 estados de operação. Ele não é um estado da FSM. Entrar em `EM_OPERACAO` significa ir para `ST_IDLE`.
- Dentro de `EM_OPERACAO`, as transições assumem `reset = '0'` e `out_of_service = '0'`. As que testam `has_req_*` ou `door_timer_done` assumem também `start = '1'`.
- `reset = '1'` leva **qualquer** estado a `ST_IDLE`, inclusive os de dentro de `EM_OPERACAO`. Por isso ele aparece na nota e não como uma seta saindo de cada estado.

A mesma máquina, com as ações de cada estado, está na figura [fsm_elevator.png](fsm_elevator.png), para uso no relatório. Ela é gerada a partir de [fsm_elevator.dot](fsm_elevator.dot) com `dot -Tpng -Gdpi=200 fsm_elevator.dot -o fsm_elevator.png`. As transições defensivas marcadas com (*) na seção 4 não aparecem na figura; a legenda dela explica isso.

---

## 4. Tabela de transições locais

Vale com `reset = '0'`, `out_of_service = '0'` e `start = '1'` (prioridade 4). As condições de cada estado são avaliadas **de cima para baixo**, e a primeira verdadeira decide o próximo estado.

| Estado atual | Condição (em ordem) | Próximo estado |
|---|---|---|
| `ST_IDLE` | `has_req_here = '1'` | `ST_DOOR_OPENING` |
| | `has_req_above = '1'` | `ST_MOVING_UP` |
| | `has_req_below = '1'` | `ST_MOVING_DOWN` |
| | senão | `ST_IDLE` |
| `ST_MOVING_UP` | `has_req_here = '1'` | `ST_DOOR_OPENING` |
| | `has_req_above = '1'` | `ST_MOVING_UP` (continua subindo) |
| | `has_req_below = '1'` | `ST_MOVING_DOWN` (*) |
| | senão | `ST_IDLE` (*) |
| `ST_MOVING_DOWN` | `has_req_here = '1'` | `ST_DOOR_OPENING` |
| | `has_req_below = '1'` | `ST_MOVING_DOWN` (continua descendo) |
| | `has_req_above = '1'` | `ST_MOVING_UP` (*) |
| | senão | `ST_IDLE` (*) |
| `ST_DOOR_OPENING` | sempre | `ST_DOOR_OPEN` |
| `ST_DOOR_OPEN` | `door_timer_done = '1'` | `ST_DOOR_CLOSING` |
| | senão | `ST_DOOR_OPEN` |
| `ST_DOOR_CLOSING` | `has_req_here = '1'` | `ST_DOOR_OPENING` (reabre) |
| | `current_dir = DIR_DOWN` e `has_req_below = '1'` | `ST_MOVING_DOWN` (mantém a descida) |
| | `current_dir /= DIR_DOWN` e `has_req_above = '1'` | `ST_MOVING_UP` (mantém a subida ou parte de parado) |
| | `has_req_above = '1'` | `ST_MOVING_UP` (inverte: não há mais pedidos abaixo) |
| | `has_req_below = '1'` | `ST_MOVING_DOWN` (inverte, ou parte de parado: não há pedidos acima) |
| | senão | `ST_IDLE` |
| `ST_OUT_OF_SERVICE` | `out_of_service = '0'` | `ST_IDLE` |

(*) Transições defensivas. Na operação normal, um pedido só some quando é atendido (via `cmd_clear_floor`, emitido pela própria PC), então essas transições não acontecem. Elas estão definidas para que a FSM fique completa.

No código, o `case` também tem um ramo `when others` que leva a `ST_IDLE`. Ele nunca é alcançado, porque os 7 estados estão cobertos, e existe só por segurança.

### Política local de movimentação

- **Subindo:** continua subindo enquanto `has_req_above = '1'`, parando em todo andar com `has_req_here = '1'`. Só inverte quando `has_req_above = '0'` e `has_req_below = '1'`.
- **Descendo:** o mesmo, com `has_req_below` no lugar de `has_req_above`.
- **Sem pedidos:** volta para `ST_IDLE`.
- **Partida de `ST_IDLE` com pedidos acima e abaixo:** sobe primeiro. É um desempate fixo, porque em `ST_IDLE` a direção é `DIR_IDLE`.
- **Onde a decisão é tomada:** em `ST_DOOR_CLOSING`, que usa `current_dir` (a direção com que o elevador chegou ao andar) para manter o sentido. Nos estados `ST_MOVING_*`, o próprio estado já indica o sentido.

---

## 5. Ações por estado

Valores com `s_op_en = '1'`. Com `s_op_en = '0'`, todos os comandos e o `service_done` ficam inativos (seção 2).

### 5.1 Comandos enviados à PO

| Estado | `cmd_inc_floor` | `cmd_dec_floor` | `cmd_set_dir` | `cmd_load_dir` | `cmd_clear_floor` | `cmd_door_cnt_rst` | `cmd_door_cnt_en` |
|---|---|---|---|---|---|---|---|
| `ST_IDLE` | `'0'` | `'0'` | ver 5.2 | `'1'` | `'0'` | `'0'` | `'0'` |
| `ST_MOVING_UP` | `'1'` se `has_req_here = '0'` e `has_req_above = '1'`, senão `'0'` | `'0'` | ver 5.2 | `not has_req_here` | `'0'` | `'0'` | `'0'` |
| `ST_MOVING_DOWN` | `'0'` | `'1'` se `has_req_here = '0'` e `has_req_below = '1'`, senão `'0'` | ver 5.2 | `not has_req_here` | `'0'` | `'0'` | `'0'` |
| `ST_DOOR_OPENING` | `'0'` | `'0'` | `DIR_IDLE` (ignorado) | `'0'` | **`'1'`** | **`'1'`** | `'0'` |
| `ST_DOOR_OPEN` | `'0'` | `'0'` | `DIR_IDLE` (ignorado) | `'0'` | `'0'` | `'0'` | `'1'` enquanto `door_timer_done = '0'`; `'0'` quando `door_timer_done = '1'` |
| `ST_DOOR_CLOSING` | `'0'` | `'0'` | ver 5.2 | `not has_req_here` | `'0'` | `'0'` | `'0'` |
| `ST_OUT_OF_SERVICE` | `'0'` | `'0'` | `DIR_IDLE` | `'0'` | `'0'` | `'0'` | `'0'` |

Movimento (`cmd_inc_floor`/`cmd_dec_floor`) só é emitido no ciclo em que o elevador **continua** em `ST_MOVING_UP`/`ST_MOVING_DOWN`. No ciclo em que chega ao andar (`has_req_here = '1'`), o comando já é `'0'`, e a cabine não passa do destino.

### 5.2 Direção carregada (`cmd_set_dir`)

**Regra:** `cmd_set_dir` é a direção do **próximo estado**: `DIR_UP` para `ST_MOVING_UP`, `DIR_DOWN` para `ST_MOVING_DOWN` e `DIR_IDLE` para `ST_IDLE`. Quando o próximo estado é `ST_DOOR_OPENING`, a direção é mantida (`cmd_load_dir = '0'`), exceto a partir de `ST_IDLE`, que carrega `DIR_IDLE`.

| Estado | `has_req_here = '1'` | `has_req_here = '0'` |
|---|---|---|
| `ST_IDLE` | `DIR_IDLE` | `DIR_UP` se `has_req_above = '1'`; senão `DIR_DOWN` se `has_req_below = '1'`; senão `DIR_IDLE` |
| `ST_MOVING_UP` | não carrega | `DIR_UP` se `has_req_above = '1'`; senão `DIR_DOWN` se `has_req_below = '1'`; senão `DIR_IDLE` |
| `ST_MOVING_DOWN` | não carrega | `DIR_DOWN` se `has_req_below = '1'`; senão `DIR_UP` se `has_req_above = '1'`; senão `DIR_IDLE` |
| `ST_DOOR_CLOSING` | não carrega (reabre na mesma direção) | se `current_dir = DIR_DOWN`, igual a `ST_MOVING_DOWN`; senão, igual a `ST_MOVING_UP` |

Com isso, `current_dir` (o registrador na PO) acompanha o estado: vale `DIR_UP` em `ST_MOVING_UP`, `DIR_DOWN` em `ST_MOVING_DOWN` e `DIR_IDLE` em `ST_IDLE`. Nos estados de porta, mantém a direção com que o elevador chegou.

### 5.3 Saídas externas (para o escalonador e o top-level)

| Estado | `fsm_state` | `service_done` | `serviced_floor` | `serviced_dir` |
|---|---|---|---|---|
| `ST_IDLE` | `ST_IDLE` | `'0'` | `current_floor` | `current_dir` |
| `ST_MOVING_UP` | `ST_MOVING_UP` | `'0'` | `current_floor` | `current_dir` |
| `ST_MOVING_DOWN` | `ST_MOVING_DOWN` | `'0'` | `current_floor` | `current_dir` |
| `ST_DOOR_OPENING` | `ST_DOOR_OPENING` | **`'1'`** (pulso de 1 ciclo) | `current_floor` | `current_dir` |
| `ST_DOOR_OPEN` | `ST_DOOR_OPEN` | `'0'` | `current_floor` | `current_dir` |
| `ST_DOOR_CLOSING` | `ST_DOOR_CLOSING` | `'0'` | `current_floor` | `current_dir` |
| `ST_OUT_OF_SERVICE` | `ST_OUT_OF_SERVICE` | `'0'` | `current_floor` | `current_dir` |

- `fsm_state` é o próprio registrador de estado.
- `serviced_floor` e `serviced_dir` são cópias contínuas de `current_floor` e `current_dir`. **O escalonador só deve lê-las no ciclo em que `service_done = '1'`.**
- `service_done` e `cmd_clear_floor` são sempre emitidos juntos, no mesmo ciclo de `ST_DOOR_OPENING`. Se `s_op_en = '0'` nesse ciclo, nenhum dos dois sai: o pedido continua na PO e é atendido de novo quando a operação voltar.

---

## 6. Sequência de atendimento (porta)

| Estado | Duração | O que acontece |
|---|---|---|
| `ST_DOOR_OPENING` | 1 ciclo | `cmd_door_cnt_rst = '1'` (zera o contador), `cmd_clear_floor = '1'` (apaga o pedido do andar) e `service_done = '1'` |
| `ST_DOOR_OPEN` | até `door_timer_done = '1'` | `cmd_door_cnt_en = '1'` enquanto o tempo não termina. A duração depende do limite do contador na PO |
| `ST_DOOR_CLOSING` | 1 ciclo | Porta considerada fechada. Decide o próximo estado: reabrir, subir, descer ou parar |

Não há porta física de "abrir/fechar" na interface. A situação da porta é indicada por `fsm_state`.

---

## 7. Exemplo de execução

**Cenário:** o elevador está em `ST_IDLE` no andar 0, com `current_dir = DIR_IDLE` e `start = '1'`. Um pedido para o andar 2 foi registrado na PO antes do ciclo 1. Para fins de ilustração, supomos que a PO ativa `door_timer_done` no 3º ciclo de `ST_DOOR_OPEN`; o valor real depende do limite que for combinado.

| Ciclo | Estado | `current_floor` | `current_dir` | `here` | `above` | `below` | `door_timer_done` | Comandos ativos | Saídas externas | Próximo estado |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | `ST_IDLE` | 0 | `DIR_IDLE` | 0 | 1 | 0 | — | `cmd_load_dir`, `cmd_set_dir = DIR_UP` | — | `ST_MOVING_UP` |
| 2 | `ST_MOVING_UP` | 0 | `DIR_UP` | 0 | 1 | 0 | — | `cmd_inc_floor`, `cmd_load_dir` (`DIR_UP`) | — | `ST_MOVING_UP` |
| 3 | `ST_MOVING_UP` | 1 | `DIR_UP` | 0 | 1 | 0 | — | `cmd_inc_floor`, `cmd_load_dir` (`DIR_UP`) | — | `ST_MOVING_UP` |
| 4 | `ST_MOVING_UP` | 2 | `DIR_UP` | 1 | 0 | 0 | — | nenhum | — | `ST_DOOR_OPENING` |
| 5 | `ST_DOOR_OPENING` | 2 | `DIR_UP` | 1 | 0 | 0 | — | `cmd_clear_floor`, `cmd_door_cnt_rst` | `service_done = '1'`, `serviced_floor = 2`, `serviced_dir = DIR_UP` | `ST_DOOR_OPEN` |
| 6 | `ST_DOOR_OPEN` | 2 | `DIR_UP` | 0 | 0 | 0 | 0 | `cmd_door_cnt_en` | — | `ST_DOOR_OPEN` |
| 7 | `ST_DOOR_OPEN` | 2 | `DIR_UP` | 0 | 0 | 0 | 0 | `cmd_door_cnt_en` | — | `ST_DOOR_OPEN` |
| 8 | `ST_DOOR_OPEN` | 2 | `DIR_UP` | 0 | 0 | 0 | 1 | nenhum | — | `ST_DOOR_CLOSING` |
| 9 | `ST_DOOR_CLOSING` | 2 | `DIR_UP` | 0 | 0 | 0 | — | `cmd_load_dir`, `cmd_set_dir = DIR_IDLE` | — | `ST_IDLE` |
| 10 | `ST_IDLE` | 2 | `DIR_IDLE` | 0 | 0 | 0 | — | `cmd_load_dir`, `cmd_set_dir = DIR_IDLE` | — | `ST_IDLE` |

(`here`, `above` e `below` são `has_req_here`, `has_req_above` e `has_req_below`.)

O que o exemplo mostra:

- **Andar e direção mudam na borda seguinte ao comando.** O `cmd_inc_floor` do ciclo 2 faz `current_floor` valer 1 no ciclo 3. O `cmd_set_dir = DIR_UP` do ciclo 1 faz `current_dir` valer `DIR_UP` no ciclo 2.
- **Sem passar do destino:** no ciclo 4 a cabine chega ao andar 2 com `has_req_here = '1'`, e `cmd_inc_floor` já é `'0'`.
- **Limpeza na borda:** o pedido é apagado no fim do ciclo 5, por isso `has_req_here` já vale `'0'` no ciclo 6.

**Inversão de sentido:** se, no ciclo 9, houvesse um pedido no andar 1 (`has_req_below = '1'`), a FSM iria de `ST_DOOR_CLOSING` para `ST_MOVING_DOWN`, carregando `DIR_DOWN`. Já se houvesse pedidos no andar 1 e no andar 5, ela seguiria para `ST_MOVING_UP`, porque `current_dir = DIR_UP` e ainda existe pedido acima.

No testbench, o Cenário 2 executa essa mesma sequência para um pedido no andar 10, e o Cenário 4 executa a inversão de sentido (andares 15, 22 e depois 8).

---

## 8. Implementação e verificação

**Estrutura do código** (`architecture rtl` de `src/elevator_control_unit.vhd`):

| Parte | Tipo | Função |
|---|---|---|
| `p_state_reg` | processo síncrono | Registrador de estado `s_state`, atualizado em `rising_edge(clk)`, com `reset` síncrono levando a `ST_IDLE` |
| `p_next_state` | processo combinacional | Calcula `s_next_state` com as prioridades da seção 2 e as transições da seção 4 |
| `p_outputs` | processo combinacional | Começa com todos os comandos e `service_done` inativos e aplica a seção 5 quando `s_op_en = '1'` |
| `s_op_en`, `fsm_state`, `serviced_floor`, `serviced_dir` | atribuições concorrentes | Habilitação da operação e saídas de status (seção 5.3) |

- **Síntese:** `ghdl --synth` infere um único registrador de 3 bits (o estado) e nenhum latch.
- **Premissas sobre a PO:** a FSM depende das premissas sobre a PO listadas no README, principalmente de `has_req_*` e `door_timer_done` serem combinacionais e sem atraso.
- **Verificação:** `tb/tb_elevator_controller.vhd` testa o `elevator_controller` (PO + PC) só pelas portas, nos cenários 1 (inicialização), 2 (pedido simples), 3 (vários pedidos no mesmo sentido), 4 (pedidos em sentidos opostos) e 10 (limites 0 e 32 e pedidos inválidos). Um monitor confere em todo ciclo:
  - o andar muda no máximo 1 por ciclo, e só em `ST_MOVING_UP`/`ST_MOVING_DOWN`;
  - `current_dir` é coerente com o estado;
  - `service_done` só aparece em `ST_DOOR_OPENING`;
  - `ST_DOOR_OPENING` e `ST_DOOR_CLOSING` duram 1 ciclo.
