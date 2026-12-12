"""Reproduz recortes históricos do escalonador a partir de VCD.

As janelas e anotações correspondem à rodada antiga da bancada unitária.
"""

import argparse
import os
import re
import shutil
import subprocess
from bisect import bisect_right
from ctypes import (CDLL, POINTER, Structure, byref, c_char_p, c_double, c_int,
                    c_size_t, c_void_p)
from ctypes.util import find_library
from html import escape
from math import ceil
from pathlib import Path


def find_repo_root():
    here = Path(__file__).resolve().parent
    for candidate in (here, *here.parents):
        if (candidate / "src").is_dir() and (candidate / "tb").is_dir():
            return candidate
    return Path.cwd()


REPO_ROOT = find_repo_root()
DEFAULT_OUTPUT = "sim/waveforms/images"
DEFAULT_VCD = "sim/waveforms/tb_global_scheduler.vcd"
DEFAULT_SCOPE = "tb_global_scheduler.dut"
NS_PER_UNIT = {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1, "ps": 1e-3, "fs": 1e-6}
PNG_SCALE = 2

CAPTURES = [
    (
        "cenario_05_06_proximidade",
        "Despacho por proximidade e custo mínimo",
        [
            ("clk", "bit"),
            ("ext_call_floor", "dec"),
            ("ext_call_valid", "bit"),
            ("st_has_unassigned", "bit"),
            ("cmd_inc_age", "bit"),
            ("cmd_latch_cand", "bit"),
            ("cmd_commit_assign", "bit"),
            ("r_cand_floor", "dec"),
            ("w_best_elev", "dec"),
            ("assign_valid[0:2]", "bin"),
        ],
        [
            (
                75,
                155,
                10,
                "A · Atribuição de andar 15 ao elevador E1",
                135,
                "E1 (valid=010)",
            ),
            (
                205,
                285,
                10,
                "B · Seleção de E1 para chamada no andar 10",
                265,
                "E1 (valid=010)",
            ),
        ],
    ),
    (
        "cenario_07_09_direcao_e_empate",
        "Priorização por sentido compatível e desempate determinístico",
        [
            ("clk", "bit"),
            ("ext_call_floor", "dec"),
            ("ext_call_valid", "bit"),
            ("cmd_latch_cand", "bit"),
            ("cmd_commit_assign", "bit"),
            ("r_cand_floor", "dec"),
            ("w_best_elev", "dec"),
            ("assign_valid[0:2]", "bin"),
        ],
        [
            (
                205,
                285,
                10,
                "A · Sentido compatível favorece E1 no andar 10",
                265,
                "E1 (valid=010)",
            ),
            (
                445,
                525,
                10,
                "B · Desempate determinístico E0 < E1 < E2 no andar 20",
                505,
                "Vence E0",
            ),
        ],
    ),
    (
        "cenario_08_concorrencia_e_limpeza",
        "Chamadas concorrentes, travamento e limpeza atômica",
        [
            ("clk", "bit"),
            ("ext_call_floor", "dec"),
            ("ext_call_valid", "bit"),
            ("r_pend_up[32:0]", "set"),
            ("r_pend_down[32:0]", "set"),
            ("r_assign_up[32:0]", "set"),
            ("r_assign_down[32:0]", "set"),
            ("r_cand_floor", "dec"),
            ("assign_valid[0:2]", "bin"),
            ("elev_service_done[0:2]", "bin"),
        ],
        [
            (
                2505,
                2825,
                20,
                "A · Registro de {3, 9, 18, 24, 31} e despacho sequencial sem duplicação",
                2645,
                "5 despachos",
            ),
            (
                2905,
                3005,
                10,
                "B · Limpeza atômica de pendências e atribuições após elev_service_done",
                2955,
                "Filas zeradas",
            ),
        ],
    ),
    (
        "cenario_12_anti_starvation",
        "Ciclo de despacho em 3 clocks e preempção anti-starvation",
        [
            ("clk", "bit"),
            ("ext_call_floor", "dec"),
            ("ext_call_valid", "bit"),
            ("cmd_inc_age", "bit"),
            ("cmd_latch_cand", "bit"),
            ("cmd_commit_assign", "bit"),
            ("r_pend_up[32:0]", "set"),
            ("r_cand_floor", "dec"),
            ("assign_valid[0:2]", "bin"),
        ],
        [
            (
                75,
                145,
                10,
                "A · Protocolo PO/PC de despacho em 3 clocks (andar 15 → E1)",
                135,
                "cmd_commit_assign",
            ),
            (
                2425,
                2466,
                5,
                "B · Preempção do andar 30 sobre a chamada recente no andar 1",
                2465,
                "Andar 30 vence",
            ),
        ],
    ),
    (
        "cenario_entrada_invalida",
        "Rejeição de chamada externa fora do intervalo [0, 32]",
        [
            ("clk", "bit"),
            ("ext_call_floor", "dec"),
            ("ext_call_valid", "bit"),
            ("invalid_call_err", "bit"),
            ("r_pend_up[32:0]", "set"),
            ("r_pend_down[32:0]", "set"),
        ],
        [
            (
                3015,
                3036,
                5,
                "A · Chamada no andar 45 aciona invalid_call_err sem alterar filas",
                3035,
                "Erro registrado",
            ),
        ],
    ),
]


