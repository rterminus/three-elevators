# Controlador de três elevadores em VHDL

**Trabalho Prático 2 — Circuitos Lógicos**

Universidade Federal do Rio Grande do Norte (UFRN)  
Instituto Metrópole Digital (IMD) — 2026

## Integrantes

| Nome | Matrícula |
|---|---|
| Acírio Gabriel Ferreira Barbosa | 20250028642 |
| Luiz Renan da Silva Pontes | 20250031601 |
| Pedro Lúcio de Azevedo | 20250036831 |
| Ramon Cândido Jales de Barros | 20230005909 |

## Sobre o projeto

O projeto implementa, em VHDL, um sistema digital de controle para três elevadores independentes em um edifício de 33 andares, numerados de 0 a 32.

Cada cabine recebe solicitações internas de destino, enquanto um escalonador global distribui as chamadas externas de subida e descida entre os elevadores disponíveis.

A implementação utiliza uma arquitetura modular baseada na separação entre Parte Operativa (PO) e Parte de Controle (PC).

### Funcionalidades

- Registro de múltiplas solicitações locais e externas.
- Movimentação independente das três cabines.
- Controle dos estados e da temporização das portas.
- Política local de movimento baseada em varredura (SCAN).
- Escalonamento global por prioridade e distância.
- Desempate determinístico pelo menor índice da cabine.
- Envelhecimento de chamadas para mitigar *starvation*.
- Tratamento de manutenção e reatribuição de chamadas.
- Validação dos códigos de andar e dos limites do edifício.

## Organização do projeto

| Diretório ou arquivo | Conteúdo |
|---|---|
| `src/` | Módulos VHDL do sistema. |
| `tb/` | Testbenches unitários e integrado. |
| `sim/run.py` | Compilação e execução automatizada dos testes. |
| `sim/scripts_de_simulacao.txt` | Comandos detalhados de simulação e síntese. |
| `sim/logs/` | Resultados das execuções. |
| `sim/waveforms/` | Formas de onda em GHW e VCD. |
| `sim/scripts/` | Ferramentas auxiliares de geração de figuras, disponíveis no repositório de desenvolvimento. |
| `docs/` | Documentação técnica do projeto. |

## Arquitetura

| Módulo | Responsabilidade |
|---|---|
| `elevator_pkg.vhd` | Tipos, constantes e funções compartilhados. |
| `elevator_datapath.vhd` | Registradores, circuitos operadores, solicitações e temporização da porta. |
| `elevator_control_unit.vhd` | Máquina de estados responsável pelo movimento e atendimento da cabine. |
| `elevator_controller.vhd` | Integração entre PO e PC e confirmação dos atendimentos. |
| `global_scheduler.vhd` | Registro, seleção, atribuição e baixa das chamadas externas. |
| `building_controller.vhd` | Integração dos três controladores locais e do escalonador global. |

### Política de movimento local

Cada elevador mantém o sentido de deslocamento enquanto houver solicitações à frente. Na ausência desses pedidos, pode inverter o sentido ou retornar ao estado de repouso.

### Política de escalonamento global

A seleção de cabines segue três níveis de prioridade:

1. Cabine parada no andar solicitado.
2. Cabine em movimento compatível com a chamada.
3. Demais cabines disponíveis.

A função de custo é definida por:

**C = 33p + d**

Em que `p` representa o nível de prioridade (0, 1 ou 2) e `d` representa a distância entre a cabine e o andar solicitado.

Em caso de empate, é escolhida a cabine de menor índice. Cabines em manutenção são excluídas da seleção.

Chamadas não atribuídas acumulam idade, permitindo priorizar solicitações antigas. Esse mecanismo reduz o risco de *starvation*, sem estabelecer uma garantia formal de tempo máximo de espera.

## Requisitos de software

| Ferramenta | Versão ou finalidade |
|---|---|
| GHDL | 6.1.0, backend mcode |
| VHDL | Padrão VHDL-2008 |
| Python | 3.10 ou posterior |
| GTKWave | Visualização das formas de onda (opcional) |

## Compilação e execução

Na raiz do projeto, execute:

```sh
ghdl --version
```

Para analisar e elaborar o projeto:

```sh
python3 sim/run.py analyze
```

Para executar os testbenches unitários:

```sh
python3 sim/run.py test-unit
```

Para executar os 12 cenários integrados:

```sh
python3 sim/run.py test
```

Para executar um cenário específico, como o C10:

```sh
python3 sim/run.py test --scenario 10
```

O runner utiliza bibliotecas de trabalho temporárias e limpas.

Caso o GHDL não esteja disponível no `PATH`, indique o executável pela opção `--ghdl` ou pela variável de ambiente `GHDL`.

