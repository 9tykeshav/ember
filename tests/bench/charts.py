#!/usr/bin/env python3
"""Draw the README bar charts from benchmarks/0.2.0/raw.csv as light and dark SVG."""
import csv
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'benchmarks/0.2.0/charts'
PLAYERS = ['Ember', 'QuickTime', 'IINA', 'VLC']
CLIPS = [('Bench-HD.mp4', '1080p H.264, MP4'), ('Bench-4K.mp4', '4K HEVC, MP4'),
         ('Bench-4K.mkv', '4K HEVC, MKV'), ('Bench-VP9.webm', 'VP9, WebM')]
SIZES = {'Ember': 5.98, 'QuickTime': 5.59, 'IINA': 203.27, 'VLC': 150.87}  # installed app, MB
THEMES = {
    'light': dict(ink='#1f2328', soft='#59636e', line='#d1d9e0', ember='#d9480f', other='#8b929b'),
    'dark': dict(ink='#f0f6fc', soft='#9198a1', line='#3d444d', ember='#ff7a30', other='#6e7681'),
}
WIDTH, GAP, NAME, VALUE, ROW, BAR = 760, 40, 84, 82, 28, 16


def medians(column):
    found = {}
    with open(ROOT / 'benchmarks/0.2.0/raw.csv') as file:
        for row in csv.DictReader(file):
            try:
                found.setdefault((row['player'], row['clip']), []).append(float(row[column]))
            except (TypeError, ValueError):
                pass
    return {key: statistics.median(values) for key, values in found.items()}


def text(x, y, body, color, size=14, weight=400):
    return f'<text x="{x:g}" y="{y:g}" fill="{color}" font-size="{size}" font-weight="{weight}">{body}</text>'


def panel(x, y, width, title, values, top, unit, places, theme):
    parts = [text(x, y + 15, title, theme['ink'], 15, 600)]
    start, room = x + NAME, width - NAME - VALUE
    first = y + 28
    parts.append(f'<path d="M{start:g} {first}v{ROW * len(PLAYERS)}" stroke="{theme["line"]}"/>')
    for index, player in enumerate(PLAYERS):
        row, value = first + index * ROW, values.get(player)
        mine = player == 'Ember'
        base = row + ROW / 2 + 5
        parts.append(text(x, base, player, theme['ink' if mine else 'soft'], 14, 600 if mine else 400))
        if value is None:
            parts.append(text(start + 8, base, 'Does not open this file', theme['soft'], 13))
            continue
        long = max(room * value / top, 2)
        r = min(4, long / 2)
        parts.append(f'<path fill="{theme["ember" if mine else "other"]}" d="M{start:g} {row + (ROW - BAR) / 2:g}'
                     f'h{long - r:.2f}q{r:g} 0 {r:g} {r:g}v{BAR - 2 * r:g}q0 {r:g} -{r:g} {r:g}h-{long - r:.2f}z"/>')
        parts.append(text(start + long + 8, base, f'{value:.{places}f}{unit if unit == "%" else " " + unit}',
                          theme['ink' if mine else 'soft'], 14, 600 if mine else 400))
    return parts


def save(name, label, panels, columns=2):
    """panels: (title, values, axis maximum, unit, decimal places)"""
    width = (WIDTH - GAP * (columns - 1)) / columns
    tall = 28 + ROW * len(PLAYERS)
    rows = -(-len(panels) // columns)
    height = rows * tall + (rows - 1) * 28 + 8
    for mode, theme in THEMES.items():
        body = []
        for index, (title, values, top, unit, places) in enumerate(panels):
            body += panel(index % columns * (width + GAP), index // columns * (tall + 28) + 2,
                          width, title, values, top, unit, places, theme)
        (OUT / f'{name}-{mode}.svg').write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {height}" width="{WIDTH}" height="{height}" '
            f'role="img" aria-label="{label}" font-family="-apple-system,BlinkMacSystemFont,\'Segoe UI\',Helvetica,Arial,sans-serif">\n'
            + '\n'.join(body) + '\n</svg>\n')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    data = {}
    for name, column, unit, places, label in [
            ('energy', 'energy_total_mW', 'mW', 1, 'CPU energy by player and file, lower is better'),
            ('memory', 'memory_MB', 'MB', 0, 'Player memory by player and file, lower is better'),
            ('cpu', 'cpu', '%', 1, 'Player CPU time by player and file, lower is better')]:
        middle = medians(column)
        data[name] = {clip: {p: middle.get((p, clip)) for p in PLAYERS} for clip, _ in CLIPS}
        top = max(v for clip in data[name].values() for v in clip.values() if v is not None)
        save(name, label, [(title, data[name][clip], top, unit, places) for clip, title in CLIPS])
    hd = 'Bench-HD.mp4'
    energy, memory = data['energy'][hd], data['memory'][hd]
    save('summary', 'CPU energy and memory for 1080p H.264 playback, lower is better', [
        ('CPU energy', energy, max(energy.values()), 'mW', 1),
        ('Player memory', memory, max(memory.values()), 'MB', 0)])
    save('size', 'Installed app size, lower is better',
         [('Installed app', SIZES, max(SIZES.values()), 'MB', 1)], columns=1)


if __name__ == '__main__':
    main()
