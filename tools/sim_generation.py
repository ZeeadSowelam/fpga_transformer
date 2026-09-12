"""Check autonomous generation scheduling against latency-stalled child models."""
import json
import re
import subprocess
from tools.fetch_model import sha256
from tools.model_spec import ROOT


def main():
    out = ROOT / 'build/generation_sim'
    out.mkdir(parents=True, exist_ok=True)
    (out / 'results.json').unlink(missing_ok=True)
    names = ['rtl/generation_controller.sv', 'tests/generation_controller_tb.sv', 'tools/sim_generation.py']
    sources = {n: sha256(ROOT / n) for n in names}
    passed = None
    for command in [['xvlog', '--sv', *[str(ROOT / n) for n in names[:2]]],
                    ['xelab', 'generation_controller_tb', '-s', 'generation_sim'],
                    ['xsim', 'generation_sim', '-runall']]:
        result = subprocess.run(['/tools/Xilinx/2025.2/Vivado/bin/' + command[0], *command[1:]],
                                cwd=out, capture_output=True, text=True)
        text = result.stdout + result.stderr
        print(text, end='', flush=True)
        if result.returncode or 'Fatal:' in text or 'FATAL' in text:
            raise SystemExit('Generation simulation failed')
        if command[0] == 'xsim':
            passed = re.search(r'PASS: (\d+) generation commands', text)
    if not passed or sources != {n: sha256(ROOT / n) for n in names}:
        raise SystemExit('Incomplete simulation or source drift')
    (out / 'results.json').write_text(json.dumps(dict(passed=True, commands=int(passed[1]), sources=sources,
        scope='Standalone generation scheduler with mocked children; not numerical, DMA or physical verification'), indent=2) + '\n')


if __name__ == '__main__':
    main()
