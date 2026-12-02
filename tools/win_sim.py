"""Run a stock tools/ simulation driver unmodified on Windows.

usage: python -I tools/win_sim.py <module> [driver args...]
  e.g. python -I tools/win_sim.py tools.sim_layer --control --mvm-ports 4 --shared-quant --group-heads 2

The drivers call xvlog/xelab/xsim as bare executables. On Windows those are .bat
files and cmd splits arguments at '=', so each simulator call is rewritten to
"<VIVADO_BIN>\\<tool>.bat" with such arguments quoted. The driver's own checks and
result files are unchanged. Linux hosts don't need this; run the driver directly.

Environment:
  VIVADO_BIN    Vivado bin directory (default C:\\AMDDesignTools\\2025.2\\Vivado\\bin)
  WINRUN_SUBST  "tests/x_tb.sv=path/to/copy.sv;..." swaps a source on the xvlog line
  WINRUN_EXTRA  "rtl/a.sv;rtl/b.sv" appends sources to every xvlog call
  WINRUN_STUB   "mod1,mod2" stubs modules a driver imports but this run doesn't need
"""
import os, runpy, subprocess, sys, types
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VB = Path(os.environ.get('VIVADO_BIN', r'C:\AMDDesignTools\2025.2\Vivado\bin'))
TOOLS = ('xvlog', 'xelab', 'xsim', 'xsc')


def q(a):
    a = str(a)
    return '"' + a + '"' if (a == '' or any(c in a for c in '= ,;&()')) else a


SUBST = {}
for pair in filter(None, os.environ.get('WINRUN_SUBST', '').split(';')):
    old, new = pair.split('=')
    SUBST[(ROOT / old).as_posix()] = str(ROOT / new)
EXTRA = [str(ROOT / f) for f in filter(None, os.environ.get('WINRUN_EXTRA', '').split(';'))]


class Popen(subprocess.Popen):
    def __init__(self, args, *a, **k):
        if isinstance(args, (list, tuple)) and args:
            name = Path(str(args[0])).name.lower().split('.')[0]
            if name in TOOLS:
                args = [SUBST.get(Path(str(x)).as_posix(), x) for x in args]
                if name == 'xvlog':
                    args = [*args, *EXTRA]
                args = q(VB / (name + '.bat')) + ' ' + ' '.join(q(x) for x in args[1:])
                k.pop('shell', None)
        super().__init__(args, *a, **k)


subprocess.Popen = Popen
for name in filter(None, os.environ.get('WINRUN_STUB', '').split(',')):
    sys.modules[name] = types.ModuleType(name)
sys.path.insert(0, str(ROOT))
os.chdir(ROOT)
module = sys.argv[1]
sys.argv = [module.replace('.', '/') + '.py', *sys.argv[2:]]
runpy.run_module(module, run_name='__main__')
