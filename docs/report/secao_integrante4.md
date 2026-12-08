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

O código foi analisado e elaborado com GHDL 6.1.0 (mcode), em VHDL-2008. O script cria uma biblioteca de trabalho nova a cada rodada e conserva os registros de versão do simulador e os valores SHA-256 das fontes. Os resultados a seguir são da cópia atual dos módulos. [Compilação](../../sim/logs/20261207-234010-612340/resultado.md) · [Rodada integrada](../../sim/logs/20261207-234010-612142/resultado.md).

## Cobertura funcional

Na coluna de resultado, **interrompido na preparação** significa que a execução retornou falha ao tentar posicionar ou mover uma cabine antes do estímulo principal. A coluna de critério descreve o que o cenário verifica quando chega à etapa correspondente.

| Cenário | Estímulo | Critério de aprovação | Resultado nesta rodada |
|---|---|---|---|
| 1 · Inicialização | Reset e ativação do sistema | E0–E2 no andar 0, ociosos, com portas fechadas e sem pedidos ou atribuições | Aprovado. [Log](../../sim/logs/20261207-234010-612142/C01.log) |
| 2 · Pedido local simples | E0 solicita o andar 10 | Percurso de um andar por ciclo, abertura em 10 e retorno ao repouso | Falhou. E0 ficou no andar 0. [Log](../../sim/logs/20261207-234010-612142/C02.log) |
| 3 · Pedidos locais múltiplos | E0 solicita 5, 12 e 20 | Atendimento nessa ordem, sem regressão no percurso ascendente | Falhou. E0 ficou no andar 0. [Log](../../sim/logs/20261207-234010-612142/C03.log) |
| 4 · Inversão de sentido | E1 em subida recebe pedidos para 22 e 8 | E1 atende 22 antes de inverter para 8 | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C04.log) |
| 5 · Atendimento no mesmo andar | E0 parado em 7, chamada 7↑ | E0 abre sem deslocamento, confirma e a chamada é baixada | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C05.log) |
| 6 · Proximidade | E0 em 2, E1 em 15, E2 em 28, chamada 12↑ | Apenas E1 recebe a chamada e abre no andar 12 | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C06.log) |
| 7 · Direção compatível | E0 em subida no 4, E1 em descida no 14, E2 parado no 25, chamada 9↑ | E0 é selecionado e abre no andar 9 | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C07.log) |
| 8 · Chamadas concorrentes | Chamadas 3↑, 11↓, 19↑ e 27↓ em ciclos consecutivos | Movimento em paralelo, atribuição única e baixa após a abertura para cada chamada | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C08.log) |
| 9 · Desempate | E0 em 8, E1 em 12, E2 em 32, chamada 10↑ | E0 é selecionado e E1 e E2 permanecem em seus andares | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C09.log) |
| 10 · Limites | Códigos de 33 a 63, 0↓, 32↑ e viagens aos andares 0 e 32 | Entradas proibidas sem pendência ou atendimento, comandos respeitam os limites | Falhou. O escalonador registrou 0↓. [Log](../../sim/logs/20261207-234010-612142/C10.log) |
| 11 · Inserção durante o movimento | Pedidos para 8 e 16, inclusão de 12, chamadas 14↑ e 3↓ | Três cabines em paralelo, preservação dos pedidos antigos e novos, atendimento dos locais em ordem | Interrompido na preparação. [Log](../../sim/logs/20261207-234010-612142/C11.log) |
| 12 · Espera de chamada distante | 30↓ pendente durante injeção de chamadas entre 2 e 8 | Atendimento do andar 30 durante a chegada de novas chamadas próximas | Falhou. O andar 30 foi atribuído, mas sem abertura e baixa até o limite do teste. [Log](../../sim/logs/20261207-234010-612142/C12.log) |

## Resultados e discussão

Na rodada integrada, **1 dos 12 cenários passou**. O código passou pela análise e elaboração. No teste unitário, o escalonador passou, o controlador local falhou ao tentar mover uma cabine, e o testbench da PO estava vazio. O teste unitário do escalonador fornece confirmações de atendimento pelo próprio testbench. Na integração essas confirmações dependem do funcionamento da cabine. [Rodada dos testes unitários](../../sim/logs/20261207-234010-612888/resultado.md).

