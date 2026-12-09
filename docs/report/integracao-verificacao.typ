= Integração do sistema

O módulo *building_controller* instancia três controladores locais, identificados como E0, E1 e E2, e um escalonador global. O identificador da cabine direciona o pulso de pedido local ao controlador correspondente. Nas chamadas externas, o escalonador registra o par (andar, sentido) e envia a atribuição à cabine selecionada. Cada controlador fornece posição, sentido de deslocamento e estado operacional. Na abertura da porta, também devolve a confirmação de atendimento e o andar atendido. A @fig:integracao mostra esses fluxos.

#figure(
  image("../diagrams/building_controller.svg", width: 100%, alt: "Escalonador, seleção da cabine e três controladores locais com realimentação"),
  caption: [Integração do escalonador e dos controladores locais. As linhas contínuas representam pedidos e atribuições. As tracejadas representam o retorno de posição, direção, estado e atendimento.],
) <fig:integracao>

#figure(
  table(
    columns: (0.8fr, 1.5fr),
    inset: (x: 3pt, y: 3pt),
    align: left,
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },
    table.header[Fluxo][Sinais principais],
    [Pedido de cabine], [`local_req_elev`, `local_req_floor`, `local_req_valid`],
    [Chamada externa], [`ext_call_floor`, `ext_call_dir`, `ext_call_valid`],
    [Atribuição], [`assign_valid`, `assign_floor`, `assign_dir`],
    [Retorno da cabine], [`elev_floor`, `elev_dir`, `elev_state`, `elev_service_done`, `elev_serviced_flr`, `elev_serviced_dir`],
    [Estado global], [`done`, `invalid_floor_err`],
  ),
  caption: [Interfaces do sistema e sinais de integração.],
) <tab:interfaces>

A @tab:interfaces lista os sinais de integração. O sinal `done` indica que o escalonador encerrou o tratamento das chamadas externas. O estado das cabines e seus atendimentos locais são verificados separadamente.

= Estratégia de verificação

O testbench integrado gera um clock com período de 10 ns. Cada cenário parte de um reset independente, ativo por três ciclos. As cabines são posicionadas por solicitações locais. As asserções verificam os limites do prédio, o deslocamento a cada ciclo, a sequência de abertura e fechamento das portas e a ordem dos atendimentos.

Para as chamadas externas, um monitor acompanha a pendência, a atribuição e a confirmação para cada par (andar, sentido). O teste verifica se a chamada permanece registrada até a abertura da porta pela cabine designada e se houve uma única atribuição. O monitor lê os sinais internos por referências hierárquicas VHDL-2008. Cada espera tem limite de ciclos e cada cenário é executado separadamente, com log e forma de onda próprios.

A versão testada foi analisada e elaborada com GHDL 6.1.0, em VHDL-2008 @ghdl. O script cria uma biblioteca de trabalho nova por execução e registra a versão do simulador e os resumos SHA-256 das fontes. A @tab:cobertura apresenta os critérios e os resultados da rodada de 9 de dezembro de 2026, com a Parte Operativa (PO) incorporada da branch `main`.

#figure(
  table(
    columns: (auto, 1.60fr, 2.3fr, 1.45fr),
    align: (center, left, left, left),
    inset: (x: 4pt, y: 3pt),
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },
    table.header[Caso][Estímulo][Critério de aprovação][Resultado],
    [1], [Reset e ativação], [Três cabines ociosas no térreo, sem chamadas nem atribuições.], [Aprovado],
    [2], [E0 solicita 10], [Percorrer um andar por ciclo, abrir em 10 e retornar ao repouso.], [Aprovado],
    [3], [E0 solicita 5, 12 e 20], [Atender na ordem 5, 12 e 20 sem recuar durante a subida.], [Aprovado],
    [4], [E1 recebe 22 e 8 durante a subida], [Atender 22 antes de inverter para 8.], [Aprovado],
    [5], [Chamada 7↑ com E0 parado em 7], [E0 abre sem deslocamento e a chamada é baixada.], [Falha na baixa de 7↑],
    [6], [Cabines em 2, 15 e 28. Chamada 12↑], [E1 é o único a receber a chamada e abre em 12.], [Falha na baixa de 12↑],
    [7], [E0 sobe, E1 desce. Chamada 9↑], [E0 recebe a chamada e abre em 9.], [Falha na baixa de 9↑],
    [8], [Chamadas 3↑, 11↓, 19↑ e 27↓], [Operar em paralelo, atribuir uma só vez e baixar após o atendimento.], [Falha na baixa de 3↑],
    [9], [E0 em 8 e E1 em 12. Chamada 10↑], [Selecionar E0 no empate.], [Aprovado],
    [10], [Códigos 33–63, 0↓, 32↑ e viagens aos extremos], [Ignorar entradas proibidas e respeitar os limites de movimento.], [0↓ ficou pendente],
    [11], [Pedidos de cabine e de andar durante o movimento], [Preservar os pedidos anteriores e atender os novos sem sobrescrita.], [Aprovado],
    [12], [Chamada 30↓ junto a pedidos entre 2 e 8], [Atender 30 enquanto chegam chamadas próximas.], [Falha na baixa de 6↑],
  ),
  caption: [Cobertura funcional dos 12 cenários obrigatórios na rodada com a Parte Operativa integrada.],
  placement: top,
  scope: "parent",
) <tab:cobertura>

