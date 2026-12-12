#import "@preview/charged-ieee:0.1.4": ieee

#set text(lang: "pt", region: "br")
#set document(title: [Controlador de Três Elevadores em VHDL])
#show "Abstract": "Resumo"
#show regex("Index [Tt]erms"): "Palavras-chave"
#show "References": "Referências"
#show "TABLE": "TABELA"

#show: ieee.with(
  title: [Controlador de Três Elevadores em VHDL],
  abstract: [
    Este trabalho apresenta o projeto e a implementação, em VHDL, de um controlador para três elevadores em um edifício de 33 andares. A arquitetura modular combina controladores locais, organizados em Parte Operativa e Parte de Controle, e um escalonador global que utiliza uma política hierárquica baseada na posição e no movimento das cabines, associada a um mecanismo de envelhecimento das chamadas. A verificação funcional, realizada com o GHDL, resultou na aprovação dos três testbenches unitários e dos 12 cenários integrados obrigatórios, abrangendo movimentação, concorrência, manutenção, condições-limite e mitigação de starvation. A síntese lógica das cinco entidades, realizada com `ghdl --synth`, também foi concluída com sucesso.
  ],
  authors: (
    (
      name: "Acírio Gabriel Ferreira Barbosa",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "gabriel.barbosa.137@ufrn.edu.br",
    ),
    (
      name: "Luiz Renan da Silva Pontes",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "luizrenanpontes@gmail.com",
    ),
    (
      name: "Ramon Cândido Jales de Barros",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "ramon.jales.700@ufrn.edu.br",
    ),
    (
      name: "Pedro Lúcio de Azevedo",
      department: [Instituto Metrópole Digital],
      organization: [UFRN],
      location: [Natal, RN, Brasil],
      email: "pedro.azevedo.706@ufrn.edu.br",
    ),
  ),
  index-terms: ("VHDL", "Circuitos Lógicos", "Elevadores", "Escalonamento", "Verificação funcional"),
  bibliography: bibliography("refs.bib"),
  figure-supplement: [Fig.],
)

= Introdução

O controle de múltiplos elevadores envolve a coordenação de sistemas independentes, o gerenciamento de solicitações concorrentes e a definição de critérios de arbitragem para o atendimento de chamadas. Este trabalho tem como objetivo projetar, implementar e verificar, em VHDL, um controlador para três elevadores em um edifício de 33 andares, conforme os requisitos estabelecidos no enunciado da disciplina @enunciado.

A solução desenvolvida emprega uma arquitetura modular baseada na separação entre Parte Operativa (PO) e Parte de Controle (PC), associada a um escalonador global com seleção hierárquica de cabines. Entre as principais contribuições estão o gerenciamento de solicitações concorrentes, a reatribuição de chamadas durante a manutenção, a mitigação de _starvation_ e a verificação automatizada do sistema.

O artigo apresenta inicialmente a arquitetura geral, seguida das descrições da PO, da PC e do escalonador global. Na sequência, são discutidos a estratégia de verificação, os resultados experimentais, as limitações e as conclusões do trabalho.

= Arquitetura geral do sistema

A arquitetura geral do sistema, apresentada na @fig:integracao, é organizada pelo módulo `building_controller`, que instancia três controladores locais ($E_0$, $E_1$ e $E_2$) e um escalonador global. Cada controlador local é dividido em Parte Operativa (PO) e Parte de Controle (PC). As solicitações internas são encaminhadas à cabine identificada, enquanto as chamadas externas são registradas e distribuídas pelo escalonador segundo uma política hierárquica de seleção. Os controladores locais fornecem informações de posição, direção, estado operacional e confirmação de atendimento, permitindo ao escalonador acompanhar as atribuições. Em condições de manutenção, a cabine é excluída de novos despachos e suas chamadas externas pendentes são liberadas para reatribuição.

#figure(
  image("figuras/building_controller.svg", width: 90%),
  caption: [Arquitetura geral do sistema e integração entre
    o escalonador global e os três controladores locais.],
  placement: top,
  scope: "parent",
) <fig:integracao>

