"""Gera capturas da Parte Operativa a partir de um VCD do GHDL."""

import argparse
import os
import re
from bisect import bisect_right
from ctypes import (
    CDLL, POINTER, Structure, byref, c_char_p, c_double, c_int, c_size_t, c_void_p,
)
from html import escape
from math import ceil, log2
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_OUTPUT = "sim/waveforms"
DEFAULT_VCD = f"{DEFAULT_OUTPUT}/tb_elevator_datapath.vcd"
DUT_SCOPE = "tb_elevator_datapath.dut"
NS_PER_UNIT = {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1, "ps": 1e-3, "fs": 1e-6}
PNG_SCALE = 2

# Cada captura define nome, título, sinais e formatos, painéis do SVG e
# janela inicial do GTKWave. Os tempos da configuração estão em nanossegundos.
CAPTURES = [
    ('movimentacao_e_limites', 'Movimentação e limites da cabine',
     [('clk','bit'), ('cmd_inc_floor','bit'), ('cmd_dec_floor','bit'), ('current_floor','dec')],
     [(20,115,10,'A · Subida, retenção e bloqueio no térreo',105,'0 → 0'),
      (390,440,5,'B · Chegada e bloqueio no último andar',435,'32 → 32')],
     20,440,105),
    ('registro_remocao_e_concorrencia', 'Registro, remoção e concorrência de pedidos',
     [('clk','bit'), ('current_floor','dec'), ('local_req_valid','bit'), ('ext_assign_valid','bit'),
      ('cmd_clear_floor','bit'), ('r_local_req[32:0]','set'), ('r_ext_up_req[32:0]','set'),
      ('r_ext_down_req[32:0]','set'), ('has_req_here','bit')],
     [(1000,1068,10,'A · Pedidos coincidentes e limpeza seletiva',1035,'Limpa o andar 2'),
      (1090,1178,10,'B · Inclusão prevalece sobre limpeza na mesma borda',1105,'Mantém o pedido')],
     1000,1178,1035),
    ('codigos_de_andar_invalidos', 'Códigos de andar inválidos',
     [('clk','bit'), ('local_req_floor','dec'), ('local_req_valid','bit'), ('invalid_floor_err','bit'),
      ('cmd_clear_floor','bit'), ('current_floor','dec'), ('has_req_here','bit')],
     [(1518,1578,10,'A · Primeiros códigos inválidos da sequência',1525,'Erro registrado'),
      (2080,2148,10,'B · Últimos códigos e limpeza do pedido válido',2145,'Limpeza explícita')],
     1518,1578,1525),
    ('temporizador_da_porta', 'Temporizador da porta',
     [('clk','bit'), ('reset','bit'), ('cmd_door_cnt_en','bit'), ('cmd_door_cnt_rst','bit'),
      ('r_door_count','dec'), ('door_timer_done','bit')],
     [(2188,2378,10,'A · Habilitação, retenção, saturação e reinício',2345,'Reset prioritário')],
     2188,2378,2345),
]


def read_vcd(vcd_path, scope):
    """Obtém as transições do escopo selecionado, em nanossegundos."""
    header, separator, changes = vcd_path.read_text(encoding="utf-8").partition(
        "$enddefinitions"
    )
    timescale = re.search(r"\$timescale\s+(\d+)\s*(s|ms|us|ns|ps|fs)\s+\$end", header)
    if not separator or not timescale:
        raise ValueError(f"VCD sem cabeçalho ou unidade de tempo reconhecível: {vcd_path}")
    ns_per_unit = NS_PER_UNIT[timescale[2]]
    ns_per_tick = int(timescale[1]) * ns_per_unit
    signals, aliases, scopes = {}, {}, []
    for line in header.splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "$scope":
            scopes.append(parts[2])
        elif parts[0] == "$upscope":
            scopes.pop()
        elif parts[0] == "$var" and ".".join(scopes) == scope:
            code, name = parts[3:5]
            signals[name] = []
            aliases.setdefault(code, []).append(name)

    time = 0
    for line in changes.splitlines():
        line = line.strip()
        if not line or line.startswith("$"):
            continue
        if line.startswith("#"):
            ticks = int(line[1:])
            # Preserve as bordas inteiras mesmo quando a unidade é femtossegundo.
            time = round(ticks * ns_per_tick, 9)
            continue
        if line[0] in "bB":
            raw, code = line[1:].split()
        else:
            raw, code = line[0], line[1:]
        for name in aliases.get(code, ()):
            signals[name].append((time, raw))
    return signals, time, ns_per_unit