= Resultados preliminares e discussão

Os três testbenches unitários passaram. Na integração, seis dos doze cenários passaram. Os casos aprovados confirmaram a inicialização, os pedidos internos simples e múltiplos, a inversão de sentido, o desempate e a entrada de novos pedidos durante o movimento. No C02, E0 recebe o pedido, sobe até o andar 10 e abre a porta (@fig:local).

Nos cenários 5, 6, 7, 8 e 12, a cabine designada abriu a porta e a chamada permaneceu pendente. No C06, E1 recebe 12↑ e desce do andar 15 até o 12. A confirmação informa `DIR_DOWN` e o bit de subida continua ativo (@fig:proximidade). No C05, a parada ocorre sem deslocamento e a confirmação pode informar `DIR_IDLE`. O escalonador usa o sentido reportado na confirmação para selecionar o vetor de pendências. Convém verificar se a baixa deve usar a atribuição registrada, que identifica o sentido original da chamada.

No C08, a primeira chamada do lote, 3↑, é atribuída a E0 e permanece pendente após a abertura. O início da operação paralela pode ser observado pelas atribuições a E0, E1 e E2 e pela evolução dos andares (@fig:concorrencia). No C10, o escalonador registrou uma chamada 0↓. A asserção encerrou a rodada em 976 ns (@fig:limite).

#let onda(arquivo, descricao, legenda) = figure(
  image("figuras/" + arquivo, width: 100%, alt: descricao),
  caption: legenda,
  placement: top,
  scope: "parent",
)

#onda("C02.png", "E0 sobe até o andar 10 e confirma a abertura", [Atendimento local no cenário 2. O clock e os sinais de controle e status acompanham a subida e a abertura da porta em 10.]) <fig:local>
#onda("C06.png", "E1 atende 12 em descida e a pendência de subida permanece", [Proximidade no cenário 6. E1 atende no andar 12, com confirmação de descida e pendência de subida.]) <fig:proximidade>
#onda("C08.png", "Atribuições e posições das três cabines durante a rajada de chamadas", [Concorrência no cenário 8. As três linhas de posição correspondem a E0, E1 e E2 de cima para baixo.]) <fig:concorrencia>
#onda("C10.png", "Chamada de descida no térreo registrada como pendente", [Diagnóstico do cenário 10. A chamada 0↓ aparece no vetor de pendências. A simulação foi estendida apenas para exibir a transição após a asserção.]) <fig:limite>
#onda("C12.png", "E0 atende o andar 6 e o bit de subida correspondente continua ativo", [Diagnóstico do cenário 12. A asserção encerra a rodada em 636 ns por falha na baixa de 6↑.]) <fig:espera>

= Limitações

As falhas de baixa interrompem a validação de partes dos cenários de concorrência e espera. No cenário 12, a execução parou durante o atendimento de 6↑ (@fig:espera), antes de permitir avaliar o tempo de espera de 30↓. Uma garantia geral de ausência de _starvation_ exige uma análise da política de escalonamento.

= Conclusão preliminar

Com a PO integrada, seis cenários passaram e os três testes unitários foram aprovados. As falhas restantes identificam duas verificações para a próxima rodada: baixar a chamada original após a confirmação da cabine designada e rejeitar chamadas externas em sentidos proibidos nas extremidades do prédio.
