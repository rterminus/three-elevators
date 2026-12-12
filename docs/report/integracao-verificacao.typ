= Estratégia de verificação

A verificação funcional foi realizada com o GHDL 6.1.0 (_backend_ `mcode`), utilizando VHDL-2008 @ghdl e um relógio de período de 10 ns. A metodologia combina testbenches unitários da PO, do controlador local e do escalonador global com os 12 cenários integrados obrigatórios. Cada cenário integrado inicia com reset independente, ativo por três ciclos, e utiliza asserções para verificar deslocamento, limites de andar, temporização das portas e ordem dos atendimentos.

Um monitor acompanha o registro, a atribuição e a baixa das chamadas externas, utilizando referências hierárquicas VHDL-2008 para verificar a propriedade das solicitações e detectar perdas ou duplicações indevidas. Os cenários são executados individualmente, com limites de espera, logs e formas de onda próprios. Para garantir a reprodutibilidade, os scripts criam bibliotecas de trabalho independentes e registram a versão do simulador e os resumos SHA-256 das fontes. Complementarmente, foi realizada a síntese lógica das cinco entidades. A @tab:cobertura apresenta os resultados da rodada de 11 de dezembro de 2026.

#figure(
  table(
    columns: (auto, 1fr, auto),
    align: (center, left, center),
    inset: (x: 4pt, y: 2.5pt),
    stroke: (x, y) => if y <= 1 { (top: 0.5pt) },
    fill: (x, y) => if y > 0 and calc.rem(y, 2) == 0 { rgb("#efefef") },

    table.header[Caso][Requisito e critério de aprovação][Resultado],

    [1],
    [Inicialização: três cabines ociosas no térreo, sem solicitações pendentes.],
    [Aprovado],

    [2],
    [Solicitação local: deslocamento de E0 até o andar 10, abertura da porta e retorno ao repouso.],
    [Aprovado],

    [3],
    [Múltiplos destinos: atendimento dos andares 5, 12 e 20 em ordem ascendente.],
    [Aprovado],

    [4],
    [Inversão de direção: atendimento do andar 22 antes do andar 8.],
    [Aprovado],

    [5],
    [Atendimento no mesmo andar: abertura da porta de E0 no andar 7, sem deslocamento, e baixa da chamada.],
    [Aprovado],

    [6],
    [Proximidade: seleção de E1 para a chamada de subida no andar 12.],
    [Aprovado],

    [7],
    [Compatibilidade de direção: seleção de E0 para a chamada de subida no andar 9.],
    [Aprovado],

    [8],
    [Concorrência e manutenção: atribuições únicas, operação paralela, reatribuição e atendimento sem perdas ou duplicações.],
    [Aprovado],

    [9],
    [Desempate: seleção de E0 entre cabines equidistantes.],
    [Aprovado],

    [10],
    [Limites de andar: rejeição dos códigos 33–63 e das chamadas 0↓ e 32↑, sem movimento fora da faixa válida.],
    [Aprovado],

    [11],
    [Inserção dinâmica: registro de novos pedidos durante o movimento, preservando os anteriores.],
    [Aprovado],

    [12],
    [Mitigação de starvation: atendimento da chamada distante no andar 30 sob entrada repetida de chamadas próximas.],
    [Aprovado],
  ),
  caption: [Cobertura funcional e resultados dos 12 cenários obrigatórios.],
  placement: top,
  scope: "parent",
) <tab:cobertura>

= Resultados e discussão

Os três testbenches unitários e os 12 cenários integrados foram aprovados, conforme a @tab:cobertura. Os resultados confirmam a operação independente das cabines, a preservação das solicitações pendentes e a coerência entre as políticas de controle local e escalonamento global. Os testes dirigidos complementares também confirmaram a hierarquia obrigatória de seleção das cabines.

