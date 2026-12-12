= Parte de Controle e controlador local

Cada cabine é comandada por uma instância de `elevator_controller`, entidade estrutural que liga a PO descrita na seção anterior à Parte de Controle (PC), implementada em `elevator_control_unit`. A PC é uma máquina de estados finitos (FSM) que lê os sinais de status da @tab-po-status, exceto `invalid_floor_err`, que segue direto para a saída do controlador, e responde com os comandos da @tab-po-controle. Ela não altera o andar, não apaga pedidos e não conta o tempo de porta. Essas operações ficam nos registradores da PO, que executam cada comando na borda de subida seguinte. O único registrador da PC é o de estado.

A divisão em PO e PC segue o modelo FSMD @robucci_fsmd e traz três vantagens para o controlador local. Primeiro, a PO resume os 33 andares nos comparadores, e a PC decide apenas com `has_req_here`, `has_req_above`, `has_req_below`, `door_timer_done` e `current_dir`, além de `start` e `out_of_service`. Por isso, a FSM tem sete estados e um registrador de 3 bits, qualquer que seja o número de andares: ampliar o prédio muda a PO, não a lógica da PC. Segundo, a regra de que a PC não manipula dados é garantida pela própria estrutura, pois ela não tem acesso aos vetores de pedidos nem ao registrador de andar, apenas aos comandos que a PO executa. Terceiro, as partes são verificadas em separado: a PO no `tb_elevator_datapath` e o conjunto PO e PC no `tb_elevator_controller`, o que localiza os erros antes da integração. O mesmo par é instanciado três vezes no `building_controller`, um por cabine.

Os pedidos de cabine e as atribuições do escalonador entram somente na PO, que valida o andar e o registra. Os sinais `start` e `out_of_service` chegam à PC, e `out_of_service` também chega à PO, que descarta as chamadas externas durante a manutenção. Para o escalonador, o controlador devolve o andar, a direção, o estado da FSM (`fsm_state`) e a confirmação de atendimento: um pulso de um ciclo em `service_done`, acompanhado de `serviced_floor` e `serviced_dir`, que repetem `current_floor` e `current_dir`. O controlador também bloqueia `ext_assign_valid` quando a atribuição se refere ao andar que está sendo confirmado no mesmo ciclo (`cmd_clear_floor = '1'`). Essa chamada já é baixada pelo escalonador com o próprio `service_done`. Sem o bloqueio, a inclusão prevaleceria sobre a limpeza na PO e a cabine atenderia a mesma chamada duas vezes.

== Máquina de estados

A FSM usa os sete estados de `elevator_state_t` (@fig:fsm-pc). Três condições valem em qualquer estado e são avaliadas antes das transições locais, nesta ordem: `reset = '1'` leva a `ST_IDLE`; `out_of_service = '1'` leva a `ST_OUT_OF_SERVICE`, de onde a FSM sai para `ST_IDLE` quando o sinal volta a `'0'`; e `start = '0'` leva ou mantém a FSM em `ST_IDLE`. Nas transições locais, `has_req_here` é testado antes de `has_req_above` e `has_req_below`, de modo que a cabine sempre para em um andar com pedido.

As transições tracejadas na figura são de segurança. Em `ST_MOVING_UP` ou `ST_MOVING_DOWN`, se os pedidos à frente sumirem sem atendimento, a FSM segue para o sentido oposto, se houver pedido atrás, ou para `ST_IDLE`. Com a PO atual isso não ocorre, porque um pedido só é apagado por `cmd_clear_floor` no próprio andar ou pela manutenção, que tem prioridade sobre as transições locais. Mesmo assim, essas transições impedem que a cabine fique em movimento sem destino.

#figure(
  image("figuras/fsm_pc.svg", width: 100%),
  caption: [Máquina de estados da PC, com os estados sem o prefixo `ST_`. H, A e B indicam `has_req_here`, `has_req_above` e `has_req_below`; T indica `door_timer_done`; D indica `current_dir = DIR_DOWN`; e M indica `out_of_service`. Nas condições, ¬, · e + representam NÃO, E e OU. As linhas tracejadas são transições de segurança. As condições globais têm prioridade na ordem `reset`, M e `start`.],
  placement: top,
) <fig:fsm-pc>

A @tab:saidas-pc lista os comandos de cada estado. Eles só são emitidos quando `reset = '0'`, `out_of_service = '0'` e `start = '1'`, condição representada pelo sinal interno `s_op_en`. Assim, nenhum comando sai no ciclo em que o reset ou a manutenção chegam, mesmo antes de o estado mudar.

