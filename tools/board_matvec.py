#!/usr/bin/env python3
"""Verify transferred fixture hashes and execute the physical matrix benchmark."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fixtures',type=Path)
    parser.add_argument('results',type=Path)
    parser.add_argument('--benchmark',type=Path,default=Path(__file__).resolve().parents[1]/'ps/matvec_bench')
    args=parser.parse_args()
    manifest=json.loads((args.fixtures/'manifest.json').read_text())
    paths=[]
    for fixture in manifest['fixtures']:
        name=fixture['file']
        if Path(name).name!=name:
            raise ValueError('Fixture filename must be local to its directory')
        path=args.fixtures/name
        if path.stat().st_size!=fixture['bytes'] or hashlib.sha256(path.read_bytes()).hexdigest()!=fixture['sha256']:
            raise ValueError(f'Fixture hash mismatch: {name}')
        paths.append(str(path))
    if not paths:
        raise ValueError('Empty fixture list')
    subprocess.run([str(args.benchmark),str(args.results),*paths],check=True)


if __name__=='__main__':
    main()
