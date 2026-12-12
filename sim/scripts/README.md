# Auxiliares de formas de onda

O runner oficial continua em [sim/run.py](../run.py). Ele produz GHW e VCD em
`sim/waveforms/<execução>/`. Execute os exemplos a partir da raiz do repositório
e escolha a onda da rodada apropriada. As janelas e os sinais predefinidos
devem corresponder à bancada e à versão usadas para gerar a onda.

| Script ativo | Entrada | Saídas | Dependências |
|---|---|---|---|
| `generate_waveforms.py` | VCD de `tb_elevator_datapath` | SVG, prévias PNG e configurações GTKWave dos quatro recortes da PO | Python 3, Cairo, librsvg e GObject |
| `generate_local_controller_waveform.py` | GHW de `tb_elevator_controller` | SVG com texto em curvas e PNG do atendimento local | Python 3, Matplotlib e `ghwdump` no PATH |
| `capture.py` | VCD de `tb_building_controller` | PNG de diagnóstico para C02, C06, C08, C10 ou C12 | Python 3 e Pillow |

No Linux, o gerador da PO carrega Cairo, librsvg e GObject via `ctypes`.
Em Debian e Ubuntu, use `libcairo2`, `librsvg2-2` e `libglib2.0-0` ou
`libglib2.0-0t64`, conforme a distribuição. As fontes DejaVu Sans e DejaVu
Sans Mono preservam a tipografia das capturas da PO. O GTKWave é opcional
para abrir os arquivos `.gtkw`.

## Exemplos de execução

Os exemplos usam ondas existentes e gravam os recortes em uma pasta separada.

```sh
saida=$(mktemp -d)

python3 sim/scripts/generate_waveforms.py \
    --vcd sim/waveforms/20261211-201953-666461/tb_elevator_datapath.vcd \
    --output-dir "$saida/po"

python3 sim/scripts/generate_local_controller_waveform.py \
    --ghw sim/waveforms/20261211-201953-666461/tb_elevator_controller.ghw \
    --output "$saida/controlador_local_c02"

python3 sim/scripts/capture.py sim/waveforms/20261211-201953-902483/C10.vcd \
    --scenario 10 --output "$saida/C10.png"
```

Para abrir um recorte da PO, passe a onda e a configuração correspondentes:

```sh
gtkwave sim/waveforms/20261211-201953-666461/tb_elevator_datapath.vcd \
    "$saida/po/temporizador_da_porta.gtkw"
```

Use `--help` para consultar as opções de tempo, escopo e saída. O gerador da
PO resolve `--vcd` e `--output-dir` relativos à raiz do repositório. O gerador
do controlador local e `capture.py` resolvem os argumentos relativos ao
diretório de execução. Sem `--output`, `capture.py` grava em
`sim/imagens_de_forma_de_onda/<execução>/`. Prefira destinos separados para
preservar as capturas anteriores.

## Legados

- `legados/generate_scheduler_waveforms.py` lê VCD da bancada **unitária**
  `tb_global_scheduler` e gera SVG e PNG com Cairo, librsvg e GObject.
  As janelas e anotações são de uma versão antiga da bancada e podem
  divergir da seleção atual. Use apenas com a onda histórica correspondente.
  Os nomes dos recortes que citam cenários não identificam a bancada integrada.
- `legados/exportar_capturas.py` e `legados/gtk_export.tcl` reproduzem
  capturas raster integradas de C02, C06, C08, C10 e C12. O Python carrega
  o Tcl vizinho no GTKWave 3 com suporte a Tcl, converte o PostScript com
  Ghostscript e recorta o PNG com Pillow. O Tcl é chamado pelo Python.
- Os legados não reproduzem `onda_escalonador.svg` nem os SVGs integrados
  `onda_integracao_c08.svg`, `onda_integracao_c10.svg` e
  `onda_integracao_c12.svg`.

Para reproduzir uma captura GTKWave com uma onda de acervo compatível:

```sh
python3 sim/scripts/legados/exportar_capturas.py caminho/da/onda/C02.ghw \
    --scenario 2 --from-ns 30 --to-ns 265 --output "$saida/C02-gtkwave.png"
```

Para reproduzir o conjunto histórico do escalonador, passe o VCD da rodada
correspondente. O script verifica a presença dos sinais e a duração da onda.
A correspondência entre as anotações fixas e os eventos deve ser conferida.

```sh
python3 sim/scripts/legados/generate_scheduler_waveforms.py \
    --vcd caminho/da/onda/tb_global_scheduler.vcd \
    --output-dir "$saida/escalonador-historico"
```