No Windows, utilize `python` caso o comando `python3` não esteja disponível.

As instruções complementares, incluindo os comandos de síntese lógica, estão disponíveis em [sim/scripts_de_simulacao.txt](sim/scripts_de_simulacao.txt).

## Reset e habilitação

### Reset

O sinal `reset` é ativo em nível alto.

A PO e a PC locais utilizam reset síncrono, enquanto o escalonador utiliza reset assíncrono.

Para assegurar a reinicialização coerente do sistema, mantenha `reset = '1'` durante pelo menos uma borda de subida de `clk`, com a entrada estável ao redor dessa borda.

Pulsos inteiramente entre bordas podem reinicializar o escalonador sem reinicializar os controladores locais.

### Start

O sinal `start` funciona como uma habilitação por nível.

- Com `start = '1'`, o sistema processa normalmente as solicitações, respeitando as condições de reset e manutenção.
- Com `start = '0'`, o controle local inibe comandos e confirmações, levando as cabines disponíveis ao estado `ST_IDLE` na próxima borda de subida.
- Os pedidos registrados são preservados e novas solicitações válidas podem ser registradas.
- Uma rodada de despacho global já iniciada pode ser concluída mesmo após a desativação de `start`.

Ao reabilitar `start`, o sistema retoma o processamento das solicitações pendentes.

## Verificação funcional

O projeto utiliza testbenches com verificações automáticas por meio de instruções `assert`.

### Testbenches unitários

| Testbench | Resultado |
|---|---|
| `tb_elevator_datapath.vhd` | Aprovado |
| `tb_elevator_controller.vhd` | Aprovado |
| `tb_global_scheduler.vhd` | Aprovado |

### Cenários integrados

Os cenários são executados pelo `tb_building_controller.vhd`.

| Cenário | Funcionalidade verificada | Resultado |
|---|---|---|
| C01 | Reset e inicialização | Aprovado |
| C02 | Solicitação local simples | Aprovado |
| C03 | Múltiplas solicitações locais | Aprovado |
| C04 | Mudança de direção | Aprovado |
| C05 | Atendimento no mesmo andar | Aprovado |
| C06 | Escolha por proximidade | Aprovado |
| C07 | Escolha por direção compatível | Aprovado |
| C08 | Concorrência, manutenção e reatribuição | Aprovado |
| C09 | Desempate entre elevadores | Aprovado |
| C10 | Limites de andar e entradas inválidas | Aprovado |
| C11 | Inserção de pedidos durante a operação | Aprovado |
| C12 | Atendimento de chamada distante sob concorrência | Aprovado |

### Resumo dos resultados

| Verificação | Resultado |
|---|---:|
| Testbenches unitários | 3/3 |
| Cenários integrados | 12/12 |
| Casos dirigidos da política hierárquica | 14/14 |
| Verificações adicionais dos estados de porta | 6/6 |
| Síntese lógica das entidades | 5/5 |

A síntese foi realizada com `ghdl --synth`. Não foi realizada implementação física em FPGA.

## Logs e formas de onda

Cada execução gera um diretório identificado em:

- `sim/logs/`
- `sim/waveforms/`

O arquivo `resultado.md` de cada rodada apresenta o resumo dos testes e indica a localização das evidências experimentais.

Os arquivos `.ghw` e `.vcd` podem ser abertos no GTKWave para análise dos sinais.

No pacote de entrega, `sim/imagens_de_forma_de_onda/` reúne as capturas selecionadas para a documentação do sistema.

As ferramentas auxiliares de geração de figuras estão documentadas em `sim/scripts/README.md` no repositório de desenvolvimento. Elas não são necessárias para executar os testbenches.

## Limitações

- O movimento das cabines e a temporização das portas utilizam modelos simplificados.
- As interfaces recebem solicitações de forma serializada.
- O escalonador não considera a quantidade de pedidos atribuídos a cada cabine nem prioridades especiais de atendimento.
- Chamadas de sentidos opostos atribuídas à mesma cabine no mesmo andar podem ser baixadas conjuntamente.
- O mecanismo de envelhecimento não estabelece uma garantia formal de ausência de *starvation*.
- A validação restringe-se à simulação funcional e à síntese lógica, sem avaliação física em FPGA.

## Relatório técnico

O relatório apresenta a arquitetura, os diagramas, as interfaces, os algoritmos, os resultados experimentais e a discussão das limitações da implementação.

- Fontes Typst: `docs/report/`, no repositório de desenvolvimento.
- Relatório em PDF: `docs/relatorio.pdf`, no pacote de entrega.