#figure(
  table(
    columns: (0.9fr, 2.3fr, 1.3fr),
    inset: (x: 3pt, y: 2pt),
    align: left,
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },
    fill: (x, y) => if y > 0 and calc.rem(y, 2) == 0 { rgb("#efefef") },

    table.header[Fluxo][Sinais][Tipo (bits)],

    [Controle comum \
     Amb. → B → G, E],
    [`clk`, `reset`, `start`],
    [`std_logic` (1 cada)],

    [Manutenção \
     Amb. → B → G, E],
    [`out_of_service`],
    [V3 (3); `std_logic` (1 por cabine)],

    [Seleção da cabine \
     Amb. → B],
    [`local_req_elev`],
    [`elev_id_t` (2)],

    [Pedido local \
     Amb. → B → E],
    [`local_req_floor` \
     `local_req_valid`],
    [`floor_raw_t` (6) \
     `std_logic` (1)],

    [Chamada externa \
     Amb. → B → G],
    [`ext_call_floor` \
     `ext_call_dir` \
     `ext_call_valid`],
    [`floor_raw_t` (6) \
     `direction_t` (2) \
     `std_logic` (1)],

    [Atribuição \
     G → E via B],
    [`assign_floor` → `ext_assign_floor` \
     `assign_dir` → `ext_assign_dir` \
     `assign_valid` → `ext_assign_valid`],
    [`floor_array_t` (18) \
     `dir_array_t` (6) \
     V3 (3)],

    [Estado das cabines \
     E → G, Amb. via B],
    [`current_floor` → `elev_floor` \
     `current_dir` → `elev_dir` \
     `fsm_state` → `elev_state`],
    [`floor_array_t` (18) \
     `dir_array_t` (6) \
     `state_array_t` (9)],

    [Confirmação \
     E → G via B],
    [`service_done` → `elev_service_done` \
     `serviced_floor` → `elev_serviced_flr` \
     `serviced_dir` → `elev_serviced_dir`],
    [V3 (3) \
     `floor_array_t` (18) \
     `dir_array_t` (6)],

    [Pendências externas \
     G → B],
    [`pending_up_vec`, `pending_down_vec`],
    [`request_vector_t` (33 cada)],

    [Diagnóstico \
     G, E → B],
    [`invalid_call_err` (G) \
     `invalid_floor_err` (E)],
    [`std_logic` (1 cada)],

    [Saídas globais \
     B → Amb.],
    [`done`, `invalid_floor_err`],
    [`std_logic` (1 cada)],
  ),
  caption: [Interfaces entre os módulos e respectivas larguras lógicas.],
  placement: top,
  scope: "parent",
) <tab:interfaces>

Na @tab:interfaces, B representa o `building_controller`, G o `global_scheduler`, E os controladores locais e Amb. o ambiente externo. V3 corresponde a um vetor de três bits, com um bit por cabine. As larguras dos arranjos representam o conjunto das três cabines, enquanto os tipos enumerados são apresentados segundo sua codificação binária compacta. Essas larguras coincidem com as observadas na síntese lógica pelo GHDL 6.1.0.

O identificador `local_req_elev` direciona a habilitação do pedido local à cabine correspondente. O reset comum, ativo em nível alto, é síncrono nos módulos locais e assíncrono no escalonador. Para assegurar a inicialização coerente, sua ativação deve abranger pelo menos uma borda de subida do relógio, condição respeitada pelos testbenches integrados. O sinal `done` indica que o escalonador está ocioso e não possui chamadas externas pendentes, independentemente dos pedidos locais. A saída `invalid_floor_err` agrega, por uma operação OR, os indicadores de erro dos três controladores locais e do escalonador.

= Parte Operativa

A separação entre a Parte Operativa (PO) e a Parte de Controle (PC) segue o modelo de máquina de estados finitos com caminho de dados (FSMD) @robucci_fsmd. A Parte Operativa (PO), descrita em nível RTL (Register Transfer Level) no módulo `elevator_datapath`, concentra os elementos responsáveis por armazenar e manipular os dados de cada cabine. Seus registradores são atualizados de forma síncrona na borda de subida do relógio, conforme os comandos emitidos pela Parte de Controle (PC), enquanto a lógica combinacional produz sinais de status que orientam as próximas decisões do sistema. Essa separação permite reutilizar o mesmo módulo nos três elevadores, mantendo registradores independentes para cada cabine.