#figure(
  caption: [Comandos emitidos pela PC em cada estado, com a notação da @fig:fsm-pc.],
  placement: top,
  {
    set par(justify: false)
    table(
      columns: (auto, 1fr),
      align: (left, left),
      inset: (x: 5pt, y: 3pt),
      stroke: (x, y) => if y <= 1 { (top: 0.5pt) },

      table.header[Estado][Comandos e saídas],

      [`ST_IDLE`],
      [`cmd_load_dir`; `cmd_set_dir` em `DIR_UP` ou `DIR_DOWN` na partida e em `DIR_IDLE` nos demais casos],

      [`ST_MOVING_UP`],
      [`cmd_inc_floor` se #box[¬H·A]; `cmd_load_dir` se ¬H],

      [`ST_MOVING_DOWN`],
      [`cmd_dec_floor` se #box[¬H·B]; `cmd_load_dir` se ¬H],

      [`ST_DOOR_OPENING`],
      [`cmd_clear_floor`, `cmd_door_cnt_rst` e `service_done`],

      [`ST_DOOR_OPEN`],
      [`cmd_door_cnt_en` se ¬T],

      [`ST_DOOR_CLOSING`],
      [`cmd_load_dir` se ¬H; `cmd_set_dir` no próximo sentido],

      [`ST_OUT_OF_SERVICE`],
      [Nenhum],
    )
  }
) <tab:saidas-pc>

A arquitetura `rtl` usa três processos: um síncrono, para o registrador de estado, e dois combinacionais, para o próximo estado e para as saídas. O processo de saídas começa atribuindo o valor inativo a todos os comandos, o que evita _latches_. A síntese com `ghdl --synth` resulta em um único registrador de 3 bits. A maior parte das saídas depende só do estado, mas `cmd_inc_floor` e `cmd_dec_floor` também dependem de `has_req_here` no mesmo ciclo. Por isso, no ciclo em que a cabine chega ao andar pedido o comando de movimento já vale `'0'`, e ela não passa do destino. Isso exige que a PO calcule `has_req_here`, `has_req_above` e `has_req_below` de forma combinacional a partir dos seus registradores, sem depender dos comandos, o que também evita laços combinacionais entre PO e PC.

=== Representação da porta

A interface não tem um sinal próprio para a porta. Sua condição é dada pelo estado da FSM, que o escalonador e os testbenches leem em `fsm_state`. A porta está fechada em `ST_IDLE`, `ST_MOVING_UP`, `ST_MOVING_DOWN` e `ST_OUT_OF_SERVICE`. Os estados `ST_DOOR_OPENING` e `ST_DOOR_CLOSING` representam a abertura e o fechamento e duram um ciclo cada. Em `ST_DOOR_OPEN`, a porta fica aberta enquanto o contador da PO não chega a `DOOR_OPEN_TIME`, e a PC só observa o fim da contagem por `door_timer_done` (T na @fig:fsm-pc). Como `cmd_inc_floor` e `cmd_dec_floor` só são emitidos nos estados de movimento, a cabine nunca se desloca com a porta aberta, regra que o monitor do testbench confere em todos os ciclos. Um pedido para o próprio andar durante `ST_DOOR_CLOSING` reabre a porta e gera uma nova confirmação. O projeto não modela sensores de obstrução da porta.

== Política de movimento e direção de deslocamento

Esta subseção responde à questão 6 do enunciado, sobre como a política local determina a direção de deslocamento. A direção segue uma varredura (SCAN), conhecida como algoritmo do elevador @silberschatz2018, em que a cabine mantém o sentido enquanto houver pedidos à frente e só inverte quando eles acabam. A decisão usa apenas `has_req_here`, `has_req_above`, `has_req_below` e a direção registrada `current_dir`, sem distinguir pedidos de cabine de chamadas atribuídas pelo escalonador. As regras são as seguintes:

+ *Partida:* em `ST_IDLE`, um pedido no próprio andar abre a porta sem deslocamento. Caso contrário, a cabine sobe se houver pedido acima e desce se só houver pedidos abaixo. Com pedidos dos dois lados, a subida vence, como desempate fixo.
+ *Continuidade:* em `ST_MOVING_UP`, a cabine sobe enquanto `has_req_above = '1'` e para em todo andar com `has_req_here = '1'`. Em `ST_MOVING_DOWN`, vale o mesmo com `has_req_below`. Um pedido que surge atrás da cabine não interrompe o deslocamento.
+ *Decisão após a parada:* o próximo sentido é escolhido em `ST_DOOR_CLOSING` a partir de `current_dir`, que guarda o sentido em que a cabine chegou. Se ela descia e ainda há pedidos abaixo, continua descendo. Se subia, ou partiu do repouso, e há pedidos acima, continua subindo.
+ *Inversão e repouso:* sem pedidos no sentido atual, a cabine inverte se houver pedidos no sentido oposto. Sem nenhum pedido, a FSM volta a `ST_IDLE`.

A direção escolhida é gravada na PO por `cmd_set_dir` e `cmd_load_dir` no mesmo ciclo em que a FSM escolhe o próximo estado. Desse modo, `current_dir` vale `DIR_UP` em `ST_MOVING_UP`, `DIR_DOWN` em `ST_MOVING_DOWN` e `DIR_IDLE` em `ST_IDLE`. É esse registro que permite à PC lembrar, em `ST_DOOR_CLOSING`, o sentido em que a cabine chegou (regra 3). O escalonador não usa `current_dir` no custo da @eq:custo_sched, pois classifica as cabines por `fsm_state`, que distingue as paradas das que sobem ou descem.

No cenário 4, a cabine sobe para o andar 15 e recebe pedidos para 22 e 8 durante a subida. Ela atende 15 e 22 e só então desce até 8. Como a cabine completa no máximo uma varredura em cada sentido antes de voltar a um pedido deixado para trás, a espera desse pedido fica limitada a dois percursos do poço ($2 times 32$ andares), mais os tempos de porta das paradas intermediárias, desde que a porta não seja reaberta sucessivamente no mesmo andar.

== Interação PO/PC em um atendimento local

A @fig:onda-pc mostra o cenário 2 no testbench do controlador local: a cabine está parada no andar 0 e recebe um pedido de cabine para o andar 10. Os instantes citados são bordas de subida do relógio.

+ *Registro (215 ns):* com `local_req_valid = '1'`, a PO valida o andar e grava o bit 10 do vetor de pedidos locais. O comparador passa a indicar `has_req_above = '1'`.
+ *Partida (225 ns):* em `ST_IDLE`, a PC lê `has_req_above` e emite `cmd_load_dir` com `cmd_set_dir = DIR_UP`. Na borda, a FSM vai para `ST_MOVING_UP` e a PO grava `DIR_UP`.
+ *Subida (235 a 325 ns):* a cada ciclo, a PC emite `cmd_inc_floor` e a PO soma 1 ao andar. Na borda de 325 ns, `current_floor` chega a 10 e `has_req_here` sobe. A PC retira `cmd_inc_floor` no mesmo ciclo, e a cabine para no andar 10.
+ *Atendimento (335 ns):* em `ST_DOOR_OPENING`, a PC emite `cmd_clear_floor` e `cmd_door_cnt_rst` e pulsa `service_done`, com `serviced_floor = 10` e `serviced_dir = DIR_UP`. Na borda seguinte, a PO apaga o pedido e zera o contador.
+ *Porta aberta (345 a 385 ns):* a PC emite `cmd_door_cnt_en` enquanto `door_timer_done = '0'`. O contador chega a `DOOR_OPEN_TIME = 3` na borda de 375 ns, `door_timer_done` sobe e, na borda seguinte, a FSM vai para `ST_DOOR_CLOSING`.
+ *Fechamento (385 ns):* sem pedidos pendentes, a PC grava `DIR_IDLE` e a FSM volta a `ST_IDLE` na borda de 395 ns.

O pulso de `service_done` começa 12 ciclos após a borda de registro do pedido, e a cabine volta ao repouso 18 ciclos após essa borda. Em geral, para um pedido a $d$ andares e porta aberta por $N$ ciclos ($N = 4$ com `DOOR_OPEN_TIME = 3`), esses intervalos valem $d + 2$ e $d + N + 4$ ciclos. Depois do fechamento, `door_timer_done` permanece em `'1'`, porque o contador fica saturado até o próximo `cmd_door_cnt_rst`. Como a PC só consulta esse sinal em `ST_DOOR_OPEN`, isso não afeta a FSM.

#figure(
  image("figuras/onda_pc.svg", width: 100%),
  caption: [Interação PO/PC no cenário 2 (pedido de cabine para o andar 10), obtida na simulação de `tb_elevator_controller` com a PO implementada. O trecho de 245 a 315 ns (andares 2 a 8) foi omitido. Em `fsm_state` e `current_dir`, os prefixos `ST_`, `ST_DOOR_` e `DIR_` foram omitidos. O sinal `r_door_count` é o contador interno da PO.],
  placement: top,
  scope: "parent",
) <fig:onda-pc>

