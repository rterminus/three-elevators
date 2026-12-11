"""Gera a forma de onda do atendimento local (cenário 2) do tb_elevator_controller.

Lê o GHW produzido por

    ghdl -r --std=08 tb_elevator_controller --wave=sim/waveforms/tb_elevator_controller.ghw

com o ghwdump (distribuído com o GHDL) e desenha os sinais trocados entre a PC e a PO
durante o pedido de cabine para o andar 10. Gera <saída>.svg, com o texto convertido
em curvas, e <saída>.png.

Uso, a partir da raiz do repositório:

    python3 scripts/waveforms/generate_local_controller_waveform.py \
        --ghw sim/waveforms/tb_elevator_controller.ghw \
        --output sim/waveforms/images/controlador_local_c02
"""

import argparse
import re
import subprocess
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

TB = "tb_elevator_controller"
DUT = f"{TB}.dut"

# (grupo, rótulo, nome hierárquico no GHW, tipo)
ROWS = [
    ("", "clk", f"{TB}.clk", "bit"),
    ("", "local_req_valid", f"{TB}.local_req_valid", "bit"),
    ("PC", "fsm_state", f"{TB}.fsm_state", "state"),
    ("PC", "cmd_inc_floor", f"{DUT}.s_cmd_inc_floor", "bit"),
    ("PC", "cmd_clear_floor", f"{DUT}.s_cmd_clear_floor", "bit"),
    ("PC", "service_done", f"{TB}.service_done", "bit"),
    ("PC", "cmd_door_cnt_en", f"{DUT}.s_cmd_door_cnt_en", "bit"),
    ("PO", "current_floor", f"{TB}.current_floor", "num"),
    ("PO", "current_dir", f"{TB}.current_dir", "dir"),
    ("PO", "has_req_above", f"{DUT}.s_has_req_above", "bit"),
    ("PO", "has_req_here", f"{DUT}.s_has_req_here", "bit"),
    ("PO", "r_door_count", f"{DUT}.u_datapath.r_door_count", "num"),
    ("PO", "door_timer_done", f"{DUT}.s_door_timer_done", "bit"),
]

STATE = {"st_idle": "IDLE", "st_moving_up": "MOVING_UP", "st_moving_down": "MOVING_DOWN",
         "st_door_opening": "OPENING", "st_door_open": "OPEN", "st_door_closing": "CLOSING",
         "st_out_of_service": "OUT_OF_SERVICE"}
DIR = {"dir_idle": "IDLE", "dir_up": "UP", "dir_down": "DOWN"}


def signal_ids(ghw):
    """Mapeia o nome hierárquico de cada sinal escalar ao seu número no GHW."""
    text = subprocess.run(["ghwdump", "-h", ghw], capture_output=True, text=True, check=True).stdout
    scopes, ids = [], {}
    for line in text.splitlines():
        m = re.match(r"^( *)(\S+) ([^:]+):(.*)$", line)
        if not m:
            continue
        depth, kind, name, rest = len(m.group(1)), m.group(2), m.group(3), m.group(4)
        while scopes and scopes[-1][0] >= depth:
            scopes.pop()
        if kind in ("instance", "block", "generate-for", "generate-if"):
            scopes.append((depth, name))
        elif kind in ("signal", "port-in", "port-out", "port-inout"):
            num = re.search(r"#(\d+)\s*$", rest)
            if num:
                ids[".".join([s[1] for s in scopes] + [name])] = int(num.group(1))
    return ids


