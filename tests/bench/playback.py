"""Compare fresh Ember test processes with the same direct file launch and audio muted."""
import argparse
import csv
import os
import subprocess
import tempfile
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[2]
SAMPLER = ROOT / 'build/bench-sampler'
FIELDS = ('build', 'clip', 'run', 'cpu_percent_of_core', 'median_footprint_MB', 'peak_footprint_MB',
          'span_s', 'playhead_delta_s', 'frames', 'drops', 'corrupt', 'frame_delay_s',
          'pixels', 'occlusion_visible', 'controls_hidden', 'samples')


def measure(bundle, clip, args):
    binary = bundle / 'Contents/MacOS/Ember'
    env = dict(os.environ, EMBER_TEST='1', EMBER_PLAYBACK_BENCH=str(args.seconds))
    for flag in ('EMBER_VISIBLE', 'EMBER_BENCH_PREVIEW', 'EMBER_PINNED'):
        env.pop(flag, None)
    if args.visible:
        env['EMBER_VISIBLE'] = '1'
    if args.pinned:
        env['EMBER_PINNED'] = '1'
    if args.preview:
        env['EMBER_BENCH_PREVIEW'] = '1'
    with tempfile.TemporaryFile(mode='w+') as f:
        with subprocess.Popen([SAMPLER, '-i', '200', binary], stdout=f) as sampler:
            try:
                result = subprocess.run([binary, clip], env=env, stdout=subprocess.PIPE,
                                        check=True, timeout=args.seconds + 15, text=True)
            finally:
                sampler.terminate()
        start, end, pixels = result.stdout.strip().splitlines()
        a, b = ([float(x) for x in row.split(',')] for row in (start, end))
        f.seek(0)
        samples = [r for r in csv.DictReader(f) if a[0] <= float(r['unix_s']) < b[0]]
    if not samples or len({s['pid'] for s in samples}) != 1:
        raise RuntimeError('Missing or overlapping processes')
    times = [float(r['unix_s']) for r in samples]
    span = times[-1] - times[0]
    if abs(span - args.seconds) > .55 or any(not 0 < t-s < .45 for s,t in zip(times, times[1:])):
        raise RuntimeError(f'Insufficient sampling coverage ({span:.2f} s)')
    if abs((b[1]-a[1]) - (b[0]-a[0])) > .1 or b[4] <= a[4] or min(a[4:7]+b[4:7]) < 0:
        raise RuntimeError(f'Missing frame metrics or stalled clock {start} {end}')
    if args.visible and not (a[2] and b[2]):
        raise RuntimeError(f'Window was occluded for {clip.name}. Repeat the visible test.')
    if args.pinned and (a[3] or b[3]):
        raise RuntimeError('Expected pinned controls in both snapshots')
    memory = [int(r['footprint_bytes'])/1e6 for r in samples]
    cpu = (int(samples[-1]['cpu_ns']) - int(samples[0]['cpu_ns'])) / 1e7 / span
    fields = [round(cpu, 3), round(median(memory), 3), round(max(memory), 3),
              round(span, 4), round(b[1]-a[1], 4), *(int(b[i]-a[i]) for i in (4,5,6)),
              round(b[7]-a[7], 6), pixels, int(a[2] and b[2]), int(a[3] and b[3]), len(times)]
    raw = [[round(t-times[0], 6), int(r['cpu_ns'])-int(samples[0]['cpu_ns']),
            r['footprint_bytes']] for r,t in zip(samples,times)]
    return fields, raw


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--app', type=Path, default=ROOT/'build/EmberTests.app')
    cli.add_argument('--baseline', type=Path, help='Earlier test bundle with the same bench hook')
    cli.add_argument('--seconds', type=int, default=12)
    cli.add_argument('--runs', type=int, default=3)
    cli.add_argument('--visible', action='store_true', help='Show the window during each test')
    cli.add_argument('--pinned', action='store_true', help='Keep the controls visible throughout playback')
    cli.add_argument('--preview', action='store_true', help='Preview a keyframe and seek to 10.5s during warm-up')
    cli.add_argument('--out', type=Path, default=ROOT/'build/playback')
    cli.add_argument('clips', type=Path, nargs='+')
    args = cli.parse_args()
    builds = [('current', args.app.resolve())]
    if args.baseline:
        builds.insert(0, ('baseline', args.baseline.resolve()))
    if not 1 <= args.seconds <= 300 or args.runs < 1:
        cli.error('Specify a positive run count and 1 to 300 seconds')
    if not all(c.is_file() for c in args.clips):
        cli.error('Missing file. Generate clips with tests/bench/clips.sh')
    subprocess.run(['clang', '-Wall', '-Wextra', '-O2', ROOT/'tests/bench/process.c',
                    '-o', SAMPLER], check=True)
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out/'results.csv').open('w') as table, (args.out/'samples.csv').open('w') as raw:
        results, samples = csv.writer(table), csv.writer(raw)
        results.writerow(FIELDS)
        samples.writerow(['player', 'clip', 'window', 'relative_s', 'cpu_ns', 'footprint_bytes'])
        for run in range(args.runs):
            for file in (args.clips if run%2 == 0 else reversed(args.clips)):
                for label, bundle in (builds if run%2 == 0 else reversed(builds)):
                    key = [label, file.name, run+1]
                    fields, readings = measure(bundle, file.resolve(), args)
                    results.writerow(key + fields)
                    samples.writerows(key + row for row in readings)
                    table.flush()
                    raw.flush()
                    print(*key, *fields, flush=True)


if __name__ == '__main__':
    main()
