"""Gera prévias PNG de cenários integrados a partir de um VCD do GHDL."""

import argparse
from collections import defaultdict
from pathlib import Path
import re

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[2]
TB = "tb_building_controller"
DUT = f"{TB}.dut"
CABINS = tuple(f"{DUT}.gen_elevators({index}).u_elev" for index in range(3))
E0 = CABINS[0]
HALL = (
    ("Chamada externa", f"{TB}.ext_call_valid", "bit"),
    ("Andar chamado", f"{TB}.ext_call_floor", "number"),
)
ASSIGN = ("Atribuição por cabine", f"{DUT}.s_assign_valid", "cabins")
SERVICE = ("Atendimento por cabine", f"{DUT}.s_service_done", "cabins")
PENDING_UP = ("Pendências de subida", f"{DUT}.s_pending_up", "count")
PENDING_DOWN = ("Pendências de descida", f"{DUT}.s_pending_down", "count")
SIGNALS = {
    2: ("Pedido de cabine em E0", (
        ("Pedido local", f"{E0}.local_req_valid", "bit"),
        ("Andar solicitado", f"{E0}.local_req_floor", "number"),
        ("Pedido acima (PO)", f"{E0}.s_has_req_above", "bit"),
        ("Subir um andar (PC)", f"{E0}.s_cmd_inc_floor", "bit"),
        ("Andar de E0", f"{E0}.current_floor", "number"),
        ("Pedido no andar (PO)", f"{E0}.s_has_req_here", "bit"),
        ("Limpar pedido (PC)", f"{E0}.s_cmd_clear_floor", "bit"),
        ("Confirmação de E0", f"{E0}.service_done", "bit"),
    )),
    6: ("Seleção do elevador por proximidade", HALL + (
        ASSIGN, ("Andar de E1", f"{CABINS[1]}.current_floor", "number"),
        SERVICE, PENDING_UP, ("done (chamadas externas)", f"{TB}.done", "bit"),
    )),
    8: ("Chamadas externas concorrentes", HALL + (
        ASSIGN, SERVICE, PENDING_UP, PENDING_DOWN,
        *((f"Andar de E{index}", f"{cab}.current_floor", "number") for index, cab in enumerate(CABINS)),
    )),
    10: ("Limites das chamadas externas", HALL + (
        ("Descida no térreo pendente", f"{DUT}.s_pending_down", "bit0"),
        ASSIGN, ("Erro de andar inválido", f"{TB}.invalid_error", "bit"),
    )),
    12: ("Solicitação distante em meio a chamadas próximas", HALL + (
        ("Andar atribuído a E0", f"{E0}.ext_assign_floor", "number"),
        ASSIGN, PENDING_UP, PENDING_DOWN, SERVICE,
    )),
}
NS_PER_UNIT = {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1, "ps": 1e-3, "fs": 1e-6}


def read_signals(path, wanted):
    scope, ids = [], {}
    changes = defaultdict(list)
    scale = ""
    time_ns = 0.0
    with path.open(encoding="ascii") as stream:
        for raw in stream:
            parts = raw.split()
            if not parts:
                continue
            kind = parts[0]
            if kind == "$scope":
                scope.append(parts[2])
            elif kind == "$upscope":
                scope.pop()
            elif kind == "$timescale":
                scale = " ".join(parts[1:])
                while "$end" not in scale:
                    scale += " " + next(stream)
            elif kind == "$var":
                name = ".".join([*scope, parts[4].split("[", 1)[0]])
                if name in wanted:
                    ids.setdefault(parts[3], []).append(name)
            elif kind == "$enddefinitions":
                break
        match = re.search(r"(\d+)\s*(fs|ps|ns|us|ms|s)\b", scale)
        if not match:
            raise ValueError("Escala do VCD indisponível.")
        unit = int(match[1]) * NS_PER_UNIT[match[2]]
        for raw in stream:
            line = raw.strip()
            if not line or line.startswith("$"):
                continue
            lead = line[0].lower()
            if lead == "#":
                time_ns = round(int(line[1:]) * unit, 9)
                continue
            if lead == "b":
                value, identifier = line[1:].split()
            else:
                value, identifier = lead, line[1:]
            for name in ids.get(identifier, ()):
                if changes[name] and changes[name][-1][0] == time_ns:
                    changes[name][-1] = (time_ns, value)
                else:
                    changes[name].append((time_ns, value))
    missing = set(wanted).difference(changes)
    if missing:
        raise ValueError(f"Sinais ausentes no VCD: {', '.join(sorted(missing))}")
    return changes, time_ns