== Pacote de tipos e constantes

O pacote `elevator_pkg` centraliza os tipos e as
constantes compartilhados entre os módulos do
sistema @chu2006. A representação dos 33 andares exige, no mínimo, seis bits. O subtipo `floor_raw_t` abrange os 64 códigos possíveis (0 a 63), enquanto `floor_valid_t` restringe os valores aos andares existentes (0 a 32). A função `is_valid_floor` valida os códigos recebidos antes de sua utilização como índices nos vetores de solicitações.

O subtipo `request_vector_t` representa as solicitações pendentes em um vetor de 33 bits, com um bit por andar. Os tipos enumerados `direction_t` e `elevator_state_t` representam as direções e os estados operacionais das cabines, enquanto os tipos de arranjo padronizam a comunicação entre os módulos. A constante `DOOR_OPEN_TIME` estabelece o limite de três ciclos habilitados de contagem para o temporizador da porta.

== Organização interna

A PO é composta por registradores, contadores e circuitos combinacionais, seguindo uma organização semelhante à de outros controladores de elevadores descritos em VHDL @ufsc_elevador. No bloco sequencial, o circuito reúne o registrador de andar atual (`r_floor`), o registrador de direção (`r_dir`), três vetores de solicitações (`r_local_req`, `r_ext_up_req` e `r_ext_down_req`), além do contador da porta (`r_door_count`) e do registrador de erro (`r_invalid_err`). Enquanto esses elementos são atualizados na borda de subida do relógio, a lógica combinacional processa continuamente os dados armazenados para identificar solicitações no andar atual, acima ou abaixo da cabine. Essa organização, apresentada na @fig-po, permite que a PO forneça sinais de status à Parte de Controle (PC) sem expor diretamente seus vetores de solicitações.

#figure(
  image("figuras/po_datapath.svg", width: 75%),
  placement: top,
  scope: "parent",
  caption: [Organização interna da Parte Operativa
    e sua interface com a Parte de Controle.],
) <fig-po>

O comportamento dos registradores internos obedece a regras de prioridade e proteção de faixa. O sinal de reset síncrono, ativo em nível lógico alto, sobrepõe-se aos demais comandos, inicializando o andar da cabine em zero, definindo a direção como `DIR_IDLE`, limpando os vetores de solicitações e zerando o contador e o indicador de erro. Durante a operação normal, `r_floor` é incrementado ou decrementado em uma unidade por ciclo, mediante a ativação exclusiva do respectivo comando de movimento e respeitando os limites do edifício. Por sua vez, `r_dir` é atualizado mediante habilitação explícita da PC, preservando a direção anteriormente armazenada nos demais casos.

O gerenciamento das solicitações distingue a origem e a validade de cada chamado antes de atualizar os vetores internos. Pedidos locais são gravados em `r_local_req` quando `local_req_valid` está ativo para um andar válido, enquanto códigos de 33 a 63 são descartados e ativam `invalid_floor_err` no mesmo ciclo. Já as atribuições externas são distribuídas entre os vetores de subida e descida mediante `ext_assign_valid`, descartando-se comandos com direção `DIR_IDLE`, subida no último andar ou descida no térreo. Ao atingir um destino, o sinal `cmd_clear_floor` zera o pavimento atual nos três vetores, mas, caso uma nova gravação coincida com a limpeza na mesma borda e andar, a inclusão prevalece para preservar a solicitação.

O tratamento de exceções também contempla o estado de manutenção da cabine, indicado pelo sinal `out_of_service`. Nessa condição, os vetores de chamadas externas são zerados na borda de subida do relógio e novas atribuições externas são bloqueadas, ao passo que as solicitações internas permanecem preservadas e continuam sendo registradas normalmente. Esse mecanismo atua em sincronismo com a liberação de chamados pelo escalonador global, evitando a duplicação de atendimentos quando a cabine retorna ao serviço.

