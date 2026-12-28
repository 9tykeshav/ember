"""Median tables from benchmarks/*/raw.csv. Failed runs are listed, never averaged."""
import csv, sys
from collections import defaultdict
from statistics import median
rows = list(csv.DictReader(open(sys.argv[1])))
good = defaultdict(list); bad = []
for r in rows:
    (bad.append(r) if r['evidence'].startswith('FAILED') else good[r['player'], r['clip']].append(r))
clips = list(dict.fromkeys(r['clip'] for r in rows)); players = ['Ember', 'Ember 0.1.4', 'QuickTime', 'FFWD', 'IINA', 'VLC']
for key, title, d in (('energy_total_mW', 'CPU energy, player plus decoder service, mW', 1), ('energy_mW', 'CPU energy, player only, mW', 1), ('fast_core_percent', 'Share of player work on performance cores, %', 0),
                      ('WindowServer_cpu', 'WindowServer CPU, all apps, %', 1), ('coreaudiod_cpu', 'coreaudiod CPU, all apps, %', 1), ('cpu', 'Player CPU, % of one core', 2), ('cpu_total', 'Player plus decoder service CPU, % of one core', 2),
                      ('Minstructions', 'Player instructions, millions per second', 1), ('Minstructions_total', 'Player plus decoder service instructions, millions per second', 1),
                      ('memory_MB', 'Player memory, MB', 1), ('service_MB', 'Decoder service memory, MB', 0), ('wakeups_per_s', 'Player wakeups per second', 0)):
    print(f'\n### {title}\n\n| Player | ' + ' | '.join(clips) + ' |\n| --- |' + ' ---: |'*len(clips))
    for p in players:
        cells = []
        for c in clips:
            v = [float(r[key]) for r in good[p, c]]
            cells.append('-' if not v else f'{median(v):.{d}f}' + (f' ({min(v):.{d}f}-{max(v):.{d}f})' if len(v) > 1 else ''))
        print(f'| {p} | ' + ' | '.join(cells) + ' |')
print('\nRuns:', {f'{p} {c}': len(v) for (p, c), v in good.items()})
for r in bad: print('FAILED', r['player'], r['clip'], r['evidence'])
