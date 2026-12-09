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

A versão testada foi analisada e elaborada com GHDL 6.1.0, em VHDL-2008 @ghdl. O script cria uma biblioteca de trabalho nova por execução e registra a versão do simulador e os resumos SHA-256 das fontes. A @tab:cobertura apresenta os critérios e os resultados da primeira rodada integrada.

#figure(
  table(
    columns: (auto, 1.60fr, 2.3fr, 1.45fr),
    align: (center, left, left, left),
    inset: (x: 4pt, y: 3pt),
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },
    table.header[Caso][Estímulo][Critério de aprovação][Resultado inicial],
    [1], [Reset e ativação], [Três cabines ociosas no térreo, sem chamadas nem atribuições.], [Aprovado],
    [2], [E0 solicita 10], [Percorrer um andar por ciclo, abrir em 10 e retornar ao repouso.], [E0 ficou no térreo],
    [3], [E0 solicita 5, 12 e 20], [Atender na ordem 5, 12 e 20 sem recuar durante a subida.], [E0 ficou no térreo],
    [4], [E1 recebe 22 e 8 durante a subida], [Atender 22 antes de inverter para 8.], [Preparação interrompida],
    [5], [Chamada 7↑ com E0 parado em 7], [E0 abre sem deslocamento e a chamada é baixada.], [Preparação interrompida],
    [6], [Cabines em 2, 15 e 28. Chamada 12↑], [E1 é o único a receber a chamada e abre em 12.], [Preparação interrompida],
    [7], [E0 sobe, E1 desce. Chamada 9↑], [E0 recebe a chamada e abre em 9.], [Preparação interrompida],
    [8], [Chamadas 3↑, 11↓, 19↑ e 27↓], [Operar em paralelo, atribuir uma só vez e baixar após o atendimento.], [Preparação interrompida],
    [9], [E0 em 8 e E1 em 12. Chamada 10↑], [Selecionar E0 no empate.], [Preparação interrompida],
    [10], [Códigos 33–63, 0↓, 32↑ e viagens aos extremos], [Ignorar entradas proibidas e respeitar os limites de movimento.], [0↓ ficou pendente],
    [11], [Pedidos de cabine e de andar durante o movimento], [Preservar os pedidos anteriores e atender os novos sem sobrescrita.], [Preparação interrompida],
    [12], [Chamada 30↓ junto a pedidos entre 2 e 8], [Atender 30 enquanto chegam chamadas próximas.], [Atribuída, aguardou até o limite do teste],
  ),
  caption: [Cobertura funcional dos 12 cenários obrigatórios. A preparação foi interrompida quando uma cabine deixou de atingir a condição inicial do cenário.],
  placement: top,
  scope: "parent",
) <tab:cobertura>

= Resultados preliminares e discussão

Na rodada integrada, o cenário de inicialização passou e a elaboração do sistema foi concluída. Nos testes unitários, o escalonador passou com confirmações de atendimento geradas pelo testbench. O controlador local ficou no térreo ao receber o pedido de movimento. O arquivo de teste da Parte Operativa (PO) estava vazio. A PO provisória manteve as saídas fixas, o que explica por que a maioria dos cenários parou durante a movimentação ou na preparação das condições iniciais.

A @fig:local mostra que o pedido local para o andar 10 chegou a E0. O status de pedido acima permaneceu inativo e a PC deixou o comando de subida em zero.

O cenário 10 registrou indevidamente uma chamada de descida no térreo. A asserção encerrou essa simulação em 976 ns, quando a pendência proibida foi identificada (@fig:limite). No cenário 12, a chamada distante foi atribuída a E0 em 406 ns. O monitor aguardou a abertura até o limite do teste (@fig:espera).

#let onda(arquivo, descricao, legenda) = figure(
  image("figuras/" + arquivo, width: 100%, alt: descricao),
  caption: legenda,
  placement: top,
  scope: "parent",
)

#onda("C02.png", "Pedido para o andar 10 sem comando de subida", [Diagnóstico do cenário 2. O pulso chega a E0 e o andar da cabine permanece em 0.]) <fig:local>
#onda("C10.png", "Chamada de descida no térreo registrada como pendente", [Diagnóstico do cenário 10. A chamada 0↓ aparece no vetor de pendências. A simulação foi estendida apenas para exibir a transição após a asserção.]) <fig:limite>
#onda("C12.png", "Atribuição da chamada do andar 30 a E0 sem confirmação observada", [Diagnóstico do cenário 12. A chamada distante foi atribuída a E0. A janela mostra o período inicial da simulação.]) <fig:espera>

= Limitações

A rodada disponível verifica a elaboração, a inicialização e parte do fluxo de registro e atribuição de chamadas. A PO definitiva é necessária para avaliar o movimento, as portas e a baixa das chamadas no sistema completo. O cenário 12 mede o tempo de espera sob uma sequência específica de estímulos. Uma garantia geral de ausência de _starvation_ exige uma análise da política de escalonamento.

// Depois da integração dos módulos definitivos, incluir formas de onda de
// atendimento local (C02), atendimento externo até a baixa (C06) e concorrência (C08).

= Conclusão preliminar

O testbench integrado estabeleceu critérios reproduzíveis para os 12 cenários. A primeira rodada confirmou o reset e revelou uma irregularidade no registro de chamadas na fronteira inferior. A conclusão funcional será atualizada após a integração dos módulos definitivos e a repetição da suíte.