A geração dos sinais de status baseia-se na consolidação combinacional das solicitações registradas. A operação OR bit a bit entre os três vetores produz o vetor unificado `s_requests`. A partir desse vetor e da posição atual da cabine, a lógica combinacional identifica a existência de solicitações no andar corrente, acima ou abaixo dele, por meio dos sinais `has_req_here`, `has_req_above` e `has_req_below`, respectivamente. Dessa forma, a PO abstrai a análise dos 33 andares em indicadores binários, permitindo que a PC se concentre nas transições de estado e nas decisões de atendimento.

Por fim, a temporização da porta é realizada por um contador dedicado na PO. O registrador `r_door_count` é incrementado mediante habilitação da PC, sendo o comando de zeragem prioritário sobre a contagem. Ao alcançar o limite definido pela constante `DOOR_OPEN_TIME`, o contador satura e o sinal `door_timer_done` é ativado. A PO sinaliza, portanto, a conclusão da contagem, enquanto a duração das etapas de abertura, permanência e fechamento das portas é determinada pela sequência de estados da PC.

== Interface entre PO e PC

A integração entre a PO e a PC ocorre por meio de sinais de controle e de status, complementados pelas entradas de solicitação e manutenção. Os comandos listados na @tab-po-controle coordenam as operações síncronas sobre os registradores internos. Diferentemente da organização sugerida no enunciado, o registro das solicitações utiliza sinais de habilitação próprios, independentemente dos comandos da PC. Essa escolha permite receber pedidos durante o deslocamento e a temporização das portas, sem acrescentar à FSM a lógica de habilitação dessas operações. A PC permanece responsável pelas decisões de movimentação e atendimento, orientadas pelos sinais de status da PO. A entrada `out_of_service`, compartilhada entre os dois blocos, indica a condição de manutenção da cabine.

