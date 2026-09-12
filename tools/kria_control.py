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
    parser.add_argument('command', choices=['push', 'push-matvec', 'push-model', 'load-model', 'verify-model',
                                          'deploy', 'test', 'ddr-test', 'matvec-test', 'resident-test',
                                          'push-vector', 'vector-test', 'vector-resident-test', 'verify-memory',
                                          'push-attention', 'attention-test', 'push-layer', 'layer-test',
                                          'push-decoder', 'decoder-test', 'push-head', 'head-test', 'generation-test', 'push-generation', 'autonomous-test'])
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
            ([ROOT / 'ps' / name for name in ['control_smoke.c', 'ddr_bench.c', 'matvec_bench.c', 'vector_bench.c', 'attention_bench.c', 'layer_bench.c', 'uio_control.c',
              'decoder_bench.c', 'head_bench.c', 'generation_bench.c', 'token_transport.c', 'uio_control.h', 'board_config.h', 'model_config.h', 'model_load.c', 'model_memory.c', 'model_memory.h',
              'reserved_memory.c', 'reserved_memory.h', 'Makefile']], REMOTE + '/ps/', False),
            ([ROOT / 'tools' / name for name in ['board_deploy.py', 'board_memory.py', 'board_matvec.py',
              'board_vector.py', 'board_attention.py', 'board_layer.py', 'board_decoder.py', 'board_head.py', 'board_generation.py', 'board_model.py', 'model_image.py', 'model_spec.py']], REMOTE + '/tools/', False),
            ([ROOT / 'model' / name for name in ['layout.json','config.json','source.lock.json']], REMOTE + '/model/', False),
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
    elif args.command in ['push-vector','push-attention','push-layer','push-decoder','push-head','push-generation']:
        engine=args.command.removeprefix('push-')
        fixtures=ROOT / f'build/{engine}_fixtures'
        if not (fixtures / 'manifest.json').exists():
            generator=f'{engine}_board_fixtures' if engine in ['layer','decoder','head','generation'] else f'{engine}_fixtures'
            parser.error(f'Run python -m tools.{generator} first')
        remote(['mkdir', '-p', REMOTE + '/build'])
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, '-r', str(fixtures),
                        args.host + ':' + REMOTE + '/build/'], check=True)
    elif args.command == 'push-model':
        from tools.model_image import verify_image
        directory=ROOT/'build/model'
        verify_image(directory)
        remote(['mkdir','-p',REMOTE+'/build/model'])
        subprocess.run(['scp','-o','ControlPath='+socket,str(directory/'model.bin'),str(directory/'manifest.json'),
                        args.host+':'+REMOTE+'/build/model/'],check=True)
        remote(['python3',REMOTE+'/tools/board_model.py','check',REMOTE+'/build/model'])
    elif args.command in ['load-model','verify-model']:
        operation=args.command.split('-')[0]
        name='model-'+operation+'-results.json'
        remote(['python3',REMOTE+'/tools/board_model.py',operation,REMOTE+'/build/model',
                '--results',REMOTE+'/build/'+name],sudo=True)
        destination=ROOT/'build/board'; destination.mkdir(parents=True,exist_ok=True)
        subprocess.run(['scp','-o','ControlPath='+socket,args.host+':'+REMOTE+'/build/'+name,
                        str(destination/name)],check=True)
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
    elif args.command in ['matvec-test','resident-test']:
        resident=args.command=='resident-test'
        name='resident-results.json' if resident else 'matvec-results.json'
        remote(['python3', REMOTE + '/tools/board_matvec.py', REMOTE + '/build/matvec_fixtures',
                REMOTE + '/build/'+name,*(['--resident',REMOTE+'/build/model'] if resident else [])], sudo=True)
        destination=ROOT / 'build/board'
        destination.mkdir(parents=True, exist_ok=True)
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, args.host + ':' + REMOTE + '/build/'+name,
                        str(destination/name)], check=True)
    elif args.command in ['decoder-test','head-test','generation-test','autonomous-test']:
        engine='generation' if args.command=='autonomous-test' else 'head' if args.command=='generation-test' else args.command.removesuffix('-test')
        name=f'{args.command.removesuffix("-test")}-results.json'
        destination=ROOT/'build/board'; destination.mkdir(parents=True,exist_ok=True)
        try:
            remote(['python3',REMOTE+f'/tools/board_{engine}.py',REMOTE+f'/build/{engine}_fixtures',
                    REMOTE+'/build/model',REMOTE+'/build/'+name,
                    *(['--decoder'] if args.command=='generation-test' else [])],sudo=True)
        finally:
            # Preserve mismatch records and actual output dumps even on failure.
            subprocess.run(['scp','-o','ControlPath='+socket,args.host+':'+REMOTE+'/build/'+name+'*',
                            str(destination)],check=False)
    elif args.command == 'layer-test':
        name='layer-results.json'
        remote(['python3',REMOTE+'/tools/board_layer.py',REMOTE+'/build/layer_fixtures',
                REMOTE+'/build/model',REMOTE+'/build/'+name],sudo=True)
        destination=ROOT/'build/board'; destination.mkdir(parents=True,exist_ok=True)
        subprocess.run(['scp','-o','ControlPath='+socket,args.host+':'+REMOTE+'/build/'+name,
                        str(destination/name)],check=True)
    elif args.command == 'attention-test':
        name='attention-results.json'
        remote(['python3',REMOTE+'/tools/board_attention.py',REMOTE+'/build/attention_fixtures',
                REMOTE+'/build/'+name],sudo=True)
        destination=ROOT/'build/board'; destination.mkdir(parents=True,exist_ok=True)
        subprocess.run(['scp','-o','ControlPath='+socket,args.host+':'+REMOTE+'/build/'+name,
                        str(destination/name)],check=True)
    elif args.command in ['vector-test','vector-resident-test']:
        resident=args.command=='vector-resident-test'
        name=('vector-resident-results.json' if resident else 'vector-results.json')
        remote(['python3', REMOTE + '/tools/board_vector.py', REMOTE + '/build/vector_fixtures',
                REMOTE + '/build/'+name,
                *(['--resident',REMOTE+'/build/model'] if resident else [])], sudo=True)
        destination=ROOT / 'build/board'
        destination.mkdir(parents=True, exist_ok=True)
        subprocess.run(['scp', '-o', 'ControlPath=' + socket, args.host + ':' + REMOTE + '/build/'+name,
                        str(destination/name)], check=True)
    else:
        remote(['python3', REMOTE + '/tools/board_memory.py', 'verify'], sudo=True)


if __name__ == '__main__':
    main()