No C08, a execução foi concluída em 3317 ns, verificando a concorrência, a exclusividade das atribuições e a reatribuição de chamadas durante a manutenção, sem atendimentos duplicados após o retorno da cabine ao serviço. O C10, concluído em 1887 ns, confirmou o tratamento de códigos de andar inválidos e de chamadas em sentidos proibidos nas extremidades do edifício.

No C12, concluído em 1817 ns, a chamada distante foi atendida após 90 ciclos de relógio, com baixa da pendência no ciclo seguinte. Esse resultado evidencia o atendimento sob condições de concorrência, sem estabelecer uma garantia formal de ausência de starvation. A síntese lógica das cinco entidades complementou a verificação funcional, demonstrando a viabilidade de síntese da arquitetura proposta no fluxo utilizado.

#let onda(arquivo, titulo, legenda) = figure(
  image("figuras/" + arquivo, width: 100%),
  caption: [*#titulo.* #legenda],
  placement: top,
  scope: "parent",
)

#onda(
  "C8.svg",
  "Concorrência e reatribuição durante manutenção",
  [No cenário C08, os recortes mostram a exclusividade das atribuições, a operação paralela de cabines e a reatribuição da chamada `12↑` após a entrada de $E_0$ em manutenção. A posse é transferida para $E_1$, que conclui o atendimento sem duplicação.]
) <fig:concorrencia>

#onda(
  "C10.svg",
  "Rejeição de chamadas externas inválidas",
  [No cenário C10, os recortes ilustram a rejeição de códigos de andar inválidos e de chamadas em sentidos proibidos nas extremidades do edifício. O sinal de erro externo é ativado e os vetores de pendência permanecem zerados.]
) <fig:limite>

#onda(
  "C12.svg",
  "Atendimento e baixa da chamada distante",
  [No cenário C12, a chamada `30↓` é registrada aos 45 ns, confirmada por `service_done` aos 945 ns e removida da pendência aos 955 ns. O resultado evidencia o atendimento da chamada distante sob concorrência de novas solicitações.]
) <fig:espera>

As formas de onda da integração evidenciam propriedades complementares do sistema completo. A @fig:concorrencia mostra a exclusividade dos despachos e a reatribuição correta de uma chamada durante a manutenção, sem atendimento duplicado após o retorno da cabine original. A @fig:limite confirma que chamadas externas inválidas são rejeitadas sem criação de pendências. Por fim, a @fig:espera mostra que a chamada distante do cenário C12 permanece registrada até seu atendimento, sendo confirmada após 900 ns e removida da pendência no ciclo seguinte.

= Limitações

A arquitetura utiliza um modelo simplificado de movimentação e temporização das portas, sem representar características físicas das cabines. As interfaces recebem solicitações de forma serializada, e a política global não considera a carga de pedidos atribuídos nem classes especiais de atendimento. Chamadas de sentidos opostos atribuídas à mesma cabine no mesmo andar são baixadas conjuntamente, podendo exigir novo acionamento caso a cabine prossiga no sentido contrário ao desejado.

Embora o envelhecimento reduza o risco de _starvation_, não foi estabelecido um limite formal para o tempo de espera. A validação restringiu-se à simulação funcional e à síntese lógica, sem implementação física em FPGA ou avaliação de desempenho e utilização de recursos em um dispositivo específico.

= Conclusão

O controlador de três elevadores desenvolvido em VHDL atendeu aos requisitos funcionais avaliados, empregando uma arquitetura modular baseada na separação entre Parte Operativa e Parte de Controle. A política hierárquica de escalonamento, associada ao mecanismo de envelhecimento, permitiu distribuir as chamadas externas segundo os critérios de seleção estabelecidos no enunciado. A aprovação dos três testbenches unitários, dos 12 cenários integrados e da síntese lógica das cinco entidades demonstra a consistência da solução no ambiente de verificação adotado.

A parametrização por tipos e constantes compartilhados favorece a manutenção e a expansão da arquitetura. Como trabalhos futuros, destacam-se a implementação física em FPGA, a avaliação do desempenho sob diferentes condições de tráfego e a análise formal das garantias de atendimento.
