# Integração e verificação do controlador de três elevadores

## Arquitetura de integração

O módulo `building_controller` instancia três controladores locais, identificados como E0, E1 e E2, e um escalonador global. O identificador da cabine seleciona qual controlador recebe o pulso de pedido local. Para chamadas externas, o escalonador recebe o andar e o sentido desejado, registra a chamada e envia um pulso de atribuição ao controlador selecionado. Cada controlador publica seu andar, sentido de deslocamento e estado operacional. Quando abre a porta no andar atendido, também devolve um pulso de confirmação e a identificação do andar. Essa realimentação permite associar a baixa da chamada ao atendimento.

![Diagrama de blocos do controlador de três elevadores](../diagrams/building_controller.png)

**Figura 1.** Integração do escalonador com os três controladores locais. As linhas contínuas transportam pedidos ou atribuições. As linhas tracejadas representam o retorno de posição, direção, estado e atendimento ao escalonador. [Fonte editável](../diagrams/building_controller.svg).

| Fluxo | Sinais principais | Função |
|---|---|---|
| Teclado da cabine → prédio | `local_req_elev`, `local_req_floor`, `local_req_valid` | Encaminhar o pedido somente à cabine selecionada. |
| Botão do andar → escalonador | `ext_call_floor`, `ext_call_dir`, `ext_call_valid` | Registrar a chamada pelo par andar e sentido. |
| Escalonador → cabine | `assign_valid(i)`, `assign_floor(i)`, `assign_dir(i)` | Informar à cabine i o destino atribuído. |
| Cabine → escalonador | `elev_floor`, `elev_dir`, `elev_state`, `elev_service_done`, `elev_serviced_flr`, `elev_serviced_dir` | Informar condição operacional e confirmação da abertura no andar atendido. |
| Prédio → ambiente de teste | `done`, `invalid_floor_err` | Indicar fim das pendências externas e combinar os sinais de erro de entrada. |

## Estratégia de verificação

O testbench integrado usa clock de 10 ns. Cada cenário parte de um reset independente, ativo por três ciclos. As cabines são posicionadas por solicitações locais. Os estímulos incluem pedidos locais e chamadas externas nos dois sentidos. As asserções conferem os limites do prédio, o deslocamento a cada ciclo, a ordem de atendimento e a operação das portas. A simulação tem um limite de ciclos para cada espera e encerra automaticamente. Cada cenário gera um log e uma forma de onda.

Uma chamada externa é identificada pelo par (andar, sentido). O monitor verifica se a entrada se torna pendente, se é atribuída uma única vez e se permanece registrada até que a cabine designada abra a porta no andar correspondente. O monitor lê as atribuições, confirmações e pendências dentro do arranjo em teste por referências hierárquicas VHDL-2008. Para concluir um cenário, o testbench combina a indicação de pendências externas `done` com o estado das cabines e as verificações dos pedidos locais.

O código foi analisado e elaborado com GHDL 6.1.0 (mcode), em VHDL-2008. O script cria uma biblioteca de trabalho nova a cada rodada e conserva os registros de versão do simulador e os valores SHA-256 das fontes. Os resultados são da rodada de 09/12/2026 após integrar a Parte Operativa da main. [Compilação](../../sim/logs/20261209-170243-708648/resultado.md) · [Rodada integrada](../../sim/logs/20261209-170243-714656/resultado.md).

## Cobertura funcional

A coluna de resultado registra a primeira falha observada em cada cenário reprovado.

