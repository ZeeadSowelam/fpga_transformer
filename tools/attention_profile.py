"""Summarize physical attention counters without inferring unmeasured bottlenecks."""
import argparse
import hashlib
import json
from pathlib import Path


def summarize(result):
    if not result.get('passed') or not result.get('boot_id') or not result.get('records'):
        raise ValueError('Completed physical attention results and boot ID required')
    clock=result.get('clock_hz')
    if type(clock) is not int or clock<=0:
        raise ValueError('Invalid physical clock')
    records=[]; excluded=[]
    for record in result['records']:
        if type(record.get('errors')) is not int or record['errors']<0:
            raise ValueError('Invalid error flags')
        if record['errors']:
            excluded.append(record['fixture']);continue
        keys=('tokens','position','cycles','read_beats','write_beats','read_wait')
        if any(type(record.get(k)) is not int or record[k]<0 for k in keys):
            raise ValueError('Invalid attention counters')
        n=record['tokens'];cycles=record['cycles']
        if not 1<=n<=4096 or not 0<=record['position']<n or not cycles:
            raise ValueError('Invalid attention geometry or cycle count')
        # One 128-BF16 query, n keys, n values, and one 128-BF16 result.
        if record['read_beats']!=16+32*n or record['write_beats']!=16:
            raise ValueError('Successful attention transfer size differs from geometry')
        if record['read_wait']>cycles or record['read_beats']>cycles or record['write_beats']>cycles:
            raise ValueError('Counters exceed whole-command cycle count')
        seconds=cycles/clock
        records.append(dict(fixture=record['fixture'],tokens=n,position=record['position'],
            in_place=record['in_place'],cycles=cycles,accelerator_seconds=seconds,
            read_bytes=16*record['read_beats'],write_bytes=16*record['write_beats'],
            read_MB_per_second=16*record['read_beats']/seconds/1e6,
            write_MB_per_second=16*record['write_beats']/seconds/1e6,
            read_transfer_cycle_fraction=record['read_beats']/cycles,
            write_transfer_cycle_fraction=record['write_beats']/cycles,
            outstanding_without_rvalid_cycle_fraction=record['read_wait']/cycles))
    if not records:raise ValueError('No successful arithmetic cases to profile')
    return dict(passed=True,boot_id=result['boot_id'],clock_hz=clock,records=records,
        excluded_error_fixtures=excluded,
        scope='Physical single-head command averages; not full inference or isolated DRAM service bandwidth',
        definitions=dict(bandwidth='16 bytes per accepted 128-bit AXI beat divided by complete command duration; decimal MB/s',
            transfer_cycle_fraction='Accepted transfer cycles divided by whole-command cycles; read/write directions may overlap',
            outstanding_without_rvalid='Reader outstanding count nonzero and AXI RVALID low; summed over sequential Q/K/V reads',
            limitations='No address-stall, downstream-backpressure or compute-active counters here; do not infer the remaining cycles are compute or classify the full model bottleneck'))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('results',type=Path)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args()
    raw=args.results.read_bytes()
    report=summarize(json.loads(raw))
    report.update(input_sha256=hashlib.sha256(raw).hexdigest(),
                  analyzer_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(f"Profiled {len(report['records'])} successful commands; excluded {len(report['excluded_error_fixtures'])} error fixtures")


if __name__=='__main__':main()
