"""Read only the locally supplied second-edition media. No downloads or run-time PDF dependency."""

import io
import re
from pathlib import Path
from zipfile import ZipFile

import pypdfium2 as pdf

STARTS = (4, 6, 18, 30, 44, 56, 68, 82, 94, 106)
NUMBERS = (0, 187, 179, 175, 191)
# First card of each unit, followed by the first card of the second vocabulary lesson.
FIRST = {
    1: (1, 9, 29, 51, 67, 87, 105, 128, 147, 164),
    2: (1, 13, 31, 46, 67, 88, 107, 123, 142, 162),
    3: (1, 9, 22, 44, 63, 82, 100, 121, 140, 159),
    4: (1, 9, 29, 49, 74, 93, 110, 128, 149, 171),
}
SECOND = {
    1: (0, 20, 38, 61, 78, 95, 117, 139, 155, 178),
    2: (0, 23, 38, 57, 76, 98, 115, 134, 151, 173),
    3: (0, 13, 33, 53, 72, 92, 111, 130, 147, 168),
    4: (0, 21, 39, 62, 81, 101, 120, 139, 159, 182),
}
# Source folders and archives are identified explicitly. In particular the Level 3
# classroom ZIP contains Level 1 PB files; only the separate Level 3 folder is used.
CLASS = ('', '课文朗读听力', '*Class Audio', '课堂音频：', '*4_课堂音频')
FLASH = ('', '单词闪卡', '闪卡', '单词闪卡', '第4册教师备课')
FILMS = ('', '课堂教学动画', '第2册课堂教学视频', '*3_全部视频', '第四册课堂教学短片')
TESTS = ('', '第一册测试卷', '*2 Tests', '第三册单元检测', '单元测试卷')
ANSWER = ('', '练习题参考答案', '第2册课后习题答案', '练习册参考答案', '*4_练习册答案')
# Verified against the printed pages, scripts and recordings, not just the file suffix.
RENUMBER = {
    ('pb', '0.02'): '0.01',
    ('pb', '0.03'): '0.02',
    ('pb', '0.04'): '0.03',
    ('pb', '0.05'): '0.04',
    ('pb', '9.18'): '9.17',
    ('ab', '7.03'): '7.02',
}


# Only the first, British expression is modelled. A recording that reads two
# alternatives or a different derivative is not a model for a single printed word.
LOCAL = {
    1: set(),
    2: {18, 42, 43, 60, 167, 168, 176, 177},
    3: {136},
    4: {
        23,
        26,
        48,
        50,
        71,
        74,
        75,
        80,
        81,
        82,
        83,
        84,
        85,
        88,
        95,
        97,
        105,
        111,
        137,
        146,
        147,
        174,
        179,
        183,
        189,
        191,
    },
}


def only(base, pattern):
    values = sorted(base.glob(pattern))
    if len(values) != 1:
        raise ValueError(f'Expected one {base.name}/{pattern}, got {len(values)}')
    return values[0]


def members(path, suffixes):
    if isinstance(path, Path) and path.is_dir():
        for file in sorted(path.rglob('*')):
            if file.suffix.lower() in suffixes and not file.is_symlink():
                yield str(file.relative_to(path)), file.read_bytes()
    else:
        with ZipFile(path) as z:
            for key in sorted(z.namelist()):
                if not key.startswith('__MACOSX') and Path(key).suffix.lower() in suffixes:
                    yield key, z.read(key)


def unit_for(page):
    return max(u for u, start in enumerate(STARTS) if start <= page)


def folder(out, u):
    return out / f'unit-{u:02}'


def pages(n, u):
    end = STARTS[u + 1] if u < 9 else (121 if n < 3 else 128)
    return range(STARTS[u], end)


def text(page):
    tp = page.get_textpage()
    result = ' '.join(tp.get_text_bounded().split())
    tp.close()
    return result


def render(page, dest, width, crop=None, *, portrait_tab=False):
    bitmap = page.render(scale=width / page.get_width())
    image = bitmap.to_pil().convert('RGB')
    if crop:
        image = image.crop(tuple(round(x * size) for x, size in zip(crop, image.size * 2)))
    if portrait_tab:
        # Only this small margin contains the tab. A narrower crop would
        # remove the raised hand of the acrobat in both upper levels.
        image.paste('white', (round(image.width * 0.944), 0, image.width, round(image.height * 0.046)))
    image.save(dest, 'JPEG', quality=92, subsampling=0)
    bitmap.close()


def save_pages(n, base, out):
    for book, term, stop in [('pb', '学生用书', 120 if n < 3 else 127), ('ab', '活动练习册', 120)]:
        with pdf.PdfDocument(only(base, f'*{term}*.pdf')) as doc:
            offset = 1 if book == 'pb' and n in (1, 3) else 0
            if len(doc) != (122, 121, 129, 128)[n - 1] and book == 'pb' or book == 'ab' and len(doc) != 121:
                raise ValueError('Unexpected edition or page count')
            for page in range(4, stop + 1):
                target = folder(out, unit_for(page)) / 'pages' / f'{book}-{page:03}.jpg'
                render(doc[page - 1 + offset], target, 1460)