def normalize_name(name):
    return re.sub(r"\[\d+:\d+\]$", "", name)


def read_vcd(vcd_path, scope):
    header, separator, changes = vcd_path.read_text(encoding="utf-8").partition(
        "$enddefinitions"
    )
    timescale = re.search(r"\$timescale\s+(\d+)\s*(s|ms|us|ns|ps|fs)\s+\$end", header)
    if not separator or not timescale:
        raise ValueError(
            f"VCD sem cabeçalho ou unidade de tempo reconhecível: {vcd_path}"
        )
    ns_per_unit = NS_PER_UNIT[timescale[2]]
    ns_per_tick = int(timescale[1]) * ns_per_unit
    signals, aliases, scopes, available_scopes = {}, {}, [], set()

    for line in header.splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "$scope":
            scopes.append(parts[2])
            available_scopes.add(".".join(scopes))
        elif parts[0] == "$upscope":
            scopes.pop()
        elif parts[0] == "$var" and ".".join(scopes) == scope:
            code, name = parts[3:5]
            signals[name] = []
            aliases.setdefault(code, []).append(name)

    if not signals:
        raise ValueError(
            f"Escopo '{scope}' não encontrado no VCD. Escopos disponíveis: {sorted(available_scopes)}"
        )

    time = 0.0
    for line in changes.splitlines():
        line = line.strip()
        if not line or line.startswith("$"):
            continue
        if line.startswith("#"):
            ticks = int(line[1:])
            time = round(ticks * ns_per_tick, 9)
            continue
        if line[0] in "bB":
            raw, code = line[1:].split()
        else:
            raw, code = line[0], line[1:]
        for name in aliases.get(code, ()):
            signals[name].append((time, raw))
    return signals, time


def resolve_signals(signals, rows):
    by_base = {normalize_name(k): k for k in signals}
    resolved = {}
    missing = []
    for sig, _ in rows:
        if sig in signals:
            resolved[sig] = signals[sig]
        elif normalize_name(sig) in by_base:
            resolved[sig] = signals[by_base[normalize_name(sig)]]
        else:
            missing.append(sig)
    return resolved, missing


def value_text(raw, kind):
    if not set(raw) <= {"0", "1"}:
        return raw if len(raw) == 1 else "—"
    if kind == "bin":
        return f'"{raw}"'
    value = int(raw, 2)
    if kind == "set":
        floors = [str(i) for i in range(value.bit_length()) if value & (1 << i)]
        return "{" + ", ".join(floors) + "}" if floors else "∅"
    if len(raw) == 32 and raw[0] == "1":
        value -= 1 << 32
    return str(value)


