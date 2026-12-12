"""Reproduz capturas PNG históricas de ondas GHW pelo GTKWave."""

import argparse
from decimal import Decimal
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw


DPI = 200
SCRIPT = Path(__file__).resolve().with_name("gtk_export.tcl")


def recortar(origem, destino):
    with Image.open(origem) as original:
        imagem = original.convert("L")
    if imagem.height > imagem.width:
        imagem = imagem.transpose(Image.Transpose.ROTATE_270)
    escuro = imagem.point(lambda valor: 255 if valor < 128 else 0)
    caixa = escuro.getbbox()
    if caixa is None:
        raise ValueError("O PostScript exportado não contém sinais visíveis.")
    esquerda, topo, direita, base = caixa
    inicio_ondas = esquerda + (direita - esquerda) * 35 // 100
    ondas = escuro.crop((inicio_ondas, topo, direita - 4, base - 4)).getbbox()
    if ondas is None:
        raise ValueError("O PostScript exportado não contém traços na área de ondas.")
    nomes = escuro.crop((esquerda + 5, topo, inicio_ondas, base - 4)).getbbox()
    ultima_linha = max(ondas[3], nomes[3] if nomes else 0)
    recorte = imagem.crop((esquerda, topo, direita, min(base, topo + ultima_linha + 10)))
    ImageDraw.Draw(recorte).line(
        [(0, recorte.height - 1), (recorte.width - 1, recorte.height - 1)], fill=0, width=2
    )
    figura = Image.new("L", (recorte.width + 40, recorte.height + 40), 255)
    figura.paste(recorte, (20, 20))
    destino.parent.mkdir(parents=True, exist_ok=True)
    figura.save(destino, dpi=(DPI, DPI))


def exportar(gtkwave, ghostscript, onda, caso, inicio, fim, destino):
    ambiente = {
        **os.environ,
        "ELEVATOR_SCENARIO": str(caso),
        "ELEVATOR_FROM_FS": str(int(inicio * 1_000_000)),
        "ELEVATOR_TO_FS": str(int(fim * 1_000_000)),
    }
    with TemporaryDirectory(prefix="elevadores-gtkwave-") as temporario:
        pasta = Path(temporario)
        gtk = subprocess.run(
            [gtkwave, "-S", str(SCRIPT), str(onda.resolve())],
            cwd=pasta, env=ambiente, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace", timeout=60,
        )
        ps = pasta / "captura.ps"
        log = pasta / "captura.log"
        detalhe = log.read_text(encoding="utf-8", errors="replace") if log.is_file() else ""
        if gtk.returncode or "ERRO:" in detalhe or not ps.is_file():
            raise ValueError(f"Falha na exportação GTKWave.\n{detalhe}{gtk.stdout}")
        png = pasta / "captura.png"
        subprocess.run(
            [ghostscript, "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=pnggray",
             f"-r{DPI}", f"-sOutputFile={png.name}", ps.name],
            cwd=pasta, check=True, timeout=30,
        )
        recortar(png, destino)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ghw", type=Path)
    parser.add_argument("--scenario", required=True, type=int, choices=(2, 6, 8, 10, 12))
    parser.add_argument("--from-ns", required=True, type=Decimal)
    parser.add_argument("--to-ns", required=True, type=Decimal)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--gtkwave", default="gtkwave")
    parser.add_argument("--ghostscript")
    args = parser.parse_args()
    if not args.ghw.is_file():
        parser.error(f"Arquivo GHW indisponível: {args.ghw}")
    if not 0 <= args.from_ns < args.to_ns:
        parser.error("Informe um intervalo crescente em ns a partir de zero.")
    gtkwave = shutil.which(args.gtkwave)
    gs = shutil.which(args.ghostscript) if args.ghostscript else (
        shutil.which("gs") or shutil.which("gswin64c") or shutil.which("gswin32c")
    )
    if not gtkwave or not gs:
        parser.error("Informe os executáveis do GTKWave com Tcl e do Ghostscript.")
    try:
        exportar(gtkwave, gs, args.ghw, args.scenario, args.from_ns, args.to_ns, args.output)
    except (OSError, ValueError, subprocess.SubprocessError) as erro:
        parser.error(str(erro))
    print(args.output)


if __name__ == "__main__":
    main()