def write_gtkw(path, vcd_path, scope, rows, window, ns_per_unit):
    begin, end, marker = window
    zoom = -log2((end - begin) / ns_per_unit / 4)
    dumpfile = Path(os.path.relpath(vcd_path, REPO_ROOT)).as_posix()
    config = [
        "[*] GTKWave save file",
        f'[dumpfile] "{dumpfile}"',
        f"[timestart] {round(begin / ns_per_unit)}",
        "[size] 1640 850",
        "[pos] -1 -1",
        "[sst_width] 210",
        "[signals_width] 245",
        f"*{zoom:.6f} {round(marker / ns_per_unit)}" + " -1" * 26,
    ]
    for signal, kind in rows:
        flag = {"bit": "28", "dec": "24", "set": "22"}[kind]
        config.extend([f"@{flag}", f"+{{{signal}}} {scope}.{signal}"])
    path.write_text("\n".join(config) + "\n", encoding="utf-8")


def value_text(raw, kind):
    if not set(raw) <= {"0", "1"}:
        return raw if len(raw) == 1 else "—"
    value = int(raw, 2)
    if kind == "set":
        floors = [str(i) for i in range(value.bit_length()) if value & (1 << i)]
        return "{" + ", ".join(floors) + "}" if floors else "∅"
    return str(value)


def visible_changes(changes, begin, end):
    """Inclui o valor já vigente no início e as transições internas ao recorte."""
    start = bisect_right([time for time, _ in changes], begin)
    value = changes[start - 1][1] if start else "x"
    points = [(begin, value)]
    for time, value in changes[start:]:
        if time >= end:
            break
        if value != points[-1][1]:
            points.append((time, value))
    return points


def draw_capture(title, scope, rows, panels, signals):
    width, left, right, row_height = 1800, 295, 1748, 40
    panel_height = 115 + row_height * len(rows)
    height = 108 + len(panels) * panel_height + 29
    svg = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}">',
        f'<rect width="{width}" height="{height}" fill="#ffffff"/>',
    ]

    def text(x, y, label, size=16, color="#24344a", anchor="start", bold=False, mono=False):
        family = "DejaVu Sans Mono" if mono else "DejaVu Sans"
        weight = 700 if bold else 400
        svg.append(
            f'<text x="{x:.2f}" y="{y:.2f}" fill="{color}" font-family="{family}" '
            f'font-weight="{weight}" font-size="{size}" text-anchor="{anchor}">'
            f'{escape(str(label))}</text>'
        )

    def path(commands, color, stroke=2, fill="none", dash=""):
        svg.append(
            f'<path d="{commands}" stroke="{color}" stroke-width="{stroke}" '
            f'fill="{fill}" stroke-dasharray="{dash}" stroke-linejoin="round"/>'
        )

    text(36, 47, title, 34, bold=True)
    suffix = ""
    if any(kind == "set" for _, kind in rows):
        suffix = " · Vetores exibidos como conjuntos de andares"
    text(37, 78, scope + suffix, 17, "#506176")

    for index, (begin, end, grid, subtitle, marker, label) in enumerate(panels):
        top = 105 + index * panel_height
        plot_top = top + 65
        plot_end = plot_top + row_height * len(rows)

        def x_at(time):
            return left + (time - begin) * (right - left) / (end - begin)

        text(37, top + 28, subtitle, 23, bold=True)
        for i, (signal, _) in enumerate(rows):
            y = plot_top + i * row_height
            fill = ("#f5f8fb", "#ffffff")[i % 2]
            svg.append(
                f'<rect x="36" y="{y}" width="{right - 36}" '
                f'height="{row_height}" fill="{fill}"/>'
            )
            text(40, y + 26, signal, 17, mono=True)

        for time in range(ceil(begin / grid) * grid, end + 1, grid):
            path(f'M{x_at(time):.2f} {plot_top} V{plot_end}', "#d4dde7", 1)
            text(x_at(time), plot_end + 25, time, 15, anchor="middle")
        path(f'M{left} {plot_top} V{plot_end} H{right} V{plot_top}', "#b3c1cf", 1)
        path(f'M{x_at(marker):.2f} {plot_top - 7} V{plot_end}', "#a74414", 1.6, dash="5 4")
        if marker > (begin + end) / 2:
            text(x_at(marker) - 7, plot_top - 13, label, 16, "#a74414", "end", bold=True)
        else:
            text(x_at(marker) + 7, plot_top - 13, label, 16, "#a74414", bold=True)

        for i, (signal, kind) in enumerate(rows):
            y = plot_top + i * row_height
            points = visible_changes(signals[signal], begin, end)
            if kind == "bit":
                levels = {"1": y + 9, "0": y + 31}
                commands = f'M{left} {levels.get(points[0][1], y + 20)}'
                for time, value in points[1:]:
                    commands += f' H{x_at(time):.2f} V{levels.get(value, y + 20)}'
                path(commands + f' H{right}', "#0e5579", 2.4)
                continue

            for j, (start, raw) in enumerate(points):
                finish = points[j + 1][0] if j + 1 < len(points) else end
                x1, x2 = x_at(start), x_at(finish)
                inset = min(5, (x2 - x1) / 5)
                center = y + 20
                commands = (
                    f'M{x1:.2f} {center} L{x1 + inset:.2f} {y + 8} H{x2 - inset:.2f} '
                    f'L{x2:.2f} {center} L{x2 - inset:.2f} {y + 32} H{x1 + inset:.2f} Z'
                )
                path(commands, "#136559", 1.4, "#e3f3ee")
                label_text = value_text(raw, kind)
                if x2 - x1 > len(label_text) * 10 + 8:
                    text((x1 + x2) / 2, y + 25, label_text, 16, "#124d45", "middle", True, True)
        text(right, plot_end + 44, "Tempo (ns)", 16, anchor="end")

    svg.append("</svg>")
    return "\n".join(svg), width, height


