"""Recompute the player table from 5 Hz process counters. Python 3, no packages."""
import argparse
import csv
from collections import defaultdict
from pathlib import Path
from statistics import median
import sys


def extract(windows, logs):
    """Produce a portable slice for every explicitly verified playback window."""
    grouped = defaultdict(list)
    for path in logs:
        with open(path) as f:
            for r in csv.DictReader(f):
                grouped[r['app']].append(r)
    names = defaultdict(int)
    for window in windows:
        app, clip = window['app'], window['clip']
        begin, end = float(window['begin']), float(window['end'])
        part = [r for r in grouped[app] if begin <= float(r['unix_s']) < end]
        if not part or len({r['pid'] for r in part}) != 1:
            raise ValueError(f"Missing or overlapping players for {app}, {clip}")
        names[app, clip] += 1
        for r in part:
            yield [app, clip, names[app, clip], round(float(r['unix_s']) - begin, 6),
                   int(r['cpu_ns']) - int(part[0]['cpu_ns']), r['footprint_bytes']]


def summarize(samples, seconds=12):
    groups = defaultdict(list)
    for r in samples:
        groups[r['player'], r['clip'], r['window']].append(r)
    yield ['player', 'clip', 'window', 'samples', 'span_s', 'cpu_percent_of_core',
           'median_footprint_MB', 'peak_footprint_MB']
    for key, group in groups.items():
        times = [float(r['relative_s']) for r in group]
        span = times[-1] - times[0]
        if not seconds-.55 <= span <= seconds+.01 or any(not 0 < b-a < .45 for a,b in zip(times,times[1:])):
            raise ValueError(f'Insufficient coverage for {key}')
        delta = int(group[-1]['cpu_ns']) - int(group[0]['cpu_ns'])
        memory = [int(r['footprint_bytes']) / 1e6 for r in group]
        yield [*key, len(group), round(span, 3), round(delta/1e7/span, 3),
               round(median(memory), 3), round(max(memory), 3)]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--extract', nargs='+', metavar='CSV',
                     help='Window manifest followed by one or more raw sampler CSVs')
    cli.add_argument('--samples', type=Path, default=Path('benchmarks/samples.csv'))
    cli.add_argument('--seconds', type=int, default=12, help='Expected duration per window')
    args = cli.parse_args()
    if args.extract:
        if len(args.extract) < 2:
            cli.error('Pass a windows file and at least one log')
        with open(args.extract[0]) as f:
            rows = list(extract(csv.DictReader(f), args.extract[1:]))
        with args.samples.open('w', newline='') as f:
            w = csv.writer(f)
            w.writerow(['player', 'clip', 'window', 'relative_s', 'cpu_ns', 'footprint_bytes'])
            w.writerows(rows)
    with args.samples.open() as f:
        csv.writer(sys.stdout).writerows(summarize(csv.DictReader(f), args.seconds))


if __name__ == '__main__':
    main()