def save_tracks(n, base, out):
    seen = set()
    for path, data in members(only(base, CLASS[n] + '*'), ['.mp3']):
        m = re.search(rf'Edition {n}_Unit (\d+)_Class Audio_(\d+\.\d+) *\.mp3$', path)
        if not m:
            if 'copyright' in path.lower():
                continue
            raise ValueError(f'Unexpected book or recording: {path}')
        number = m[2]
        kind = 'ab' if 'activity' in path.lower() else 'pb'
        if n == 4:
            number = RENUMBER.get((kind, number), number)
        unit = min(9, int(m[1]))
        dest = folder(out, unit) / 'audio' / f'{kind}-{number}.mp3'
        if dest in seen:
            raise ValueError(f'Duplicate recording {dest}')
        seen.add(dest)
        dest.write_bytes(data)


def slug(value):
    return re.sub('[^a-z0-9]', '', value.lower())


def save_words(n, base, out):
    images = {}
    sound = {}
    for name, data in members(only(base, FLASH[n] + '*'), ['.mp3', '.pdf']):
        if name.endswith('.pdf'):
            images[Path(name).stem.split('_')[-1].lower()] = data
        else:
            match = re.search(rf'Edition {n}_Unit (\d)_Flashcard Audio_(.+)\.mp3$', name)
            if not match:
                raise ValueError(name)
            key = (int(match[1]), slug(match[2]))
            if key in sound:
                raise ValueError(f'Duplicate flashcard recording {name}')
            sound[key] = data
    with pdf.PdfDocument(images['wordcards']) as labels, pdf.PdfDocument(images['flashcards']) as art:
        if not len(art) == len(labels) == NUMBERS[n]:
            raise ValueError('Wrong flashcard source')
        words = []
        for index in range(1, len(labels) + 1):
            u = max(j for j, start in enumerate(FIRST[n]) if index >= start)
            word = re.sub(r'^\d+ +', '', text(labels[index - 1]).split('2025')[-1].strip())
            # Some audio filenames use an alternate spelling, and journey cards
            # 21–28 of Level 4 live inside the publisher's Unit 2 audio folder.
            name = {
                1: {33: 'grandfather', 34: 'grandmother', 43: 'foot'},
                2: {42: 'playbasketball', 43: 'readacomicbook'},
                4: {
                    26: 'railwaytrainstation',
                    33: 'hill',
                    34: 'land',
                    38: 'wood',
                    57: 'surf',
                    66: 'instrument',
                    81: 'fivepastafterthree',
                    82: 'tenpastafterthree',
                    83: 'quarterpastafterthree',
                    84: 'twentypastafterthree',
                    85: 'twentyfivepastafterthree',
                    88: 'quartertofour',
                    111: 'businessmanwoman',
                    165: 'land',
                    174: 'snacks',
                    179: 'pizza',
                },
            }.get(n, {}).get(index, slug(word))
            if word == 'café':
                name = 'cafe'
            if n == 2 and word == 'exciting':
                name = 'excited'
            source = (2 if n == 4 and 21 <= index <= 28 else u, name)
            if source not in sound:
                raise ValueError(f'Check {n}/{u} card {index}: {word} {source}')
            assets = folder(out, u) / 'cards'
            recording = sound.pop(source)
            if index not in LOCAL[n]:
                (assets / f'{index}.mp3').write_bytes(recording)
            render(
                art[index - 1],
                assets / f'{index}.jpg',
                860,
                (0.105, 0.095, 0.895, 0.90),
                portrait_tab=n >= 3 and u == 0,
            )
            words.append(word)
        if sound:
            raise ValueError(f'Unused words {list(sound)}')
    return words


def save_videos(n, base, out):
    roles = {
        'story': 'story',
        'unit opener': 'intro',
        'language practice 1': 'grammar1',
        'language practice 2': 'grammar2',
        'vocabulary 1': 'vocab1',
        'vocabulary 2': 'vocab2',
        'cross-curricular': 'world',
        'brain break': 'break',
    }
    for path, data in members(only(base, FILMS[n] + '*'), ['.mp4', '.vtt']):
        match = re.search(rf'Edition {n}_U(\d)_(.+)\.(mp4|vtt)$', path, re.IGNORECASE)
        if not match:
            continue
        unit, title, ext = int(match[1]), match[2].lower(), match[3]
        if 'karaoke' in title:
            continue
        role = next((v for k, v in roles.items() if title.startswith(k)), None)
        if not role:
            raise ValueError(path)
        target = folder(out, unit) / 'videos' / f'{role}.{ext}'
        if target.exists():
            raise ValueError(f'Duplicate film {path}')
        target.write_bytes(data)
    for u in range(10):
        directory = folder(out, u) / 'videos'
        if {f.stem for f in directory.glob('*.mp4')} != {f.stem for f in directory.glob('*.vtt')}:
            raise ValueError(f'Caption mismatch: level {n} unit {u}')


def export_media(n, base, out):
    for u in range(10):
        for sub in ['audio', 'videos', 'pages', 'cards', 'docs']:
            (folder(out, u) / sub).mkdir(parents=True, exist_ok=True)
    save_tracks(n, base, out)
    labels = save_words(n, base, out)
    save_videos(n, base, out)
    save_pages(n, base, out)
    save_supplements(n, base, out)
    return labels


