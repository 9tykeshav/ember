"""Audit the archived M2 measurements and print paired medians. Python 3, no dependencies."""
import csv
import math
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parent
BUILDS = ('baseline', 'current')
HD = (30, '1920x1080')
AV1 = (24, '1280x720')
STEADY = {'Everyday.mp4': HD, 'Everyday.mkv': HD, 'Silent.mp4': HD,
          'Closed10.mkv': HD, 'Cinema10.mp4': (30, '3840x2160'),
          'Bench-VP9.webm': (30, '1280x720'), 'AV1-8.webm': AV1, 'AV1-10.mkv': AV1}
PINNED = {'Long.mkv': (24, '3840x2160')}


def read(name):
    with (ROOT / name).open(newline='') as f:
        return list(csv.DictReader(f))


def check(test, detail):
    if not test:
        raise ValueError(detail)


def complete(rows, clips, rounds):
    keys = [(r['build'], r['clip']) for r in rows]
    expected = Counter({(b, c): rounds for b in BUILDS for c in clips})
    check(Counter(keys) == expected, 'Incomplete pair or unexpected clip')
    if 'run' in rows[0]:
        for n in range(1, rounds + 1):
            pairs = [(r['build'], r['clip']) for r in rows if int(r['run']) == n]
            check(Counter(pairs) == Counter(expected.keys()), f'Unmatched round {n}')


def playback(directory, clips, seconds=12, single=False):
    rows = read(directory + '/results.csv')
    if single:
        check(Counter((r['build'], r['clip'], r['run']) for r in rows) ==
              Counter(('current', c, '1') for c in clips), directory)
    else:
        complete(rows, clips, 2)
    samples = defaultdict(list)
    for s in read(directory + '/samples.csv'):
        samples[s['player'], s['clip'], s['window']].append(s)
    for r in rows:
        key = r['build'], r['clip'], r['run']
        group = samples.pop(key)
        times = [float(s['relative_s']) for s in group]
        span = times[-1] - times[0]
        cpu = [int(s['cpu_ns']) for s in group]
        memory = [int(s['footprint_bytes']) / 1e6 for s in group]
        check(len(group) == int(r['samples']) and seconds-.55 <= span <= seconds+.01, key)
        check(all(0 < b-a < .45 for a, b in zip(times, times[1:])), key)
        check(all(a <= b for a, b in zip(cpu, cpu[1:])), key)
        for name, value in [('cpu_percent_of_core', (cpu[-1]-cpu[0]) / 1e7 / span),
                            ('median_footprint_MB', median(memory)), ('peak_footprint_MB', max(memory)),
                            ('span_s', span)]:
            check(math.isclose(float(r[name]), value, abs_tol=.0011), (key, name, value))
        fps, size = clips[r['clip']]
        check(r['pixels'] == size and r['controls_hidden'] == str(int(directory != 'pinned')), key)
        check(abs(float(r['playhead_delta_s'])-seconds) <= .15, key)
        check(abs(int(r['frames'])-seconds*fps) <= 10 and int(r['corrupt']) == 0, key)
        check(0 <= int(r['drops']) <= int(r['frames']), key)
    check(not samples, 'Unexpected samples')
    for b in (('current',) if single else BUILDS):
        group = [r for r in rows if r['build'] == b]
        print(directory, b, '·', len(group), 'windows ·',
              sum(int(r['samples']) for r in group), 'samples ·',
              sum(int(r['frames']) for r in group), 'renderer frames ·',
              sum(int(r['drops']) for r in group), 'drops ·',
              sum(int(r['occlusion_visible']) for r in group), 'visible at both endpoints')
    return rows


def pair(rows, clip, field):
    return [median(float(r[field]) for r in rows if r['clip'] == clip and r['build'] == b)
            for b in BUILDS]


def audit():
    steady = playback('steady', STEADY)
    pinned = playback('pinned', PINNED)
    playback('sustained', {c: HD for c in ('Everyday.mp4', 'Everyday.mkv')}, 30, single=True)
    playback('cinema', {'Cinema10.mp4': STEADY['Cinema10.mp4']}, 16, single=True)
    startup = read('startup.csv')
    complete(startup, STEADY, 6)
    check(all(0 < float(r['ms']) < 8000 for r in startup), 'Invalid startup timing')
    print('Clip · CPU % of core · footprint MB · first frame ms (0.1.3 → 0.1.4)')
    for c in [*STEADY, *PINNED]:
        rows = steady if c in STEADY else pinned
        print(c, *(('%.3f → %.3f' % tuple(pair(rows, c, field))) for field in
                   ('cpu_percent_of_core', 'median_footprint_MB')),
              ('%.1f → %.1f' % tuple(pair(startup, c, 'ms'))) if c in STEADY else '—', sep=' · ')
    previews = read('previews.csv')
    complete(previews, ['Everyday.mp4', 'Everyday.mkv', 'Closed10.mkv', 'Cinema10.mp4', 'Bench-VP9.webm'], 4)
    check(all(0 <= float(r['worst_pair_mean_RGB_error']) <= 18 for r in previews), 'Preview mismatch')
    distinct = defaultdict(set)
    for r in previews:
        distinct[r['clip'], r['run']].add(r['distinct'])
    check(all(len(v) == 1 for v in distinct.values()), 'Preview counts differ')
    transcripts = read('transcripts.csv')
    complete(transcripts, ['Long.mkv', 'Long.mp4'], 4)
    check(all(float(r['all_results_ms']) > 0 and float(r['search_ms']) >= 0 for r in transcripts),
          'Invalid transcript timing')
    formats = read('formats.csv')
    check(len({r['clip'] for r in formats}) == 21 and
          all(r['status'] == 'pass' and r['pcm'] == r['resumed_pcm'] == '1' for r in formats),
          'Format failure')
    seeks = read('verification/seeks.csv')
    check(len({r['clip'] for r in seeks}) == 14 and all(r['matched'] == r['target_count'] == '115' and
          r['reversed'] == '0' and r['end_seek'] == 'pass' for r in seeks), 'Seek failure')
    check(sum(int(r['distinct']) for r in seeks) == 2323, 'Playback frame count')
    rates = read('rates.csv')
    check(len(rates) == 12 and all(r['status'] == 'pass' and r['corrupt'] == '0' and
          r['repeat_matched'] == '1' for r in rates), 'Rate failure')
    for rate in ['2', '4']:
        group = [r for r in rates if r['requested_rate'] == rate]
        check(len(group) == 6, rate)
        print(rate + '× ·', sum(int(r['frames']) for r in group), 'renderer frames ·',
              sum(int(r['drops']) for r in group), 'drops')
    print('PASS · playback counters, pair coverage, startup, previews, Find, formats, seeks and rates')


if __name__ == '__main__':
    audit()