== Interação PO/PC em uma chamada global

Uma chamada externa passa pela PO e pela PC do escalonador antes de chegar ao controlador local e volta ao escalonador pela confirmação de atendimento. Para acompanhar esse percurso, o `building_controller` foi simulado com as três cabines paradas no térreo e uma chamada 6↑. Os ciclos são contados a partir da borda em que a chamada é registrada.

+ *Registro (ciclo 0):* com `ext_call_valid = '1'`, a PO do escalonador ativa o bit 6 de `r_pend_up`, e `st_has_unassigned` passa a `'1'`.
+ *Despacho (ciclos 1 a 4):* a PC do escalonador percorre `st_scan`, `st_eval` e `st_assign`. As três cabines têm o mesmo custo, e E0 vence pelo desempate. Com `cmd_commit_assign`, a PO do escalonador registra a posse de E0 e, na borda 4, ativa `assign_valid(0)` por um ciclo, com `assign_floor(0) = 6` e `assign_dir(0) = DIR_UP`.
+ *Registro na cabine (ciclo 5):* a PO de E0 grava o bit 6 de `r_ext_up_req`, e `has_req_above` sobe. Daqui em diante, a PC age como no atendimento local, porque só enxerga os sinais `has_req_*`: grava `DIR_UP`, vai para `ST_MOVING_UP` e emite `cmd_inc_floor` até o andar 6.
+ *Confirmação (ciclo 13):* em `ST_DOOR_OPENING`, a PC emite `cmd_clear_floor` e pulsa `service_done`, com `serviced_floor = 6` e `serviced_dir = DIR_UP`.
+ *Baixa (ciclo 14):* na mesma borda, a PO de E0 apaga o bit 6 de `r_ext_up_req` e o escalonador zera a pendência, a atribuição global e a posse de E0 nesse andar. Como as duas baixas acontecem juntas, não há ciclo em que a chamada continue pendente no escalonador sem estar registrada na cabine, nem o contrário.

