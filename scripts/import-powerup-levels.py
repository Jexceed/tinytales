#!/usr/bin/env python3
"""Build the local Power Up Second Edition 1–4 courses in an empty staging directory.

Requires pypdfium2 and Pillow. Never modifies the source, the live library, or progress.
"""

import argparse
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS / 'powerup-levels'))
from course import compile_level
from materials import LOCAL, NUMBERS, export_media, pages


def media(tree):
    if isinstance(tree, dict):
        for value in tree.values():
            yield from media(value)
    elif isinstance(tree, list):
        for value in tree:
            yield from media(value)
    elif isinstance(tree, str) and tree.startswith(('cards/', 'audio/', 'videos/', 'docs/', 'pages/')):
        yield tree


def check(root, n):
    def require(ok, detail):
        if not ok:
            raise ValueError(f'Power Up {n}: {detail}')

    catalog = json.loads((root / 'course.json').read_text())
    require(catalog['courseID'] == root.name, 'wrong course')
    require([s['unitNumber'] for s in catalog['units']] == list(range(10)), 'incomplete book')
    counts = dict(lessons=0, steps=0, pictures=0, recordings=0, videos=0, words=0, originalWords=0)
    for u, summary in enumerate(catalog['units']):
        folder = root / f'unit-{u:02}'
        unit = json.loads((folder / 'unit.json').read_text())
        require(
            unit['id'] == summary['folder'] == folder.name
            and unit['courseID'] == root.name
            and unit['unitNumber'] == u
            and (root / summary['coverImage']).is_file(),
            folder.name,
        )
        assets = set(media(unit))
        actual = {
            str(f.relative_to(folder))
            for f in folder.rglob('*')
            if f.is_file() and f.name != 'unit.json' and not f.name.startswith('.')
        }
        require(not assets - actual, f'{u} missing {sorted(assets - actual)}')
        require(not actual - assets, f'{u} unreferenced {sorted(actual - assets)}')
        for file in assets:
            require((folder / file).stat().st_size > 0, f'{u} empty {file}')
        require([lesson['pbPage'] for lesson in unit['lessons']] == list(pages(n, u)), f'{u} page order')
        for lesson in unit['lessons']:
            p = lesson['pbPage']
            images = [img for c in lesson['cards'] for img in c.get('pageImages', [])]
            for book in ['pb', 'ab'] if p <= 120 else ['pb']:
                require(images.count(f'pages/{book}-{p:03}.jpg') == 1, f'{book} p.{p}')
                counts['pictures'] += 1
            for card in lesson['cards']:
                parts = card.get('studyParts', [])
                if parts:
                    require(
                        parts[0]['top'] == 0
                        and parts[-1]['bottom'] == 100
                        and (
                            all(a['bottom'] == b['top'] for a, b in zip(parts, parts[1:]))
                            or all(part['top'] == 0 and part['bottom'] == 100 for part in parts)
                        )
                        and all(part['top'] < part['bottom'] for part in parts),
                        card['id'],
                    )
        counts['lessons'] += len(unit['lessons'])
        counts['steps'] += sum(len(lesson['cards']) for lesson in unit['lessons'])
        counts['words'] += len(unit['vocabulary'])
        counts['originalWords'] += sum(bool(w['audio']) for w in unit['vocabulary'])
        counts['recordings'] += sum(s.startswith(('audio/pb-', 'audio/ab-')) for s in assets)
        counts['videos'] += sum(s.endswith('.mp4') for s in assets)
    require(counts['recordings'] == (220, 220, 179, 164)[n - 1], 'class recording count')
    require(
        counts['words'] == NUMBERS[n] and counts['originalWords'] == NUMBERS[n] - len(LOCAL[n]), 'word count'
    )
    require(counts['videos'] == (65, 65, 56, 73)[n - 1], 'video count')
    return counts


def build(job):
    n, source, output = job
    book = source / f'Power Up 2nd {n}'
    with TemporaryDirectory(dir=output, prefix=f'.level-{n}-') as scratch:
        folder = Path(scratch) / f'powerup-{n}'
        labels = export_media(n, book, folder)
        compile_level(n, book, folder, labels)
        result = check(folder, n)
        folder.rename(output / folder.name)
    return n, result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        '--source', type=Path, default=SCRIPTS.parent / 'resources/Power up/第二版 power up 教材等资料'
    )
    parser.add_argument(
        '--output', type=Path, required=True, help='Staging directory containing powerup-N folders'
    )
    parser.add_argument(
        '--level', type=int, action='append', choices=range(1, 5), help='Repeat to select several levels'
    )
    parser.add_argument('--check', action='store_true', help='Validate existing course folders without writing')
    args = parser.parse_args()
    levels = sorted(set(args.level or range(1, 5)))
    if args.check:
        for n in levels:
            print(n, check(args.output / f'powerup-{n}', n))
        return
    for n in levels:
        destination = args.output / f'powerup-{n}'
        if destination.exists() or destination.is_symlink():
            parser.error(f'Please choose a fresh output directory. Already exists: {destination}')
    args.output.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(max_workers=len(levels)) as pool:
        for n, counts in pool.map(build, [(n, args.source, args.output) for n in levels]):
            print(n, counts, flush=True)


if __name__ == '__main__':
    main()