def load_changes(ghw, wanted):
    """Lista de (tempo em ns, valor) para cada número de sinal pedido."""
    text = subprocess.run(["ghwdump", "-s", ghw], capture_output=True, text=True, check=True).stdout
    changes = {sid: [] for sid in wanted}
    t = 0
    for line in text.splitlines():
        m = re.match(r"Time is (\d+) fs", line)
        if m:
            t = int(m.group(1)) // 1_000_000
            continue
        m = re.match(r"#(\d+): (\S+)", line)
        if m and int(m.group(1)) in changes:
            seq, value = changes[int(m.group(1))], m.group(2).strip("'")
            if seq and seq[-1][0] == t:
                seq[-1] = (t, value)          # vale o último delta do instante
            elif not seq or seq[-1][1] != value:
                seq.append((t, value))
    return changes


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--ghw", default="sim/waveforms/tb_elevator_controller.ghw")
    parser.add_argument("--output", default="sim/waveforms/images/controlador_local_c02")
    parser.add_argument("--start", type=int, default=200, help="início da janela (ns)")
    parser.add_argument("--end", type=int, default=410, help="fim da janela (ns)")
    parser.add_argument("--cut", type=int, nargs=2, default=(245, 315),
                        help="trecho omitido da subida (ns); use 0 0 para não cortar")
    args = parser.parse_args()

    t0, t1 = args.start, args.end
    cut = tuple(args.cut) if args.cut[1] > args.cut[0] else (t1, t1)
    gap = 4 if cut[0] < t1 else 0

    ids = signal_ids(args.ghw)
    missing = [r[2] for r in ROWS if r[2] not in ids]
    if missing:
        raise SystemExit(f"Sinais ausentes no GHW: {', '.join(missing)}")
    changes = load_changes(args.ghw, {ids[r[2]] for r in ROWS})

    def x_of(t):
        if t <= cut[0]:
            return t - t0
        if t >= cut[1]:
            return (cut[0] - t0) + gap + (t - cut[1])
        return None

    def pieces(a, b):
        out = []
        for lo, hi in ((t0, cut[0]), (cut[1], t1)):
            lo_, hi_ = max(a, lo), min(b, hi)
            if lo_ < hi_:
                out.append((lo_, hi_))
        return out

    def intervals(seq):
        res = []
        for i, (t, v) in enumerate(seq):
            t_end = seq[i + 1][0] if i + 1 < len(seq) else t1
            a, b = max(t, t0), min(t_end, t1)
            if a < b:
                res.append((a, b, v))
        return res

    xmax = x_of(t1)
    row_h, pad, lw, col = 1.0, 0.22, 0.8, "#1a1a1a"
    plt.rcParams.update({"font.family": "DejaVu Sans", "svg.fonttype": "path"})
    fig_w, fig_h = 7.0, 0.2 * len(ROWS) + 0.3
    fig, ax = plt.subplots(figsize=(fig_w, fig_h))

    # linhas verticais nas bordas de subida (relógio de 10 ns, bordas em 5, 15, 25 ns...)
    for tr in range(5, t1 + 1, 10):
        if tr >= t0 and x_of(tr) is not None:
            ax.axvline(x_of(tr), color="#d9d9d9", lw=0.4, zorder=0)

    for r, (_grp, name, path, kind) in enumerate(ROWS):
        y0, y1 = -(r + 1) * row_h + pad, -r * row_h - pad
        ym = (y0 + y1) / 2
        seq = changes[ids[path]]
        ax.text(-1.5, ym, name, ha="right", va="center", fontsize=6.6, family="DejaVu Sans Mono")
        if kind == "bit":
            for a, b, v in intervals(seq):
                y = y1 if v == "1" else y0
                for pa, pb in pieces(a, b):
                    ax.plot([x_of(pa), x_of(pb)], [y, y], color=col, lw=lw, solid_capstyle="butt")
            for t, _v in seq:
                if t0 < t < t1 and x_of(t) is not None:
                    ax.plot([x_of(t), x_of(t)], [y0, y1], color=col, lw=lw)
            continue
        mapping = STATE if kind == "state" else DIR if kind == "dir" else {}
        s = 0.55  # meia largura da transição do barramento
        for a, b, v in intervals(seq):
            label = mapping.get(v, v)
            for pa, pb in pieces(a, b):
                xa, xb = x_of(pa), x_of(pb)
                la = s if pa == a and a > t0 else 0
                rb = s if pb == b and b < t1 else 0
                ax.plot([xa + la, xb - rb], [y1, y1], color=col, lw=lw)
                ax.plot([xa + la, xb - rb], [y0, y0], color=col, lw=lw)
                if la:
                    ax.plot([xa, xa + la], [ym, y1], color=col, lw=lw)
                    ax.plot([xa, xa + la], [ym, y0], color=col, lw=lw)
                if rb:
                    ax.plot([xb - rb, xb], [y1, ym], color=col, lw=lw)
                    ax.plot([xb - rb, xb], [y0, ym], color=col, lw=lw)
                width = xb - xa
                if width >= 0.95 * len(label) + 1.0 or (len(label) <= 2 and width >= 2.5):
                    ax.text((xa + xb) / 2, ym, label, ha="center", va="center", fontsize=5.5)

    # separadores e rótulos dos grupos PC e PO
    groups = {}
    for r, row in enumerate(ROWS):
        if row[0]:
            groups.setdefault(row[0], []).append(r)
    for grp, rows in groups.items():
        top, bot = -rows[0] * row_h, -(rows[-1] + 1) * row_h
        ax.plot([-33, xmax], [top, top], color="#9a9a9a", lw=0.45, zorder=0)
        ax.text(-36.5, (top + bot) / 2, grp, ha="left", va="center", fontsize=7,
                fontweight="bold", color="#1f4e79")

    # marca do trecho omitido
    if gap:
        xc0, xc1 = x_of(cut[0]), x_of(cut[1])
        ax.axvspan(xc0, xc1, color="white", zorder=3)
        bottom = -len(ROWS) * row_h
        for xx in (xc0 + 0.6, xc1 - 0.6):
            ax.plot([xx - 0.8, xx + 0.8], [0.35, -0.05], color="#555555", lw=0.6, zorder=4, clip_on=False)
            ax.plot([xx - 0.8, xx + 0.8], [bottom + 0.05, bottom - 0.35], color="#555555", lw=0.6,
                    zorder=4, clip_on=False)

    ticks = [t for t in range(t0 - t0 % 20, t1 + 1, 20)
             if t >= t0 and x_of(t) is not None and not (gap and cut[0] - 8 < t < cut[1] + 8)]
    ax.set_xticks([x_of(t) for t in ticks])
    ax.set_xticklabels([str(t) for t in ticks], fontsize=6)
    ax.set_xlabel("tempo (ns)", fontsize=6.5, labelpad=1.5)
    ax.tick_params(axis="x", length=2, width=0.5, pad=1.5)
    ax.set_yticks([])
    for side in ("left", "right", "top"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_linewidth(0.5)
    ax.set_xlim(-37, xmax + 0.5)
    ax.set_ylim(-len(ROWS) * row_h - 0.1, 0.1)
    fig.subplots_adjust(left=0.0, right=0.995, top=0.985, bottom=0.27 / fig_h)

    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out.with_suffix(".svg"))
    fig.savefig(out.with_suffix(".png"), dpi=250)
    print(f"Figuras geradas: {out.with_suffix('.svg')} e {out.with_suffix('.png')}")


if __name__ == "__main__":
    main()