| Cenário | Estímulo | Critério de aprovação | Resultado nesta rodada |
|---|---|---|---|
| 1 · Inicialização | Reset e ativação do sistema | E0–E2 no andar 0, ociosos, com portas fechadas e sem pedidos ou atribuições | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C01.log) |
| 2 · Pedido local simples | E0 solicita o andar 10 | Percurso de um andar por ciclo, abertura em 10 e retorno ao repouso | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C02.log) |
| 3 · Pedidos locais múltiplos | E0 solicita 5, 12 e 20 | Atendimento nessa ordem, sem regressão no percurso ascendente | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C03.log) |
| 4 · Inversão de sentido | E1 em subida recebe pedidos para 22 e 8 | E1 atende 22 antes de inverter para 8 | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C04.log) |
| 5 · Atendimento no mesmo andar | E0 parado em 7, chamada 7↑ | E0 abre sem deslocamento, confirma e a chamada é baixada | Falhou. A chamada 7↑ permaneceu pendente após a abertura. [Log](../../sim/logs/20261209-170243-714656/C05.log) |
| 6 · Proximidade | E0 em 2, E1 em 15, E2 em 28, chamada 12↑ | Apenas E1 recebe a chamada e abre no andar 12 | Falhou. A chamada 12↑ permaneceu pendente após a abertura. [Log](../../sim/logs/20261209-170243-714656/C06.log) |
| 7 · Direção compatível | E0 em subida no 4, E1 em descida no 14, E2 parado no 25, chamada 9↑ | E0 é selecionado e abre no andar 9 | Falhou. A chamada 9↑ permaneceu pendente após a abertura. [Log](../../sim/logs/20261209-170243-714656/C07.log) |
| 8 · Chamadas concorrentes | Chamadas 3↑, 11↓, 19↑ e 27↓ em ciclos consecutivos | Movimento em paralelo, atribuição única e baixa após a abertura para cada chamada | Falhou. A chamada 3↑ permaneceu pendente após a abertura. [Log](../../sim/logs/20261209-170243-714656/C08.log) |
| 9 · Desempate | E0 em 8, E1 em 12, E2 em 32, chamada 10↑ | E0 é selecionado e E1 e E2 permanecem em seus andares | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C09.log) |
| 10 · Limites | Códigos de 33 a 63, 0↓, 32↑ e viagens aos andares 0 e 32 | Entradas proibidas sem pendência ou atendimento, comandos respeitam os limites | Falhou. O escalonador registrou 0↓. [Log](../../sim/logs/20261209-170243-714656/C10.log) |
| 11 · Inserção durante o movimento | Pedidos para 8 e 16, inclusão de 12, chamadas 14↑ e 3↓ | Três cabines em paralelo, preservação dos pedidos antigos e novos, atendimento dos locais em ordem | Aprovado. [Log](../../sim/logs/20261209-170243-714656/C11.log) |
| 12 · Espera de chamada distante | 30↓ pendente durante injeção de chamadas entre 2 e 8 | Atendimento do andar 30 durante a chegada de novas chamadas próximas | Falhou na baixa de 6↑, antes da verificação da espera de 30↓. [Log](../../sim/logs/20261209-170243-714656/C12.log) |

## Resultados e discussão

Os três testbenches unitários passaram. Na integração, **6 dos 12 cenários passaram**: C01, C02, C03, C04, C09 e C11. O cenário C02 demonstrou o atendimento completo de um pedido local. [Testes unitários](../../sim/logs/20261209-170243-708098/resultado.md).

![Atendimento local no cenário 2](figuras/C02.png)

**Figura 2.** E0 sobe para o andar 10 e confirma a abertura da porta.

![Atendimento no cenário 6](figuras/C06.png)

**Figura 3.** E1 recebe 12↑ e desce ao 12. A confirmação informa DIR_DOWN e a pendência de subida continua ativa.

![Chamadas concorrentes no cenário 8](figuras/C08.png)

**Figura 4.** O escalonador atribui chamadas a E0, E1 e E2. A execução é interrompida quando a chamada 3↑ permanece pendente após a abertura de E0.

![Registro de chamada proibida no cenário 10](figuras/C10.png)

**Figura 5.** O vetor de descida registra a chamada 0↓. A rodada principal termina em 976 ns. A repetição usada na figura foi estendida para exibir a transição.

![Diagnóstico do cenário 12](figuras/C12.png)

**Figura 6.** O cenário 12 é interrompido em 636 ns pela falha na baixa de 6↑. A espera da chamada distante 30↓ ainda precisa ser avaliada.

## Limitações e conclusão da rodada

Com a Parte Operativa integrada, foram confirmados a inicialização, o atendimento local, a inversão de sentido, o desempate e a recepção de novos pedidos durante o movimento. As falhas de baixa limitam a verificação de concorrência e de espera. O cenário 12 mede a espera sob estímulos específicos. Uma garantia geral de ausência de *starvation* exige uma análise da política.

## Falhas para o integrante responsável pelo escalonador

- **C05, C06, C07, C08 e C12:** após a abertura no elevador designado, a chamada permanece pendente. Rode python sim/run.py test --scenario 5 para reproduzir o atendimento sem deslocamento (7↑) e python sim/run.py test --scenario 6 para reproduzir o atendimento de 12↑ com a cabine chegando em descida. A leitura do código indica que a baixa usa o sentido reportado na confirmação. Conferir o vínculo entre a chamada original, o sentido solicitado e a cabine designada.
- **C10:** rode python sim/run.py test --scenario 10. O escalonador registra descida no térreo. A rodada para nessa falha. Após a correção, reexecute para conferir a regra de subida no último andar e o restante do cenário.
- Repetir os 12 cenários e atualizar os resultados e as figuras depois das correções.