Para uma chamada a $d$ andares de uma cabine parada, `service_done` ocorre $d + 7$ ciclos após o registro da chamada: 5 ciclos até a atribuição chegar à PO da cabine e $d + 2$ ciclos de atendimento, como no caso local. Durante todo o percurso, o escalonador lê de cada cabine o andar (`current_floor`, da PO) e o estado (`fsm_state`, da PC), que definem o custo da @eq:custo_sched.

== Verificação do controlador local

O testbench `tb_elevator_controller` instancia o `elevator_controller` completo e verifica o comportamento apenas pelas portas da entidade. Ele gera um relógio de 10 ns, aplica um reset síncrono de três ciclos no início de cada cenário e usa procedimentos auxiliares para enviar pedidos, aguardar atendimentos e conferir o ciclo da porta, com asserções de severidade `error`. Um processo monitor confere, em todos os ciclos, que o andar muda no máximo uma unidade e só no estado de movimento correspondente, que `current_dir` é coerente com o estado, que `service_done` só ocorre em `ST_DOOR_OPENING` e que `ST_DOOR_OPENING` e `ST_DOOR_CLOSING` duram um ciclo. A @tab:testes-pc resume os cenários.

#figure(
  caption: [Cenários do testbench do controlador local.],
  placement: top,
  table(
    columns: (auto, 1fr),
    align: (center, left),
    inset: (x: 5pt, y: 3pt),
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },

    table.header[Cenário][Verificação],

    [1], [Após o reset, andar 0, `ST_IDLE` e `DIR_IDLE`, sem atendimentos],
    [2], [Pedido para 10: subida de um andar por ciclo, parada exata e ciclo completo da porta],
    [3], [Pedidos para 5, 12 e 20, atendidos nessa ordem e sem recuo],
    [4], [Pedidos para 22 e 8 durante a subida para 15, atendidos na ordem 15, 22 e 8],
    [10], [Viagens aos andares 0 e 32 sem ultrapassar os limites; pedidos para 33 e 63 sinalizados em `invalid_floor_err` e descartados],
  )
) <tab:testes-pc>

O testbench faz parte da rodada unitária da suíte (`make test-unit`), executada no GHDL 6.1.0 (_backend_ `mcode`, VHDL-2008). Com a PO implementada, todos os cenários passaram, e a simulação terminou em 3591 ns com a mensagem `Simulacao concluida com sucesso.`. A porta ficou aberta por quatro ciclos em cada parada, conforme `DOOR_OPEN_TIME`. Antes da integração da PO, o testbench foi exercitado com um modelo de referência da PO e com quatro versões da FSM com erros introduzidos de propósito: passar do andar, inverter o sentido antes da hora, não apagar o pedido e pular `ST_DOOR_OPEN`. O testbench detectou os quatro erros. No sistema integrado, os cenários 2, 3, 4 e 11 também foram aprovados (@tab:cobertura).
