"""Run both real two-hour Find scenarios. Compare new processes in alternating order."""
import argparse
import csv
import os
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def measure(bundle):
    env = {k:v for k,v in os.environ.items() if not k.startswith('EMBER_')}
    env.update(EMBER_TEST='1', EMBER_LONG='1')
    result = subprocess.run([bundle/'Contents/MacOS/Ember'], cwd=ROOT, env=env,
                            capture_output=True, text=True, timeout=60, check=True)
    for clip in ('Long.mkv', 'Long.mp4'):
        name = re.escape(clip)
        load = re.search(name+r' ready with all 3600 lines and 12 chapters after ([\d.]+) ms',result.stderr)
        query = re.search(name+r' query to result list in ([\d.]+) ms',result.stderr)
        if not load or not query or 'PASS '+clip not in result.stderr:
            raise ValueError(result.stderr)
        yield [clip,load[1],query[1]]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--baseline',type=Path,required=True,help='0.1.3 test bundle')
    parser.add_argument('--app',type=Path,default=ROOT/'build/EmberTests.app')
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--runs',type=int,default=4)
    args=parser.parse_args()
    builds=[('baseline',args.baseline.resolve()),('current',args.app.resolve())]
    with args.out.open('w') as f:
        writer=csv.writer(f,lineterminator='\n')
        writer.writerow(['build','run','clip','all_results_ms','search_ms'])
        for i in range(args.runs):
            for name,bundle in (builds if i%2==0 else reversed(builds)):
                for row in measure(bundle):
                    writer.writerow([name,i+1,*row])
                    print(name,i+1,*row,flush=True)
                f.flush()


if __name__=='__main__':
    main()