class Rect(Structure):
    _fields_ = [(field, c_double) for field in ("x", "y", "width", "height")]


def bind(library, name, result, *args):
    function = getattr(library, name)
    function.restype = result
    function.argtypes = args
    return function


def png_renderer():
    """Carrega as bibliotecas do sistema uma vez e retorna o renderizador PNG."""
    cairo = CDLL("libcairo.so.2")
    rsvg = CDLL("librsvg-2.so.2")
    gobject = CDLL("libgobject-2.0.so.0")
    create_surface = bind(cairo, "cairo_image_surface_create", c_void_p, c_int, c_int, c_int)
    create_context = bind(cairo, "cairo_create", c_void_p, c_void_p)
    scale = bind(cairo, "cairo_scale", None, c_void_p, c_double, c_double)
    write_png = bind(cairo, "cairo_surface_write_to_png", c_int, c_void_p, c_char_p)
    destroy_context = bind(cairo, "cairo_destroy", None, c_void_p)
    destroy_surface = bind(cairo, "cairo_surface_destroy", None, c_void_p)
    new_svg = bind(rsvg, "rsvg_handle_new_from_data", c_void_p, c_char_p, c_size_t, c_void_p)
    render = bind(
        rsvg, "rsvg_handle_render_document", c_int, c_void_p, c_void_p, POINTER(Rect), c_void_p
    )
    unref = bind(gobject, "g_object_unref", None, c_void_p)

    def save_png(path, svg, width, height):
        data = svg.encode("utf-8")
        handle = new_svg(data, len(data), None)
        if not handle:
            raise ValueError(f"Falha ao interpretar o SVG de {path.name}")

        surface = create_surface(0, PNG_SCALE * width, PNG_SCALE * height)
        context = create_context(surface)
        try:
            scale(context, PNG_SCALE, PNG_SCALE)
            if not render(handle, context, byref(Rect(0, 0, width, height)), None):
                raise ValueError(f"Falha ao renderizar {path.name}")
            if write_png(surface, os.fsencode(path)) != 0:
                raise OSError(f"Falha ao gravar {path}")
        finally:
            destroy_context(context)
            destroy_surface(surface)
            unref(handle)

    return save_png


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vcd", type=Path, default=Path(DEFAULT_VCD), help="VCD de entrada")
    parser.add_argument(
        "--output-dir", type=Path, default=Path(DEFAULT_OUTPUT), help="diretório de saída"
    )
    args = parser.parse_args()
    vcd_path = REPO_ROOT / args.vcd
    output_dir = REPO_ROOT / args.output_dir
    images_dir = output_dir / "images"

    try:
        signals, last_time, ns_per_unit = read_vcd(vcd_path, DUT_SCOPE)
        required = {signal for _, _, rows, _, *_ in CAPTURES for signal, _ in rows}
        missing = sorted(signal for signal in required if not signals.get(signal))
        if missing:
            raise ValueError(f"Sinais ausentes em {DUT_SCOPE}: {', '.join(missing)}")
        if any(panel[1] > last_time for _, _, _, panels, *_ in CAPTURES for panel in panels):
            raise ValueError(f"VCD terminou em {last_time:g} ns antes do último recorte")

        save_png = png_renderer()
        images_dir.mkdir(parents=True, exist_ok=True)
        for name, title, rows, panels, begin, end, marker in CAPTURES:
            svg, width, height = draw_capture(title, DUT_SCOPE, rows, panels, signals)
            (images_dir / f"{name}.svg").write_text(svg + "\n", encoding="utf-8")
            save_png(images_dir / f"{name}.png", svg, width, height)
            write_gtkw(
                output_dir / f"{name}.gtkw", vcd_path, DUT_SCOPE,
                rows, (begin, end, marker), ns_per_unit,
            )
            print(f"Gerado: {name} (SVG, PNG, GTKW)")
    except (OSError, ValueError) as error:
        parser.exit(1, f"Erro: {error}\n")


if __name__ == "__main__":
    main()
