"""Compile and simulate the elevator project in a clean GHDL work library."""

import argparse
from datetime import datetime
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
SOURCES = (
    "src/elevator_pkg.vhd",
    "src/elevator_datapath.vhd",
    "src/elevator_control_unit.vhd",
    "src/elevator_controller.vhd",
    "src/global_scheduler.vhd",
    "src/building_controller.vhd",
)
UNIT_TESTS = ("tb_elevator_datapath", "tb_elevator_controller", "tb_global_scheduler")
INTEGRATION_TEST = "tb_building_controller"


def run(tool, args, work, log):
    command = [tool, *map(str, args)]
    invocation = f"> {subprocess.list2cmdline(command)}\n"
    try:
        result = subprocess.run(
            command, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            encoding="utf-8", errors="replace", timeout=60, check=False,
        )
        output, code = result.stdout, result.returncode
    except subprocess.TimeoutExpired as error:
        output = (error.stdout or b"").decode("utf-8", errors="replace")
        output += "\nTempo limite de 60 s atingido.\n"
        code = 124
    except OSError as error:
        output, code = f"{error}\n", 1
    log.write_text(f"{invocation}{output}\nCódigo de saída: {code}\n", encoding="utf-8")
    return code, output


def result_detail(output):
    for line in output.splitlines():
        if re.search(r"\((assertion|report) (failure|error)\)", line, re.IGNORECASE):
            return line.split("): ", 1)[-1]
    for line in output.splitlines():
        if "GHDL BUG" in line or "error:" in line.lower() or "tempo limite" in line.lower():
            return line
    return "Consulte o log da execução."


def run_test(tool, work, logs, waves, entity, scenario=None):
    label = f"C{scenario:02d}" if scenario is not None else entity
    log = logs / f"{label}.log"
    wave = waves / f"{label}.ghw"
    vcd = waves / f"{label}.vcd"
    options = [f"-gSCENARIO={scenario}"] if scenario is not None else []
    code, output = run(
        tool, ["-r", "--std=08", entity, *options, "--assert-level=error",
               f"--wave={wave}", f"--vcd={vcd}", "--vcd-nodate"], work, log
    )
    if code:
        status, detail = "Falhou", result_detail(output)
    elif scenario is not None and not re.search(rf"APROVADO CENARIO {scenario}\b", output):
        status, detail = "Falhou", "A simulação terminou sem confirmação de aprovação."
    else:
        status, detail = "Aprovado", "Simulação concluída."
    print(f"{label} | {status} | {detail}")
    return label, status, detail, log, wave if wave.is_file() else None


def write_summary(logs, sources, mode, scenarios, results):
    passed = sum(result[1] == "Aprovado" for result in results)
    checksums = "\n".join(
        f"- `{name}`: `{hashlib.sha256((ROOT / name).read_bytes()).hexdigest()}`"
        for name in sources
    )
    lines = [
        "# Resultado da simulação", "",
        f"Execução: `{logs.name}`. Modo: `{mode}`.",
        f"Total: **{passed}/{len(results)}** verificações aprovadas.",
        "[Versão do GHDL](./ghdl-version.log)",
        "", "| Verificação | Resultado | Observação | Log | Onda |",
        "|---|---|---|---|---|",
    ]
    for label, status, detail, log, wave in results:
        wave_link = f"[GHW](../../waveforms/{logs.name}/{wave.name})" if wave else "—"
        detail = detail.replace("|", r"\|")
        lines.append(f"| {label} | {status} | {detail} | [Log]({log.name}) | {wave_link} |")
    lines.extend(["", "## Arquivos analisados e SHA-256", "", checksums, ""])
    if mode == "test" and len(scenarios) != 12:
        lines.extend(["Esta execução contém apenas os cenários selecionados.", ""])
    (logs / "resultado.md").write_text("\n".join(lines), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("analyze", "test", "test-unit"))
    parser.add_argument("--scenario", type=int, choices=range(1, 13))
    parser.add_argument("--ghdl", default=os.environ.get("GHDL", "ghdl"))
    args = parser.parse_args()
    if args.scenario is not None and args.mode != "test":
        parser.error("--scenario exige o modo test.")
    tool = shutil.which(args.ghdl)
    if not tool:
        parser.error("GHDL indisponível. Adicione-o ao PATH ou informe --ghdl CAMINHO.")
    tool = str(Path(tool).resolve())

    run_id = datetime.now().astimezone().strftime("%Y%m%d-%H%M%S-%f")
    logs = ROOT / "sim" / "logs" / run_id
    waves = ROOT / "sim" / "waveforms" / run_id
    logs.mkdir(parents=True)
    waves.mkdir(parents=True)
    print(f"Evidências em {logs.relative_to(ROOT)} e {waves.relative_to(ROOT)}", flush=True)
    scenarios = [args.scenario] if args.scenario is not None else list(range(1, 13))
    results = []
    analyzed = list(SOURCES)

    with TemporaryDirectory(prefix="three-elevators-") as work:
        version_log = logs / "ghdl-version.log"
        version_code, version = run(tool, ["--version"], work, version_log)
        log = logs / "analysis.log"
        code, output = run(tool, ["-a", "--std=08", *(ROOT / name for name in SOURCES)], work, log)
        if version_code or code:
            detail = result_detail(version if version_code else output)
            results.append(("Código VHDL", "Bloqueado", detail, version_log if version_code else log, None))
            if args.mode == "test":
                results.extend(
                    (f"C{scenario:02d}", "Bloqueado", "A análise do código falhou.", log, None)
                    for scenario in scenarios
                )
        elif args.mode == "analyze":
            log = logs / "elaboration.log"
            code, output = run(tool, ["--elab-run", "--std=08", "building_controller", "--no-run"], work, log)
            status, detail = ("Aprovado", "Código analisado e elaborado.") if not code else (
                "Falhou", result_detail(output)
            )
            results.append(("Código VHDL", status, detail, log, None))
        else:
            entities = (INTEGRATION_TEST,) if args.mode == "test" else UNIT_TESTS
            for entity in entities:
                name = f"tb/{entity}.vhd"
                test_source = ROOT / name
                log = logs / f"analysis-{entity}.log"
                if not test_source.is_file() or not test_source.read_text(encoding="utf-8-sig").strip():
                    detail = "Arquivo de testbench ausente ou vazio."
                    log.write_text(f"{name}\n{detail}\n", encoding="utf-8")
                    code = 1
                else:
                    analyzed.append(name)
                    code, output = run(tool, ["-a", "--std=08", test_source], work, log)
                    if code:
                        detail = result_detail(output)
                if code:
                    labels = [f"C{scenario:02d}" for scenario in scenarios] if entity == INTEGRATION_TEST else [entity]
                    results.extend((label, "Bloqueado", detail, log, None) for label in labels)
                elif entity == INTEGRATION_TEST:
                    for scenario in scenarios:
                        results.append(run_test(tool, work, logs, waves, entity, scenario))
                else:
                    results.append(run_test(tool, work, logs, waves, entity))

    write_summary(logs, analyzed, args.mode, scenarios, results)
    print(f"Resumo: {(logs / 'resultado.md').relative_to(ROOT)}")
    return 0 if all(result[1] == "Aprovado" for result in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