def contents(path, nested, prefix='', depth=0):
    for key, data in members(path, ['.pdf', '.mp3', '.zip']):
        if key.endswith('.zip'):
            if depth < 3 and nested(key):
                yield from contents(io.BytesIO(data), nested, prefix + key + '/', depth + 1)
        else:
            yield prefix + key, data


def save_supplements(n, base, out):
    """Export student sheets only. Answer keys and archive names never enter the app."""
    source = only(base, TESTS[n] + '*')
    for key, data in contents(source, lambda s: 'Extension' in s):
        if 'extension' not in key.lower() or re.search('answer|_ak| ak[.]', key, re.IGNORECASE):
            continue
        span = re.search(r'(?:Review (?:Units |U)?)([147])-([369])', key, re.IGNORECASE)
        unit = re.search(
            r'(?:Unit |_)U?(\d)(?:_| )', Path(key).name.replace(f'Edition {n}_', 'Edition_'), re.IGNORECASE
        )
        if not span:
            unit = re.search(
                r'(?:Unit |[_/]U)0?(\d)\b(?=[^0-9]|$)',
                key.replace('_', '/').replace('Unit/', 'Unit '),
                re.IGNORECASE,
            )
        if not span and not unit:
            raise ValueError(f'Cannot identify test: {key}')
        u = int(span[2] if span else unit[1])
        name = 'review' if span else 'test'
        target = folder(out, u)
        if key.lower().endswith('.pdf'):
            file = target / 'docs' / f'{name}.pdf'
            if file.exists():
                raise ValueError(f'Duplicate test: {key}')
            file.write_bytes(data)
            with pdf.PdfDocument(data) as doc:
                for j, page in enumerate(doc, 1):
                    render(page, target / 'pages' / f'{name}-{j}.jpg', 1360)
        elif key.lower().endswith('.mp3'):
            file = target / 'audio' / f'{name}.mp3'
            if file.exists():
                raise ValueError(f'Duplicate test audio: {key}')
            file.write_bytes(data)
    for u in range(1, 10):
        for name in ['test'] + (['review'] if u % 3 == 0 else []):
            for rel in [f'docs/{name}.pdf', f'audio/{name}.mp3', f'pages/{name}-1.jpg']:
                if not (folder(out, u) / rel).is_file():
                    raise ValueError(f'Incomplete Level {n} U{u} {rel}')

    home = only(base, '*家庭*zip')
    (raw,) = [data for name, data in members(home, ['.pdf']) if name.endswith('Home Booklet.pdf')]
    with pdf.PdfDocument(raw) as book:
        for u in range(1, 10):
            target = folder(out, u)
            with pdf.PdfDocument.new() as doc:
                doc.import_pages(book, pages=[2 * u - 1, 2 * u])
                doc.save(target / 'docs/home.pdf')
            for j in (0, 1):
                render(book[2 * u - 1 + j], target / 'pages' / f'home-{j + 1}.jpg', 1200)

    packs = {
        1: ['单词默写', '语法填空', '任务闯关', '听说读写', '文化拓展'],
        2: ['词汇句型'],
        3: ['单词配套', '语法填空', '主题闯关', '听说读写', '文化拓展'],
        4: ['*4听说读写'],
    }
    for pattern in packs[n]:
        archive = only(base, pattern + '*.zip')
        for key, data in contents(archive, lambda s: 'Festivals' not in s):
            if re.search(r'Answer|Introduction|How to play|Festivals|_AK\b', key, re.IGNORECASE):
                continue
            unit = re.search(r'Unit[ _]0?([1-9])(?=$|\D)', key, re.IGNORECASE)
            if not unit:
                continue
            u = int(unit[1])
            label = next(
                (
                    code
                    for pat, code in [
                        ('vocabulary', 'vocab'),
                        ('grammar', 'grammar'),
                        ('mission', 'mission'),
                        ('culture', 'culture'),
                        ('skills', 'skills'),
                    ]
                    if pat in key.lower()
                ),
                None,
            )
            if label is None:
                continue
            tag = re.search(r'(Vocabulary|Grammar)[ _]([12])', key, re.IGNORECASE)
            if tag:
                label += tag[2]
            if label == 'skills' and n in (1, 2, 4):
                if n == 4:
                    label += '-listen' if 'Listening' in key else '-read'
                else:
                    skill = re.search(r'(Listening|Reading|Writing|Speaking) Worksheet', key)
                    if not skill:
                        raise ValueError(key)
                    label += '-' + skill[1].lower()
            target = folder(out, u)
            if key.lower().endswith('.pdf'):
                file = target / 'docs' / f'{label}.pdf'
            else:
                number = re.search(r'Audio (\d+)', key)
                file = target / 'audio' / f'{label}-{number[1] if number else 1}.mp3'
            if file.exists():
                if file.read_bytes() != data:
                    raise ValueError(f'Conflicting worksheets: {n} U{u} {key}')
            else:
                file.write_bytes(data)