![Pedido local no cenário 2](../../sim/imagens_de_forma_de_onda/20261207-234010-612142/C02.png)

**Figura 2.** Diagnóstico do pedido local para o andar 10. O pulso chega à cabine E0, mas o status de pedido acima permanece em zero, a PC não emite comando de subida e a posição permanece no térreo.

![Registro de uma chamada proibida no térreo no cenário 10](../../sim/imagens_de_forma_de_onda/20261207-234010-612142/C10.png)

**Figura 3.** Diagnóstico do limite inferior. O vetor de chamadas de descida registra o andar 0 após o pulso de entrada. A asserção interrompe a simulação em 976 ns. O caso 32↑ e as viagens aos andares extremos serão verificados na rodada que ultrapassar esse ponto.

![Atribuições na presença de pedidos próximos e da chamada distante no cenário 12](../../sim/imagens_de_forma_de_onda/20261207-234010-612142/C12.png)

**Figura 4.** Atribuições iniciais do cenário 12. A chamada de descida do andar 30 chega a ser atribuída a E0 em 406 ns. O sinal de confirmação de atendimento permanece inativo na janela exibida. A execução atingiu o limite do teste sem registrar a abertura para esse pedido.

## Limitações e conclusão da rodada

Na versão executada, a PO local é provisória. O andar, a direção, a existência de pedidos e a indicação de término do temporizador ficam fixos. Isso limita a evidência a inicialização, registro e atribuição de chamadas, propagação de entradas e detecção de falhas. A entrega final precisa das ondas de um atendimento local completo (C02), de uma chamada global desde a entrada até a baixa (C06) e da operação concorrente (C08).

O cenário 12 mede a espera sob a sequência de estímulos aplicada. A ausência de *starvation* nessa sequência, quando demonstrada, é evidência experimental. Uma garantia geral requer uma justificativa separada da política de escalonamento. Nesta rodada foi possível confirmar o reset, a elaboração do sistema e a falha no tratamento das chamadas de descida no térreo. A conclusão funcional depende da PO completa, das correções encaminhadas ao escalonador e de uma nova rodada dos 12 cenários.

## Notas de integração para atualizar antes da diagramação

- **Integrante 1:** entregar a PO e o testbench unitário. Reexecutar primeiro C02, C03 e C04. Os casos C05 a C09 e C11 usam essa movimentação para preparar suas condições iniciais.
- **Integrante 3, C05 e C06:** o escalonador atual usa `elev_serviced_dir` para escolher a pendência a apagar. No atendimento parado o sentido reportado pode ser `DIR_IDLE`. Uma cabine que desce ao andar 12 para atender uma chamada 12↑ pode reportar `DIR_DOWN`, sentido de deslocamento. Em um ensaio diagnóstico com uma PO temporária, ambos os casos abriram a porta na cabine esperada e falharam na baixa da pendência. A rodada principal e suas figuras usam a PO do repositório.
- **Integrante 3, C10:** reproduzir com `python sim/run.py test --scenario 10`. O registro de chamadas verifica a faixa do andar e usa o sentido para escolher o vetor, admitindo 0↓. A leitura do mesmo trecho também indica que 32↑ pode ser registrado. Reexecutar o cenário após a correção para confirmar as duas restrições e as viagens aos extremos.
- **Revisão de VHDL:** os tipos de andar e os contadores críticos já escritos têm faixas explícitas. A PC local emite comandos à PO. A PC local usa reset síncrono e o escalonador usa reset assíncrono, ambos ativos em nível alto. A sequência de reset comum passou no C01. Confirmar com o grupo a convenção final e repetir a revisão de controle, faixa e drivers quando a PO chegar.
- **Na versão final do artigo:** atualizar a tabela e a discussão com a rodada aprovada, gerar as capturas de C02, C06 e C08 e revisar as numerações das figuras e tabelas após juntar as seções dos colegas.