def display_value(bits, kind):
    if any(bit not in "01" for bit in bits):
        return "?"
    if kind in {"bit", "bit0"}:
        return bits[-1]
    if kind == "cabins":
        return "+".join(f"E{index}" for index, bit in enumerate(bits.zfill(3)) if bit == "1") or "—"
    if kind == "count":
        return str(bits.count("1"))
    return str(int(bits, 2))


def intervals(changes, beginning, end, kind):
    value, left = "?", beginning
    for time, new_bits in changes:
        new_value = display_value(new_bits, kind)
        if time <= beginning:
            value = new_value
        elif time < end and new_value != value:
            yield left, time, value
            left, value = time, new_value
    yield left, end, value


def font(size, bold=False):
    for name in (("arialbd.ttf", "DejaVuSans-Bold.ttf") if bold else ("arial.ttf", "DejaVuSans.ttf")):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default(size=size)


def render(title, rows, traces, beginning, end, footnote, output):
    left, right, top, row_height = 375, 1330, 135, 58
    height = top + len(rows) * row_height + 120
    image = Image.new("RGB", (1380, height), "white")
    draw = ImageDraw.Draw(image)
    ink, secondary, grid, signal = "#16232e", "#394c59", "#d1dce3", "#006583"
    draw.text((36, 26), title, fill=ink, font=font(37, bold=True))
    draw.text((36, 81), footnote, fill=secondary, font=font(22))

    def x(time):
        return round(left + (time - beginning) / (end - beginning) * (right - left))

    axis_y = top + len(rows) * row_height
    for i in range(6):
        time = beginning + i * (end - beginning) / 5
        draw.line((x(time), top, x(time), axis_y), fill=grid, width=2)
        draw.text((x(time), axis_y + 15), f"{time:g}", fill=secondary, font=font(22), anchor="mt")
    draw.line((left, axis_y, right, axis_y), fill=ink, width=2)
    draw.text(((left + right) / 2, axis_y + 58), "Tempo (ns)", fill=ink, font=font(24), anchor="mt")
    bus_font, small_bus_font = font(20), font(14)
    for i, (label, name, kind) in enumerate(rows):
        middle = top + i * row_height + row_height // 2
        draw.text((left - 18, middle), label, fill=ink, font=font(24), anchor="rm")
        previous_y = None
        for first, last, value in intervals(traces[name], beginning, end, kind):
            begin_x, end_x = x(first), x(last)
            if kind in {"bit", "bit0"}:
                y = middle + {"0": 11, "1": -11, "?": 0}[value]
                if previous_y is not None:
                    draw.line((begin_x, previous_y, begin_x, y), fill=signal, width=3)
                draw.line((begin_x, y, end_x, y), fill=signal, width=3)
                previous_y = y
            else:
                fill = "#dceef4" if kind == "cabins" and value.startswith("E") else None
                draw.rectangle((begin_x, middle - 16, end_x, middle + 16),
                               outline=signal, width=2, fill=fill)
                value_font = bus_font
                if end_x - begin_x < draw.textlength(value, font=bus_font) + 10:
                    value_font = small_bus_font
                if end_x - begin_x > draw.textlength(value, font=value_font) + 4:
                    draw.text(((begin_x + end_x) / 2, middle), value, fill=ink, font=value_font, anchor="mm")
    output.parent.mkdir(parents=True, exist_ok=True)
    image.save(output, dpi=(300, 300))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vcd", type=Path)
    parser.add_argument("--scenario", required=True, type=int, choices=SIGNALS)
    parser.add_argument("--from-ns", type=float, default=0)
    parser.add_argument("--to-ns", type=float)
    parser.add_argument("--note", default="Formas de onda da simulação GHDL")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    title, rows = SIGNALS[args.scenario]
    try:
        traces, duration = read_signals(args.vcd, [row[1] for row in rows])
        end = duration if args.to_ns is None else min(args.to_ns, duration)
        if not 0 <= args.from_ns < end:
            raise ValueError(f"Informe um intervalo dentro de 0 a {duration:g} ns.")
        output = args.output or (
            ROOT / "sim" / "imagens_de_forma_de_onda" / args.vcd.parent.name / f"C{args.scenario:02d}.png"
        )
        render(f"C{args.scenario:02d} · {title}", rows, traces, args.from_ns, end, args.note, output)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(output)


if __name__ == "__main__":
    main()
