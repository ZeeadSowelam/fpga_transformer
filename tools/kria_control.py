#!/usr/bin/env python3
"""Transfer, deploy, and test control firmware using an authenticated SSH master."""
import argparse
from pathlib import Path
import shlex
import subprocess

ROOT = Path(__file__).resolve().parents[1]
REMOTE = '/home/ubuntu/bitnet'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['push', 'push-matvec', 'deploy', 'test', 'ddr-test', 'matvec-test', 'verify-memory'])
    parser.add_argument('--host', default='ubuntu@kria.local')
    parser.add_argument('--socket', type=Path, default=ROOT / '.cache/kria-ssh.sock')
    args = parser.parse_args()
    socket = str(args.socket.resolve())
    check = subprocess.run(['ssh', '-S', socket, '-O', 'check', args.host], capture_output=True)
    if check.returncode:
        parser.error('No live SSH master; authenticate using the repository ssh-kria skill first')

    def remote(command, sudo=False):
        options = ['ssh', '-S', socket]
        if sudo:
            options.append('-tt')
            command = ['sudo', *command]
        subprocess.run([*options, args.host, shlex.join(command)], check=True)

    if args.command == 'push':
        # Validate every local input before starting the transfer.
        groups = [
            ([ROOT / 'build/firmware/bitnet-control'], REMOTE + '/build/firmware/', True),
            ([ROOT / 'ps' / name for name in ['control_smoke.c', 'ddr_bench.c', 'matvec_bench.c', 'uio_control.c',
              'uio_control.h', 'board_config.h', 'reserved_memory.c', 'reserved_memory.h', 'Makefile']], REMOTE + '/ps/', False),
            ([ROOT / 'tools/board_deploy.py', ROOT / 'tools/board_memory.py', ROOT / 'tools/board_matvec.py'], REMOTE + '/tools/', False),
            ([ROOT / 'boards/kv260/memory.json'], REMOTE + '/boards/kv260/', False),
            ([ROOT / 'build/control_sim/dot_beats.hex', ROOT / 'build/control_sim/dot_expected.hex'],
             REMOTE + '/build/vectors/', False),
        ]
        for sources, _, _ in groups:
            for source in sources:
                if not source.exists():
                    parser.error(f'Missing input: {source}; run build, package, and control simulation first')
        remote(['mkdir', '-p', *(destination for _, destination, _ in groups)])
        for sources, destination, recursive in groups:
            subprocess.run(['scp', '-o', 'ControlPath=' + socket, *(['-r'] if recursive else []),
                            *map(str, sources), args.host + ':' + destination], check=True)
        remote(['make', '-C', REMOTE + '/ps'])
    elif args.command == 'push-matvec':
        fixtures=ROOT / 'build/matvec_fixtures'
        if not (fixtures / 'manifest.json').exists():
            parser.error('Run python -m tools.matvec_fixtures first')
        remote(['mkdir', '-p', REMOTE + '/build'])
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, '-r', str(fixtures),
                        args.host + ':' + REMOTE + '/build/'], check=True)
    elif args.command == 'deploy':
        remote(['python3', REMOTE + '/tools/board_deploy.py', REMOTE + '/build/firmware/bitnet-control'], sudo=True)
    elif args.command == 'test':
        remote([REMOTE + '/ps/control_smoke', REMOTE + '/build/vectors/dot_beats.hex',
                REMOTE + '/build/vectors/dot_expected.hex'], sudo=True)
    elif args.command == 'ddr-test':
        remote([REMOTE + '/ps/ddr_bench', REMOTE + '/build/ddr-results.json'], sudo=True)
        destination = ROOT / 'build/board'
        destination.mkdir(parents=True, exist_ok=True)
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, args.host + ':' + REMOTE + '/build/ddr-results.json',
                        str(destination / 'ddr-results.json')], check=True)
    elif args.command == 'matvec-test':
        remote(['python3', REMOTE + '/tools/board_matvec.py', REMOTE + '/build/matvec_fixtures',
                REMOTE + '/build/matvec-results.json'], sudo=True)
        destination=ROOT / 'build/board'
        destination.mkdir(parents=True, exist_ok=True)
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, args.host + ':' + REMOTE + '/build/matvec-results.json',
                        str(destination / 'matvec-results.json')], check=True)
    else:
        remote(['python3', REMOTE + '/tools/board_memory.py', 'verify'], sudo=True)


if __name__ == '__main__':
    main()