def visible_changes(changes, begin, end):
    start = bisect_right([time for time, _ in changes], begin)
    value = changes[start - 1][1] if start else "x"
    points = [(begin, value)]
    for time, value in changes[start:]:
        if time >= end:
            break
        if value != points[-1][1]:
            points.append((time, value))
    return points


def draw_capture(title, scope, rows, panels, resolved_signals):
    width, left, right, row_height = 1800, 325, 1748, 38
    panel_height = 110 + row_height * len(rows)
    height = 104 + len(panels) * panel_height + 26
    svg = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}">',
        f'<rect width="{width}" height="{height}" fill="#ffffff"/>',
    ]

    def text(
        x, y, label, size=18, color="#24344a", anchor="start", bold=False, mono=False
    ):
        family = "DejaVu Sans Mono" if mono else "DejaVu Sans"
        weight = 700 if bold else 400
        svg.append(
            f'<text x="{x:.2f}" y="{y:.2f}" fill="{color}" font-family="{family}" '
            f'font-weight="{weight}" font-size="{size}" text-anchor="{anchor}">'
            f"{escape(str(label))}</text>"
        )

    def path(commands, color, stroke=2, fill="none", dash=""):
        svg.append(
            f'<path d="{commands}" stroke="{color}" stroke-width="{stroke}" '
            f'fill="{fill}" stroke-dasharray="{dash}" stroke-linejoin="round"/>'
        )

    text(36, 46, title, 32, bold=True)
    suffix = ""
    if any(kind == "set" for _, kind in rows):
        suffix = " · Vetores de 33 bits exibidos como conjuntos de andares"
    text(37, 76, scope + suffix, 18, "#506176")

    for index, (begin, end, grid, subtitle, marker, label) in enumerate(panels):
        top = 100 + index * panel_height
        plot_top = top + 62
        plot_end = plot_top + row_height * len(rows)

        def x_at(time):
            return left + (time - begin) * (right - left) / (end - begin)

        text(37, top + 27, subtitle, 23, bold=True)
        for i, (signal, _) in enumerate(rows):
            y = plot_top + i * row_height
            fill = ("#f5f8fb", "#ffffff")[i % 2]
            svg.append(
                f'<rect x="36" y="{y}" width="{right - 36}" '
                f'height="{row_height}" fill="{fill}"/>'
            )
            text(40, y + 25, signal, 18, mono=True)

        for time in range(ceil(begin / grid) * grid, end + 1, grid):
            path(f"M{x_at(time):.2f} {plot_top} V{plot_end}", "#d4dde7", 1)
            text(x_at(time), plot_end + 24, time, 16, anchor="middle")
        path(f"M{left} {plot_top} V{plot_end} H{right} V{plot_top}", "#b3c1cf", 1)
        path(
            f"M{x_at(marker):.2f} {plot_top - 7} V{plot_end}",
            "#a74414",
            1.8,
            dash="5 4",
        )
        if marker > (begin + end) / 2:
            text(
                x_at(marker) - 8, plot_top - 13, label, 17, "#a74414", "end", bold=True
            )
        else:
            text(x_at(marker) + 8, plot_top - 13, label, 17, "#a74414", bold=True)

        for i, (signal, kind) in enumerate(rows):
            y = plot_top + i * row_height
            points = visible_changes(resolved_signals[signal], begin, end)
            if kind == "bit":
                levels = {"1": y + 8, "0": y + 30}
                commands = f"M{left} {levels.get(points[0][1], y + 19)}"
                for time, value in points[1:]:
                    commands += f" H{x_at(time):.2f} V{levels.get(value, y + 19)}"
                path(commands + f" H{right}", "#0e5579", 2.5)
                continue

            for j, (start, raw) in enumerate(points):
                finish = points[j + 1][0] if j + 1 < len(points) else end
                x1, x2 = x_at(start), x_at(finish)
                inset = min(5, (x2 - x1) / 5)
                center = y + 19
                commands = (
                    f"M{x1:.2f} {center} L{x1 + inset:.2f} {y + 7} H{x2 - inset:.2f} "
                    f"L{x2:.2f} {center} L{x2 - inset:.2f} {y + 31} H{x1 + inset:.2f} Z"
                )
                path(commands, "#136559", 1.5, "#e3f3ee")
                label_text = value_text(raw, kind)
                if x2 - x1 > len(label_text) * 10.5 + 8:
                    text(
                        (x1 + x2) / 2,
                        y + 25,
                        label_text,
                        17,
                        "#124d45",
                        "middle",
                        True,
                        True,
                    )
        text(right, plot_end + 42, "Tempo (ns)", 16, anchor="end")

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
    rsvg_lib = find_library("rsvg-2") or "librsvg-2.so.2"
    try:
        cairo = CDLL(find_library("cairo") or "libcairo.so.2")
        rsvg = CDLL(rsvg_lib)
        gobject = CDLL(find_library("gobject-2.0") or "libgobject-2.0.so.0")
    except OSError:
        rsvg = None

    if rsvg is not None:
        create_surface = bind(
            cairo, "cairo_image_surface_create", c_void_p, c_int, c_int, c_int
        )
        create_context = bind(cairo, "cairo_create", c_void_p, c_void_p)
        scale = bind(cairo, "cairo_scale", None, c_void_p, c_double, c_double)
        write_png = bind(cairo, "cairo_surface_write_to_png", c_int, c_void_p, c_char_p)
        destroy_context = bind(cairo, "cairo_destroy", None, c_void_p)
        destroy_surface = bind(cairo, "cairo_surface_destroy", None, c_void_p)
        new_svg = bind(
            rsvg, "rsvg_handle_new_from_data", c_void_p, c_char_p, c_size_t, c_void_p
        )
        render = bind(
            rsvg,
            "rsvg_handle_render_document",
            c_int,
            c_void_p,
            c_void_p,
            POINTER(Rect),
            c_void_p,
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

    if shutil.which("rsvg-convert"):

        def save_png(path, svg, width, height):
            subprocess.run(
                ["rsvg-convert", "-z", str(PNG_SCALE), "-o", str(path)],
                input=svg.encode("utf-8"),
                check=True,
            )

        return save_png

    if shutil.which("magick"):

        def save_png(path, svg, width, height):
            svg_path = path.with_suffix(".svg")
            subprocess.run(
                ["magick", "-density", str(96 * PNG_SCALE), str(svg_path), str(path)],
                check=True,
            )

        return save_png

    raise OSError("librsvg não encontrado. Instale com: sudo pacman -S librsvg")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--vcd", type=Path, default=Path(DEFAULT_VCD), help="VCD de entrada"
    )
    parser.add_argument(
        "--scope", default=DEFAULT_SCOPE, help="Escopo hierárquico do DUT no VCD"
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path(DEFAULT_OUTPUT),
        help="Diretório das imagens",
    )
    args = parser.parse_args()

    vcd_path = args.vcd if args.vcd.is_absolute() else REPO_ROOT / args.vcd
    images_dir = (
        args.output_dir
        if args.output_dir.is_absolute()
        else REPO_ROOT / args.output_dir
    )

    try:
        signals, last_time = read_vcd(vcd_path, args.scope)
        save_png = png_renderer()
        images_dir.mkdir(parents=True, exist_ok=True)

        for name, title, rows, panels in CAPTURES:
            resolved_signals, missing = resolve_signals(signals, rows)
            if missing:
                raise ValueError(
                    f"[{name}] Sinais ausentes em {args.scope}: {', '.join(missing)}"
                )
            if any(panel[1] > last_time for panel in panels):
                raise ValueError(
                    f"[{name}] VCD terminou em {last_time:g} ns antes do último recorte configurado"
                )
            svg, width, height = draw_capture(
                title, args.scope, rows, panels, resolved_signals
            )
            (images_dir / f"{name}.svg").write_text(svg + "\n", encoding="utf-8")
            save_png(images_dir / f"{name}.png", svg, width, height)
            print(f"Gerado: {images_dir / name}.png (e .svg)")
    except (OSError, ValueError) as error:
        parser.exit(1, f"Erro: {error}\n")


if __name__ == "__main__":
    main()