#figure(
  table(
    columns: (auto, 1fr),
    align: (left, left),
    inset: (x: 5pt, y: 3pt),
    stroke: (x, y) => if y <= 1 {
      (top: 0.5pt)
    },

    table.header[Sinal (sentido/tipo)][Função],

    [`cmd_inc_floor` \ #text(size: 8pt)[in / std_logic]],
    [Incrementa o andar.],

    [`cmd_dec_floor` \ #text(size: 8pt)[in / std_logic]],
    [Decrementa o andar.],

    [`cmd_set_dir` \ #text(size: 8pt)[in / direction_t]],
    [Define a direção a ser carregada.],

    [`cmd_load_dir` \ #text(size: 8pt)[in / std_logic]],
    [Habilita a carga da direção.],

    [`cmd_clear_floor` \ #text(size: 8pt)[in / std_logic]],
    [Limpa as solicitações do andar atual.],

    [`cmd_door_cnt_rst` \ #text(size: 8pt)[in / std_logic]],
    [Zera o contador da porta.],

    [`cmd_door_cnt_en` \ #text(size: 8pt)[in / std_logic]],
    [Habilita a contagem.],
  ),
  caption: [Sinais de controle da Parte Operativa (PC → PO).],
  placement: none,
) <tab-po-controle>

A @tab-po-status reúne os sinais produzidos pela PO. As informações de posição, direção, existência de solicitações pendentes e conclusão da temporização realimentam a PC, enquanto a posição e a direção também são encaminhadas ao escalonador global. O sinal `invalid_floor_err` é propagado ao módulo de integração por intermédio do controlador local. Em ambas as tabelas, o sentido dos sinais é definido em relação à PO. O tipo `std_logic` representa um bit, enquanto `floor_valid_t` e `direction_t` requerem, respectivamente, seis e dois bits em uma codificação binária compacta.

#figure(
  table(
    columns: (auto, 1fr),
    align: (left, left),
    inset: (x: 5pt, y: 3pt),
    stroke: (x, y) => if y <= 1 {
      (top: 0.5pt)
    },

    table.header[Sinal (sentido/tipo)][Função],

    [`current_floor` \ #text(size: 8pt)[out / floor_valid_t]],
    [Andar atual.],

    [`current_dir` \ #text(size: 8pt)[out / direction_t]],
    [Direção atual.],

    [`has_req_here` \ #text(size: 8pt)[out / std_logic]],
    [Indica solicitações no andar atual.],

    [`has_req_above` \ #text(size: 8pt)[out / std_logic]],
    [Indica solicitações acima.],

    [`has_req_below` \ #text(size: 8pt)[out / std_logic]],
    [Indica solicitações abaixo.],

    [`door_timer_done` \ #text(size: 8pt)[out / std_logic]],
    [Indica o término da temporização.],

    [`invalid_floor_err` \ #text(size: 8pt)[out / std_logic]],
    [Sinaliza um código de andar inválido.],
  ),
  caption: [Sinais de status da Parte Operativa.],
  placement: none,
) <tab-po-status>

== Verificação funcional

A verificação unitária da PO foi realizada por meio de um testbench autoverificável @pedroni2010, implementado no módulo `tb_elevator_datapath`, utilizando o simulador GHDL 6.1.0, o padrão VHDL-2008 e um relógio de período de 10 ns. Os estímulos são aplicados na borda de descida, e as saídas são verificadas 1 ns após a borda de subida mediante instruções `assert`, permitindo a estabilização dos sinais.

Os 14 cenários unitários e a verificação adicional do comportamento durante a manutenção foram aprovados, com encerramento da simulação em 2586 ns por meio de `std.env.finish`. A @tab-po-testes sintetiza a cobertura funcional obtida. A análise, a elaboração e a síntese lógica do módulo com `ghdl --synth` também foram concluídas com sucesso.

#figure(
  table(
    columns: (auto, 1fr),
    align: (center, left),
    inset: (x: 5pt, y: 3pt),
    stroke: (x, y) => if y <= 1 {
      (top: 0.5pt)
    },
    table.header[Cenários][Funcionalidade verificada],
    [1 e 14], [Reset e inicialização],
    [2–4], [Movimentação, limites e conflitos],
    [5], [Carga e retenção da direção],
    [6–7], [Registro de solicitações],
    [8–10], [Comparadores, limpeza e concorrência],
    [11–12], [Validação de entradas],
    [13], [Temporização da porta],
    [Adicional], [Manutenção e preservação de pedidos locais],
  ),
  caption: [Cobertura funcional dos testes unitários da PO.],
  placement: none,
) <tab-po-testes>

=== Análise das formas de onda

A @fig-po-limites evidencia a proteção dos limites de andar e a validação das solicitações locais. No painel (a), a tentativa de decremento aos 105 ns mantém a cabine no térreo, enquanto, no painel (b), o comando de incremento aos 435 ns preserva sua posição no andar 32. No painel (c), a aplicação dos códigos inválidos 33 e 63 provoca a ativação de `invalid_floor_err`, sem alterar a solicitação válida previamente registrada em `r_local_req(32)`. Esses resultados demonstram a proteção de faixa e o tratamento de entradas inválidas pela PO.

#figure(
  image("figuras/po_limites_validacao.svg", width: 90%),
  caption: [Verificação dos limites de andar e
    validação de solicitações na Parte Operativa.],
  placement: none,
) <fig-po-limites>

A validação do cenário 10 no testbench do sistema integrado confirmou a proteção dos limites físicos do edifício e a rejeição de códigos de andar inválidos. As chamadas externas de descida no térreo e de subida no último andar também foram rejeitadas sem gerar pendências no escalonador. Dessa forma, os requisitos de proteção de faixa e validação de entradas estabelecidos no enunciado foram atendidos nos testes realizados.

== Escalabilidade do sistema

=== Expansão para 100 andares

A expansão para 100 andares (0 a 99) exigiria redefinir `NUM_FLOORS` para 100, `MAX_FLOOR` para 99 e `FLOOR_WIDTH` para 7, ajustando `floor_raw_t` (0 a 127), `floor_valid_t` (0 a 99) e os vetores de pedidos para 100 bits. No escalonador, `priority_stride` passaria a 100, elevando o custo máximo a 299 e exigindo nove bits para sua representação, além da redefinição de `cost_inf`. A parametrização facilita essa expansão, embora seja necessário revisar as interfaces fixas, os testbenches e o aumento da utilização de recursos lógicos.

=== Expansão para 10 elevadores

A ampliação para dez elevadores demandaria redefinir `NUM_ELEVATORS` para 10 e `ELEV_ID_WIDTH` para 4 no pacote, validando apenas os índices de 0 a 9 entre os 16 possíveis. Essa mudança exigiria redimensionar os arranjos, os sinais de atribuição e as instâncias do controlador local, sem alterar o comportamento interno da PO. Já o escalonador global passaria a avaliar dez candidatos sob o mesmo desempate pelo menor índice, requerendo revisão das interfaces fixas e dos testes de concorrência, cabendo destacar que tais expansões não foram implementadas nem validadas neste trabalho.

// _Seção a completar pelo integrante 2._
#include "controle-local.typ"

= Escalonador global

== Especificação do algoritmo
Cada elevador gerencia suas solicitações internas e o deslocamento entre os 33 andares, enquanto o `global_scheduler` arbitra as chamadas externas de corredor (_hall_). Toda chamada possui andar $f in [0, 32]$ e sentido $d in \{"DIR_UP", "DIR_DOWN"\}$, percorrendo três estados:

+ *Pendente:* com `ext_call_valid = '1'`, andar válido e sentido fisicamente possível, ativa-se o bit correspondente em `r_pend_up` ou `r_pend_down`. Chamadas fora da faixa `0..32`, com `DIR_IDLE`, `DIR_DOWN` no térreo ($f = 0$) ou `DIR_UP` no topo ($f = 32$) são ignoradas e pulsam `invalid_call_err`.
+ *Atribuída:* ao selecionar um elevador elegível $E_i$, o módulo marca o bit global em `r_assign_up/down`, registra a posse exclusiva na matriz da cabine (`r_elev_assign_up/down(i)`) e emite um pulso de 1 ciclo em `assign_valid(i)`, impedindo despacho duplicado.
+ *Atendida:* quando $E_i$ conclui a parada em operação normal (`out_of_service(i) = '0'`) e pulsa `elev_service_done(i)` no andar $f$, o escalonador consulta a posse de $E_i$ naquele pavimento e zera pendência, atribuição global, posse e idade. Confirmações de atendimento sem uma atribuição pertencente à cabine naquele andar não alteram os registros globais.

Para uma chamada candidata $(f_c, d_c)$, o custo
$C_i$ de cada elevador $E_i$ ($i in \{0, 1, 2\}$)
é avaliado em paralelo conforme a @eq:custo_sched,
considerando uma hierarquia de prioridades e a
distância até o andar solicitado:

$ C_i = cases(
  "cost_inf" & "se indisponível",
  33 p_i + abs(f_i - f_c) & "caso contrário"
) $ <eq:custo_sched>

O nível de prioridade $p_i$ assume três valores: 0 para cabines paradas no andar solicitado; 1 para cabines em movimento no sentido da chamada e cuja posição permite alcançar o pavimento sem inverter a direção; e 2 para as demais cabines disponíveis. Os estados `ST_IDLE`, `ST_DOOR_OPENING`, `ST_DOOR_OPEN` e `ST_DOOR_CLOSING` caracterizam cabines estacionárias, independentemente da direção armazenada.

O fator 33, definido por `MAX_FLOOR + 1`, supera a distância máxima entre pavimentos (32), garantindo que os intervalos de custo dos três níveis não se sobreponham. Seleciona-se a cabine de menor custo, com desempate pelo menor índice. Cabines em manutenção são excluídas da seleção. Conforme facultado pelo enunciado, o termo de carga foi omitido para simplificar a lógica combinacional de cálculo do custo.

Para mitigar o risco de inanição (_starvation_), emprega-se uma estratégia de envelhecimento das solicitações @silberschatz2018. Cada par $(f, d)$ dispõe de um contador de idade saturado em 255, incrementado a cada varredura enquanto a chamada permanece pendente e não atribuída. Ao atingir o limiar `age_threshold = 32`, a solicitação passa a ter prioridade na seleção de chamadas candidatas, conforme o @alg:escalonador_sched.

#figure(
  kind: "algoritmo",
  supplement: [Algoritmo],
  caption: [Ciclo de seleção e despacho do escalonador global],
  placement: top,
  text(size: 8pt)[```
1: aguarde start = 1 e chamada pendente sem dono
2: incremente as idades (saturação em 255)
3: se existe chamada sem dono com idade >= 32 então
4:   selecione a envelhecida de menor andar
5: senão
6:   selecione a chamada de menor índice
7: para cada cabine disponível Ei:
8:   determine a distância di ao andar solicitado
9:   determine o nível de prioridade pi:
       0: parada no andar solicitado
       1: em movimento compatível
       2: demais cabines disponíveis
10:  calcule Ci = 33*pi + di
11: selecione o menor Ci, desempatando pelo índice
12: se existe cabine elegível então
13:   registre a atribuição e a posse
14:   emita assign_valid(i) e zere a idade
15: retorne ao estado de espera
```],
) <alg:escalonador_sched>

== Arquitetura interna (PO e PC)
O `global_scheduler` segue o particionamento entre Parte Operativa (PO) e Parte de Controle (PC) (@fig:arch_sched) @mano2017. A PO concentra os registradores e operadores aritméticos em quatro blocos: (i) o *banco de chamadas e posse*, com os vetores globais `r_pend_up/down` e `r_assign_up/down` (33 bits), a matriz de posse por cabine `r_elev_assign_up/down` ($3 times 33$ bits) e os contadores `r_age_up/down`; (ii) o *seletor de candidata*, que varre os andares em duas passadas (primeiro `idade >= 32`, depois menor índice) e sinaliza `st_has_unassigned`; (iii) o *registrador de candidata e avaliador paralelo de custo* (`p_po_cost_eval`); e (iv) os *registradores de saída*.

#figure(
  image("figuras/global_scheduler_diagram.svg", width: 82%),
  caption: [Arquitetura interna do `global_scheduler` (separação PO/PC). Fonte: elaboração própria, com assistência de IA.],
  scope: "parent",
  placement: top,
) <fig:arch_sched>

A PC é uma FSM síncrona de quatro estados (`st_idle`, `st_scan`, `st_eval` e `st_assign`) que realiza cada despacho em *3 ciclos de clock* (@tab:sinais_internos_sched). Em `st_idle`, havendo `start = '1'` e `st_has_unassigned = '1'`, avança para `st_scan` e ativa `cmd_inc_age` e `cmd_latch_cand`. Em `st_eval`, aguarda a estabilização dos custos paralelos e de `w_best_elev`. Em `st_assign`, aciona `cmd_commit_assign` para efetivar a posse e pulsar `assign_valid(w_best_elev)` por 1 ciclo (ou apenas retorna a `st_idle` se `w_has_eligible = '0'`).

#figure(
  caption: [Sinais internos de controle e status do `global_scheduler`],
  placement: top,
  table(
    columns: (auto, auto, 1fr),
    align: (left, center, left),
    inset: (x: 4pt, y: 2.5pt),
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },

    table.header[Sinal][Direção][Função],
    [`cmd_inc_age`], [PC $->$ PO], [Incrementa idade das chamadas pendentes sem dono],
    [`cmd_latch_cand`], [PC $->$ PO], [Congela andar e direção da chamada candidata $(f_c, d_c)$],
    [`cmd_commit_assign`], [PC $->$ PO], [Trava posse em `r_assign_*` e `r_elev_assign_*`, zera idade e pulsa `assign_valid`],
    [`st_has_unassigned`], [PO $->$ PC], [Indica existência de chamada pendente não atribuída],
    [`w_has_eligible`], [PO $->$ PC], [Indica ao menos um elevador disponível ($C_i < 99$)],
  )
) <tab:sinais_internos_sched>

== Implementação em VHDL
Para sintetizar registradores enxutos, os contadores e custos usam inteiros com faixa explícita (`age_t` e `cost_t` em `0 to 255`). As atualizações de `r_pend_*`, `r_assign_*` e `r_elev_assign_*` são centralizadas no processo síncrono `p_po_requests` por meio de variáveis intermediárias, evitando múltiplos drivers. Os vetores permitem armazenar múltiplas chamadas pendentes, embora a interface receba apenas uma chamada externa por ciclo, exigindo a serialização de acionamentos simultâneos.

O mapa de posse por elevador (`r_elev_assign_up/down`) permite acumular múltiplas chamadas atribuídas à mesma cabine e desvincula a baixa do sentido instantâneo de deslocamento. Quando `elev_service_done(i)` pulsa com `out_of_service(i) = '0'`, duas verificações independentes permitem remover as chamadas de subida e descida pertencentes a $E_i$ no andar atendido. Essa operação é compatível com a PO local, que mantém vetores externos distintos por sentido, mas limpa conjuntamente as solicitações do andar atual durante o atendimento.

O tratamento de manutenção ocorre em duas frentes: a ativação de `out_of_service(i)` bloqueia combinacionalmente novos despachos e, na borda de subida do relógio, libera as atribuições da cabine, preservando as chamadas pendentes para reescalonamento. No processo `p_po_cost_eval`, a distância é calculada por subtração condicional não negativa, garantindo compatibilidade com a síntese lógica pelo GHDL. A constante `priority_stride`, definida como `MAX_FLOOR + 1`, separa os níveis de prioridade, enquanto a varredura crescente e a comparação estrita de custos garantem o desempate pelo menor índice. Na PC, valores padrão no processo combinacional evitam a inferência de _latches_.

== Verificação do escalonador
O testbench `tb_global_scheduler.vhd`, executado no GHDL 6.1.0 (_backend_ `mcode`, VHDL-2008), concluiu em 5206 ns os dez testes originais, a regressão de manutenção, os 14 casos dirigidos de seleção hierárquica e as seis verificações adicionais dos estados de porta, todos aprovados. Os testes dirigidos verificaram as prioridades de seleção nos dois sentidos, o desempate, a compatibilidade espacial e a exclusão de cabines em manutenção. A síntese lógica do módulo também foi bem-sucedida. A validação integrada do escalonamento é apresentada nos cenários 5 a 10 e 12 da @tab:cobertura.

#figure(
  image("figuras/cenario_12_anti_starvation.svg", width: 82%),
  caption: [Formas de onda do `global_scheduler`: (A) ciclo de despacho em 3 clocks (`st_idle` $->$ `st_scan` $->$ `st_eval` $->$ `st_assign`) atribuindo o andar 15 a $E_1$ aos 135 ns; e (B) preempção do andar 30 (idade $>= 32$) sobre chamada recente no andar 1, despachando `assign_valid = "100"` a $E_0$ aos 2465 ns. Fonte: elaboração própria, a partir da simulação no GHDL.],
  placement: top,
  scope: "parent",
) <fig:onda_sched>

A ocorrência de _starvation_ não pode ser formalmente descartada, embora o mecanismo de envelhecimento reduza o risco de postergação das chamadas não atribuídas. Na verificação do mecanismo *anti-starvation* (C12, @fig:onda_sched), a chamada de descida no andar 30 permanece retida por 35 varreduras completas (140 ciclos) enquanto todas as cabines permanecem em `ST_OUT_OF_SERVICE`, fazendo sua idade ultrapassar o limiar `age_threshold = 32`. Ao injetar uma chamada recente de subida no andar 1 (`2435–2445 ns`) e restabelecer $E_0$ no andar 15, a primeira passada do seletor mantém `r_cand_floor = 30` travado e efetiva o despacho para $E_0$ (`assign_valid = "100"`) aos 2465 ns, preservando `{1}` pendente na fila. Em operação normal sem bloqueio prolongado de frota, as chamadas tendem a ser atribuídas antes de atingir o limiar de envelhecimento.

A implementação de prioridades especiais, como bombeiros, acessibilidade e emergência, exigiria ampliar as interfaces e os registradores de solicitações para representar diferentes classes de atendimento. O seletor do escalonador deveria considerar essas classes na escolha da chamada candidata, enquanto a FSM local precisaria ser adaptada para tratar modos especiais de operação e temporização das portas. Essas funcionalidades não foram implementadas neste trabalho.

#include "integracao-verificacao.typ"

// Após a rodada final, atualizar também o resumo e conferir o total de 10 a 12 páginas.