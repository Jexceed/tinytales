"""Build the interactive, page-aligned lessons for Power Up 1–4."""

import json
import random
import re
import shutil
from collections import defaultdict
from pathlib import Path

import pypdfium2 as pdf
from materials import (
    ANSWER,
    FIRST,
    LOCAL,
    NUMBERS,
    SECOND,
    STARTS,
    folder,
    members,
    only,
    pages,
    render,
)

DATA = Path(__file__).resolve().parent
VIDEOS = {
    'intro': (0, '走进单元', '先看场景，想想这个单元会用到哪些词。'),
    'vocab1': (1, '词汇韵律', '边听边指图，跟着节奏说出刚学的词。'),
    'story': (2, '动画故事', '看故事，听清人物在说什么。'),
    'grammar1': (3, '句型动画', '听一听他们怎么说，挑一句模仿。'),
    'vocab2': (4, '单元歌曲', '听歌词，找到本课的词，再跟着唱。'),
    'grammar2': (5, '对话示范', '跟着角色说一遍，再换一个词试试。'),
    'world': (6, '探索短片', '仔细看画面，找出一个新发现。'),
    'break': (7, '课间活动', '看看短片，跟着听懂的指令做一做。'),
}
WELCOME = {
    1: [('hello', '你好'), ('red', '红色'), ('blue', '蓝色'), ('six', '六'), ('ten', '十')],
    2: [('name', '名字'), ('live', '居住'), ('farm', '农场'), ('family', '家人'), ('sister', '姐妹')],
    3: [('circus', '马戏团'), ('school', '学校'), ('friend', '朋友'), ('science', '科学'), ('home', '家')],
    4: [('tour', '巡演'), ('film', '电影'), ('director', '导演'), ('show', '演出'), ('acrobat', '杂技演员')],
}
APPENDIX = {
    1: ['数字与字母'],
    2: ['二十一到一百'],
    3: [
        '疑问词与过去的能力',
        '定语从句与过去式',
        '需要与动作方式',
        '副词比较与建议',
        '建议与义务',
        '动作方式和计划',
        '移动和感受',
        '不规则动词',
    ],
    4: [
        '可能性与不定代词',
        '过去式与程度',
        '经历与完成时',
        '过去进行时与因果',
        '附加问句',
        '过去分词与用途',
        '时态与感官',
        '不规则动词',
    ],
}
SHEETS = {
    'vocab': '词汇',
    'vocab1': '词汇一',
    'vocab2': '词汇二',
    'grammar': '语法',
    'grammar1': '语法一',
    'grammar2': '语法二',
    'culture': '文化',
    'mission': '单元任务',
    'skills': '综合技能',
    'skills-listening': '听力',
    'skills-speaking': '口语',
    'skills-writing': '写作',
    'skills-reading': '阅读',
    'skills-listen': '听说',
    'skills-read': '读写',
    'home': '家庭活动',
}


def read_data(file):
    result = {}
    for line in (DATA / file).read_text().splitlines():
        if not line or line.startswith('#'):
            continue
        key, *row = line.split('|')
        if key in result:
            raise ValueError(f'Duplicate row in {file}: {key}')
        result[key] = row
    return result


def answer_columns(doc):
    """Read printed columns, independent of PDF object order and continuation breaks."""
    for i, page in enumerate(doc, 1):
        width, height = page.get_size()
        tp = page.get_textpage()
        try:
            for col in range(2):
                block = tp.get_text_bounded(
                    left=col * width / 2, right=(col + 1) * width / 2, bottom=height * 0.032, top=height * 0.968
                ).replace('\r', '')
                # Some PDFs put the running page number before the first text
                # object. Drop only the first such number, not activity numbers.
                leading = True
                for line in block.splitlines():
                    line = line.strip()
                    if not line or line.startswith(('©', 'Activity Book Answer Key', 'Book Answer Key')):
                        continue
                    if leading and col == 0 and line == str(i):
                        leading = False
                        continue
                    leading = False
                    if not re.match(r'^(Unit [0-9]|Review Units)', line):
                        yield line
        finally:
            tp.close()


def answer_note(n, page, body):
    if (n, page) == (2, 50):
        body = body.replace('Look at match the machine', 'Look and match the machine')
    # Do not show a long, open board game's teacher rules as a correct answer.
    if n in (1, 3) and page in (17, 29, 41, 55, 67, 79, 93, 105, 117) and 'Play the game' in body:
        return ''
    # These instructions include real results. Translate the instruction only:
    # deleting everything after "Learners draw" destroys the answer.
    for pattern, replacement in [
        (r'Learners work in pairs\. They look at Activity 3.*?e\.g\.', '两人轮流指图问答。示范回答'),
        (r'Learners play the game in pairs\..*?swap roles\.', '一个人做动作，另一个人说出动作，再交换角色。'),
        (r'Learners act out their conversations from Activity 3 in pairs\.', '和同伴表演第三项的对话。'),
        (r'Learners make their own crowns\.', '按步骤做自己的王冠。'),
        (r'\(Some learners may say.*?\)', '（理由合理即可。）'),
        (r'Note:\s*The answers learners find.*?source\.', '数据会随资料来源变化。'),
        (r'Learners find answers from online sources\.', '按自己查到的资料回答。'),
        (r'\(learners should leave its head white\)', '（头部留白）'),
        (r'Learners complete the questions with Will.*?won’t\.', '用 Will 补全问句，按自己的情况回答。'),
        (r'Note:\s*After doing the matching activity.*?time\)', '配好对后，可以用 so 连接两句话。'),
        (
            r'\(possible sentences, depending on where learners draw the symbols\)',
            '（按符号位置给出的一种示范）',
        ),
        (r'\((?:possible|suggested|sample) (?:answers?|questions?|sentences?|differences?)\)', '（示例）'),
        (r"\(learners[’'] own sentences\)", '（自己造句）'),
        (
            r"learner(?:s[’']?|[’']s) own (?:answers?|ideas?|drawings?|sentences?|work|questions?|countries|performances|stories)(?: and (?:answers|drawings))?\.?",
            '自由作答',
        ),
        (r'Note: fast finishers could see if they can find any other words', '还可以试试找出其他单词。'),
        (r'Learners draw lines(?: between)?:?', '连线'),
        (r'Learners draw ', '画出 '),
        (r'Learners circle:? ', '圈出 '),
        (r'Learners colour:? ', '涂色 '),
        (r'Learners (?:tick the pictures of|✓) ', '勾选 '),
        (r'(?:possible|suggested) answers?:', '示例'),
        (r'answers? vary\.?', '自由作答'),
    ]:
        body = re.sub(pattern.replace(' ', r'\s+'), replacement, body, flags=re.IGNORECASE | re.DOTALL)
    return re.sub(r'\n{2,}', '\n', body).strip()


def keys(n, base):
    path = only(base, ANSWER[n] + '*')
    data = (
        path.read_bytes()
        if path.suffix == '.pdf'
        else next(data for name, data in members(path, ['.pdf']) if 'Answer Key' in name)
    )
    with pdf.PdfDocument(data) as doc:
        parts = re.split(r'(?m)^Page\s+(\d+)\s*\n', '\n'.join(answer_columns(doc)))
    text = defaultdict(list)
    last = 0
    for page, block in zip(parts[1::2], parts[2::2]):
        p = int(page)
        if p < last:
            raise ValueError(f'Answer key order for level {n}: {last} then {p}')
        last = p
        text[p].append(block.strip())
    if len(text) != (100 if n == 2 else 108):
        raise ValueError(f'Level {n}: unexpected answer key coverage {len(text)}')
    return {p: body for p, blocks in text.items() if (body := answer_note(n, p, '\n'.join(blocks)))}


def scripts(n, base):
    """Extract concise English transcripts per PB/AB track from the publisher's audioscripts."""
    found = [p for p in sorted(base.iterdir()) if any(k in p.name for k in ('台词', '文本', '文稿'))]
    if len(found) != 1:
        return {}
    result = {}
    for name, data in members(found[0], ['.pdf']):
        low = name.lower()
        if 'pupil' not in low and 'activity' not in low:
            continue
        kind = 'ab' if 'activity' in low else 'pb'
        with pdf.PdfDocument(data) as doc:
            text = '\n'.join(p.get_textpage().get_text_bounded().replace('\r', '') for p in doc)
        parts = re.split(r'(?m)^Track\s+(\d+\.\d+)\b[^\n]*\n?', text)
        for num, body in zip(parts[1::2], parts[2::2]):
            # L1 prints the same heading twice for two different recordings.
            # Preserve both: animal babies / farm presentation and Ben's
            # equipment / sport pictures / choosing a reply. L2 PB 2.02 really
            # is the same classroom dialogue twice, so retain the first copy.
            if (kind, num) in result:
                if (n, kind, num) == (2, 'pb', '2.02'):
                    continue
                if (n, kind, num) not in ((1, 'pb', '3.16'), (1, 'ab', '7.04'), (1, 'ab', '7.05')):
                    raise ValueError(f'Unexpected duplicate transcript: {n} {kind} {num}')
                num = {'3.16': '3.17', '7.04': '7.05', '7.05': '7.06'}[num]
                if (kind, num) in result:
                    raise ValueError(f'Conflicting transcript: {n} {kind} {num}')
            clean = re.sub(r'©\s*Cambridge[^\n]*|\bSecond Edition\b|\bAudioscripts\b', '', body)
            clean = re.sub(
                r'(?m)^[ \t]*(?:(?:Unit|Review Units|Page)\s+\d+[^\n]*|(?:Activity|Pupil[’\']s) Book)[ \t]*$',
                '',
                clean,
            )
            clean = re.sub(r'\s+', ' ', clean).strip()
            if clean:
                result[kind, num] = clean[:280]
    return result


def lexicon(n, labels):
    bank = {}
    for s in (DATA / 'words.tsv').read_text().splitlines():
        level, idx, term, meaning = s.split('\t')
        if int(level) != n:
            continue
        i = int(idx)
        if re.sub(r'^\d+ +', '', labels[i - 1]).strip() != term:
            raise ValueError(f'Check picture / word order: {n} card {i}')
        u = max(j for j, start in enumerate(FIRST[n]) if i >= start)
        word = (
            term.split(' / ')[0]
            .replace('’', "'")
            .replace('(s)', '')
            .replace(' (v)', '')
            .replace(' (n)', '')
            .replace('(a) ', 'a ')
            .replace('piece (of pizza)', 'piece of pizza')
        )
        if word == 'fog':
            meaning = '雾'
        group = 'people' if not u else ('vocab2' if i >= SECOND[n][u] else 'vocab1')
        bank[i] = {
            'id': f'l{n}-fc{i}',
            'number': i,
            'group': group,
            'word': word,
            'zh': meaning,
            'image': f'cards/{i}.jpg',
            'audio': None if i in LOCAL[n] else f'cards/{i}.mp3',
        }
    if len(bank) != NUMBERS[n]:
        raise ValueError('Incomplete vocabulary')
    return bank


def track_map(n, u, source, directory, transcripts):
    counts, ab = source
    mapping = defaultdict(list)

    def tracks(kind):
        def key(file):
            return tuple(map(int, file.stem.split('-')[1].split('.')))

        return sorted((directory / 'audio').glob(kind + '-*.mp3'), key=key)

    for kind, assigned in [
        ('pb', [STARTS[u] + i for i, count in enumerate(counts) for _ in range(int(count))]),
        ('ab', [int(p) for p in ab.split()]),
    ]:
        files = tracks(kind)
        if len(files) != len(assigned):
            raise ValueError(f'Check tracks: {n}/{u}/{kind}: {len(files)} vs {len(assigned)}')
        for p, file in zip(assigned, files):
            tag = file.stem.split('-')[1]
            script = transcripts.get((kind, tag))
            # Level 2 AB 107 prints 9.01 for both passes. The media and script
            # have two files, so their numbers run one ahead from here on.
            label = tag
            if (n, u, kind) == (2, 9, 'ab'):
                label = {
                    '9.01': '9.01',
                    '9.02': '9.01',
                    '9.03': '9.02',
                    '9.04': '9.03',
                    '9.05': '9.04',
                    '9.06': '9.05',
                }[tag]
            entry = {
                'id': file.stem,
                'file': 'audio/' + file.name,
                'titleZh': label,
                'titleEn': 'Track ' + label,
            }
            if label == '9.01' and label != tag:
                entry.update(titleZh=label + ' 再听', titleEn='Track ' + label + ' (repeat)')
            if script:
                entry['scriptEn'] = script
            mapping[kind, p].append(entry)
    if u:
        # All 36 song pages print the vocal and its accompaniment as a pair.
        # Level 1 transcribes the latter as "[music playing]". A third track
        # belongs to a different activity and must not be labelled karaoke.
        song = mapping['pb', STARTS[u] + 4]
        if len(song) < 2 or (song[1].get('scriptEn') or '').strip() not in ('', '[music playing]'):
            raise ValueError(f'Check song pair: {n}/{u}')
        for track, zh, en in zip(song[:2], ['原唱', '伴奏'], ['Song', 'Karaoke']):
            track['titleZh'] += ' ' + zh
            track['titleEn'] += ' (' + en + ')'
        song[1].pop('scriptEn', None)
    return mapping


def activity(id, kind, title, zh, guide, **kwargs):
    return dict(id=id, type=kind, titleEn=title, titleZh=zh, lilyGuideZh=guide, **kwargs)


def study(id, book, p, guide, areas, hotspots, tracks, review=None, *, track_parts=None, **extra):
    title = {
        'pb': ('Pupil’s Book', '课本'),
        'ab': ('Activity Book', '练习册'),
        'test': ('Unit test', '单元测验'),
        'review': ('Review test', '阶段测验'),
    }[book]
    lesson = id + book + str(p)
    parts = []
    # pages-N.json has one entry per print page:
    #   [activities, point targets, optional one-based activity for each recording].
    # Each activity is [top %, bottom %, instruction in Chinese, optional autoplay].
    # Ranges can overlap when a task explicitly needs an earlier picture or text.
    # The binding is independent of the words chosen for a child's instructions.
    if track_parts is None:
        if len(areas) > 1 and tracks:
            raise ValueError(f'Missing recording assignments on {lesson}')
        track_parts = [1] * len(tracks)
    if len(track_parts) != len(tracks) or any(i < 1 or i > len(areas) for i in track_parts):
        raise ValueError(f'Invalid recording assignments on {lesson}')
    bypart = defaultdict(list)
    for track, number in zip(tracks, track_parts):
        bypart[number - 1].append(track['id'])
    for j, (top, end, action, *flags) in enumerate(areas):
        assigned = bypart[j]
        auto = flags[0] if flags else False
        if len(flags) > 1 or type(auto) is not bool or (auto and len(assigned) != 1):
            raise ValueError(f'Check prompt or autoplay for {lesson}, activity {j + 1}')
        if not action.strip() or re.search(r'[A-Za-z]', action):
            raise ValueError(f'Expected Mandarin directions for {lesson}, activity {j + 1}')
        parts.append(
            {
                'id': f'{lesson}-s{j}',
                'top': top,
                'bottom': end,
                'actionZh': action,
                'trackIDs': assigned,
                'autoplay': auto,
            }
        )
    name = f'{book}-{p:03}' if book in ('pb', 'ab') else f'{book}-{p}'
    return activity(
        lesson,
        'studyPage',
        f'{title[0]} · {p}',
        f'{title[1]} {p}',
        guide,
        pageImages=[f'pages/{name}.jpg'],
        audioTracks=tracks,
        studyParts=parts,
        hotspots=hotspots,
        reviewText=review,
        **extra,
    )


def exercise(label):
    a = re.fullmatch(r'([^\[]*)\[([^/]+)/([^\]]+)\](.*)', label)
    if not a:
        raise ValueError(label)
    left, yes, no, right = a.groups()
    return left + yes + right, left + '____' + right, yes, no


def choose(id, title, questions, guide='先自己选一选，答对后再读一遍。', reference=None):
    items = []
    rng = random.Random(id)
    positions = [rng.randrange(2) for _ in questions]
    if len(positions) > 2 and len(set(positions)) == 1:
        positions[rng.randrange(len(positions))] = 1 - positions[0]
    for j, (cue, english, correct, other, feedback) in enumerate(questions):
        idx = positions[j]
        items.append(
            {
                'id': f'{id}-i{j}',
                'promptZh': cue,
                'promptEn': english,
                'options': [other, correct] if idx else [correct, other],
                'correctIndex': idx,
                'feedbackZh': feedback,
            }
        )
    return activity(
        id,
        'officialActivity',
        'Choose and check',
        title,
        guide,
        activityMode='chooseNumber',
        referenceImage=reference,
        items=items,
    )


# Some stories run onto the next speaking page. Crop before its new
# instructions, but retain the continuation when returning to the text.
CONTINUATIONS = {
    (4, 38): (25.6, '比赛经历让小球员有了什么变化？/more confident/more afraid'),
    (4, 90): (21.0, '故事结尾，国王摔倒时什么打滑了？/his new sandal/his crown'),
    (4, 102): (26.0, '宇航员修理引擎时，孩子们要留意什么？/the screen/the food'),
}


def comprehension(id, title, question, source, level, page, position):
    questions = [question]
    extra = CONTINUATIONS.get((level, page))
    if extra:
        questions.append(extra[1])
    rows = [(q, '', a, b, '选对了！' + a) for q, a, b in (text.split('/') for text in questions)]
    card = choose(
        id,
        title,
        rows,
        '读完两页的故事，再从原文里找答案。' if extra else '回到画面和原文中找依据。',
        source['pageImages'][0],
    )
    if extra:
        next_page = f'pages/pb-{page + 1:03}.jpg'
        card['previewImages'] = [next_page]
        card['pageRegions'] = [{'image': next_page, 'top': 0, 'bottom': extra[0]}]
    # Cross-curricular pages usually start with the video soundtrack,
    # followed by the reading. Never play the next exercise as a story.
    tracks = source['audioTracks']
    if tracks:
        card['audioTracks'] = [tracks[1 if position == 6 and len(tracks) > 1 else 0]]
    return card


def grammar(id, title, problems):
    rows = []
    for phrase in problems:
        full, cue, word, other = exercise(phrase)
        rows.append(('怎样补全这句话？', cue, word, other, full))
    return choose(id, title, rows, '先把句子读一遍，再选合适的词。')


def build(id, title, problems):
    result = []
    for j, s in enumerate(problems):
        phrase = exercise(s)[0]
        result.append(
            {
                'id': f'{id}-s{j}',
                'sentenceEn': phrase,
                'words': phrase[:-1].split(),
                'punctuation': phrase[-1],
                'hintZh': title + '，先找句子的开头。',
            }
        )
    return activity(
        id,
        'sentenceBuild',
        'Build and say',
        '组句练习',
        '排好词块，或者用键盘写出整句话。',
        sentenceItems=result,
    )


def speak(id, title, question, reply):
    return activity(
        id,
        'rolePlayMission',
        'Your turn',
        title,
        '先听问题，再用自己的话回答。录好后可以回听。',
        replyTurns=[{'questionEn': question, 'sampleEn': reply}],
    )


def read(id, title, items):
    return activity(
        id, 'readAloud', 'Listen and read', title, '先听再跟读，试着回听自己的声音。', readItems=items
    )


def read_sentences(id, examples):
    return read(
        id,
        '句子跟读',
        [
            {'id': id + '-r' + str(j), 'kind': 'sentence', 'sentenceEn': exercise(s)[0], 'meaningZh': meaning}
            for j, (s, meaning) in enumerate(examples)
        ],
    )


def word_cards(id, title, words, pictures=True):
    cards = []
    # Keep the word tabs within the single-screen lesson even for longer phrases.
    for first in range(0, len(words), 6):
        items = [
            {
                'id': id + '-read-' + w['id'],
                'kind': 'word',
                'sentenceEn': w['word'],
                'meaningZh': w['zh'],
                'image': w['image'],
                'audio': w['audio'],
            }
            for w in words[first : first + 6]
        ]
        cards.append(read(id + f'-read{first}', title, items))
    # Four pictures with the real word recording. No character-name or voice quiz.
    if pictures and len(words) >= 4:
        items = []
        for j, w in enumerate(words):
            rnd = random.Random(id + w['id'])

            # Don't ask children to distinguish synonyms by their pictures.
            def concept(word):
                name = word['word']
                return {'father': 'dad', 'mother': 'mum', 'frightened': 'afraid'}.get(name, name)

            choices = [w]
            for other in rnd.sample(words, len(words)):
                if all(concept(other) != concept(x) and other['zh'] != x['zh'] for x in choices):
                    choices.append(other)
                if len(choices) == 4:
                    break
            if len(choices) != 4:
                raise ValueError('Need four distinct picture choices: ' + w['word'])
            rnd.shuffle(choices)
            items.append(
                {
                    'id': id + '-hear-' + w['id'],
                    'promptEn': w['word'],
                    'wordAudio': w['audio'],
                    'promptZh': '听到的是哪一幅图？',
                    'options': [x['word'] for x in choices],
                    'optionImages': [x['image'] for x in choices],
                    'correctIndex': choices.index(w),
                    'feedbackZh': w['zh'],
                }
            )
        cards.append(
            activity(
                id + '-hear',
                'officialActivity',
                'Listen and find',
                '听词选图',
                '听一个词或短语，选出对应的图。',
                activityMode='listenAndSay',
                items=items,
            )
        )
    spells = [w for w in words if re.fullmatch('[A-Za-z][A-Za-z-]{1,12}', w['word'])]
    # Multi-word headwords use whole word tiles. Do not ask the child to
    # enter spaces as letters or select punctuation as a separate tile.
    phrases = [w for w in words if len(w['word'].split()) > 1]
    if spells:
        items = [
            {
                'id': id + '-spell-' + w['id'],
                'word': w['word'],
                'hintZh': w['zh'],
                'image': w['image'],
                'audio': w['audio'],
            }
            for w in spells
        ]
        cards.append(
            activity(
                id + '-spell',
                'wordSpell',
                'Spell the words',
                '听音拼词',
                '听清楚单词，按顺序选字母或用键盘拼写。',
                spellItems=items,
            )
        )
    if phrases:
        items = [
            {
                'id': id + '-phrase-' + w['id'],
                'sentenceEn': w['word'],
                'words': w['word'].split(),
                'punctuation': '',
                'hintZh': '看图听音，排出短语。' + w['zh'],
                'image': w['image'],
                'audio': w['audio'],
            }
            for w in phrases
        ]
        cards.append(
            activity(
                id + '-phrases',
                'sentenceBuild',
                'Build a phrase',
                '短语组词',
                '听一听，再按顺序选择词块，组成图里的短语。',
                sentenceItems=items,
            )
        )
    return cards


def paper(card, name, label, preview=None):
    card.update(
        printablePdf='docs/' + name + '.pdf',
        paperGuideZh=(
            f'这是配套的「{label}加练单」（独立于当前练习册页），可以打开打印或选做一题。'
            if preview
            else f'可以打开{label}资料，选一项试试。也可以只做屏幕上的练习。'
        ),
    )
    if preview:
        card['paperImage'] = preview


LISTENING_TASKS = {
    (3, 34): (3, 'Listen. Write the words.'),
    (3, 72): (2, 'Listen. Write the words.'),
    (3, 86): (2, 'Listen and say the word.'),
    (3, 110): (2, 'Listen and write.'),
    **{(4, p): (2, 'Listen and write the words.') for p in (10, 34, 60, 72, 110)},
}


# Only these printed exercises need a different page of the SAME test.
# L1 review 7–9 says Activity 5 (the beach), but the dialogue refers to
# the living room in Activity 7 on page 5. Do not edit the original PDF.
EXAM_SOURCES = {'1.4.test.4': 3, '1.9.review.6': 5, '2.5.test.4': 3, '3.2.test.5': 4}


# These six listening pages start with a task to finish before pressing play.
LISTEN_AFTER_WRITING = {
    '1.1.test.1',
    '1.3.test.1',
    '1.6.test.1',
    '1.8.test.1',
    '3.1.test.1',
    '3.2.test.2',
}


def extra_cards(prefix, directory, exam, key, directions):
    result = []
    files = sorted((directory / 'pages').glob(exam + '-*.jpg'))
    with pdf.PdfDocument(directory / 'docs' / f'{exam}.pdf') as doc:
        printed = [pdf_text(p) for p in doc]
        # "listen to music" can also appear in a word bank.
        tracks = [
            j
            for j, text in enumerate(printed, 1)
            if re.search(r'\b[Ll]isten (?:and|again|to the recording)', text)
        ]
    if len(printed) != len(files) or len(tracks) != 1:
        raise ValueError(f'Check page count and listening task for {key}.{exam}: {tracks}')
    track = tracks[0]
    for j in range(1, len(files) + 1):
        audio = (
            [{'id': exam, 'titleEn': 'Listening', 'titleZh': '测验原声', 'file': f'audio/{exam}.mp3'}]
            if j == track
            else []
        )
        page_key = f'{key}.{exam}.{j}'
        instruction, *questions = directions.pop(page_key)
        exercise_area = [0, 100, instruction]
        if audio and page_key not in LISTEN_AFTER_WRITING:
            exercise_area.append(True)
        page = study(
            prefix,
            exam,
            j,
            '按卷面顺序口头作答，写字和画线可在纸上选做。',
            [exercise_area],
            [],
            audio,
        )
        oral = re.search(r"teacher[’']s\s+questions", printed[j - 1], re.IGNORECASE)
        if (
            not instruction
            or len(questions) != (2 if oral else 0)
            or (('听' in instruction and not oral) != bool(audio))
        ):
            raise ValueError(f'Check listening or speaking instructions for {page_key}')
        part = page['studyParts'][0]
        if questions:
            part['questionsEn'] = questions
        if page_key in EXAM_SOURCES:
            page['examSourcePage'] = EXAM_SOURCES[page_key]
        paper(page, exam, '测验')
        result.append(page)
    return result


def pdf_text(page):
    tp = page.get_textpage()
    text = tp.get_text_bounded()
    tp.close()
    return text


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + '\n')


# Keep card IDs for bookmarks. Give only substantively changed tasks new
# record keys, so a saved answer cannot silently solve a different question.
REVISED_ITEMS = {
    'L1-unit-05-p59-grammar-i1',
    'L2-unit-05-p59-grammar-i0',
    'L2-unit-05-p59-read-r0',
    'L2-unit-05-p59-build-s0',
    *(
        f'L{level}-unit-{u:02}-p{STARTS[u] + offset}-detail-i0'
        for level, u, offset in [
            (1, 2, 8),
            (1, 4, 6),
            (1, 8, 8),
            (3, 1, 8),
            (3, 3, 8),
            (3, 9, 8),
            (4, 1, 6),
            (4, 2, 8),
            (4, 4, 6),
            (4, 6, 8),
            (4, 8, 8),
        ]
    ),
}


def independent_exercise(id, title, examples):
    card = grammar(id, title, examples)
    for item in card['items']:
        item['id'] += '-transfer'
    return card


def compile_level(n, base, out, labels):
    index = read_data('units.psv')
    patterns = read_data('grammar.psv')
    exercises = read_data('review.psv')
    directions = {k: v for k, v in read_data('exams.psv').items() if k.startswith(f'{n}.')}
    discussions = read_data('speaking.psv')
    sheets = {k: v for k, v in read_data('worksheets.psv').items() if k.startswith(f'{n}.')}
    pages_index = json.loads((DATA / f'pages-{n}.json').read_text())
    glossary = lexicon(n, labels)
    answers = keys(n, base)
    transcripts = scripts(n, base)
    audio_index = read_data('tracks.psv')
    course = f'powerup-{n}'
    summaries = []
    for u in range(10):
        unitid = f'unit-{u:02}'
        key = f'{n}.{u}'
        name, zh, v1, v2, g1, g2, world, culture, story, mission, q, r, dialogue, reading, fact = index[key]
        directory = folder(out, u)
        perpage = track_map(n, u, audio_index[key], directory, transcripts)
        video = sorted(x.stem for x in (directory / 'videos').glob('*.mp4'))
        examples = [patterns[f'{key}.{i}'] for i in range(1, 5)]
        practice = [phrase for phrase, _ in examples]
        prompts = discussions.get(key, [])
        start = FIRST[n][u]
        end = FIRST[n][u + 1] if u < 9 else NUMBERS[n] + 1
        vocab = [glossary[i] for i in range(start, end)]
        one = [w for w in vocab if w['group'] == 'vocab1']
        two = [w for w in vocab if w['group'] == 'vocab2']
        s = 'L' + str(n) + '-' + unitid
        lessons = []
        stage = 'active_read_spell' if n <= 2 else 'short_phrases'
        for pos, p in enumerate(pages(n, u)):
            ident = s + f'-p{p}'
            cards = []
            if p >= 120:
                title = APPENDIX[n][p - 120]
            elif u == 0:
                title = [zh, '故事与介绍'][pos]
            elif pos >= 12:
                title = '阶段复习 · ' + ('词汇' if pos == 12 else '综合运用')
            else:
                title = [
                    zh,
                    v1,
                    '听懂故事',
                    g1,
                    v2,
                    g2,
                    world,
                    culture,
                    story,
                    '说一说，写一写',
                    '综合练习',
                    mission,
                ][pos]
            intro = '这一课，我们一起练习' + title + '。'
            for role in video:
                offset, label, guide = VIDEOS[role]
                if (offset if u else int(role == 'story')) != pos:
                    continue
                cards.append(
                    activity(
                        ident + '-' + role,
                        'videoPlayer',
                        label,
                        label,
                        guide,
                        videoFile='videos/' + role + '.mp4',
                        vttFile='videos/' + role + '.vtt',
                    )
                )
            for book in ['pb', 'ab']:
                if book == 'ab' and p > 120:
                    continue
                areas, points, *assignments = pages_index[book][str(p)]
                spots = []
                for number, x, y in points:
                    w = glossary[number]
                    spots.append(
                        {
                            'id': ident + book + '-tap' + str(number),
                            'labelEn': w['word'],
                            'labelZh': w['zh'],
                            'x': x / 1000,
                            'y': y / 1000,
                            'radius': 0.045,
                            'audio': w['audio'],
                        }
                    )
                # The slim bar stays in view as the child changes tasks. A
                # question for a later quiz here would compete with the page.
                if all(top > 0 or bottom < 100 for top, bottom, *_ in areas):
                    guide = '想看前后内容时，点「看整页」。小字可以放大看。'
                elif len(areas) > 1:
                    guide = '点活动编号切换任务，点「听莉莉」听这一项怎么做。'
                else:
                    guide = '小字可以放大看。需要时点「听莉莉」听这页怎么做。'
                if book == 'ab' and p in answers:
                    guide = '先自己试一试，做完再点「核对本页答案」。'
                if book == 'ab' and pos == 0 and u:
                    guide = '学完这个单元，可以回到这里看看自己的进步。'
                if book == 'ab' and p == 120:
                    guide = '翻翻前面的课，挑出自己最喜欢的新词。'
                sc = study(
                    ident,
                    book,
                    p,
                    guide,
                    areas,
                    spots,
                    perpage.get((book, p), []),
                    answers.get(p) if book == 'ab' else None,
                    track_parts=assignments[0] if assignments else None,
                )
                # These exercises consist of just one short printed line.
                # Enlarge its meaning without displaying the song's answers.
                if book == 'pb' and (n, p) in LISTENING_TASKS:
                    number, cue = LISTENING_TASKS[n, p]
                    sc['studyParts'][number - 1]['listeningCueEn'] = cue
                if not u:
                    sc['cardIDs'] = [w['id'] for w in vocab]
                # The practice that follows the book is independently answerable.
                if book == 'pb':
                    cards.append(sc)
                    if u == 0:
                        if pos == 0:
                            welcome = [
                                {
                                    'id': f'{ident}-word{i}',
                                    'word': word,
                                    'zh': meaning,
                                    'image': None,
                                    'audio': None,
                                }
                                for i, (word, meaning) in enumerate(WELCOME[n])
                            ]
                            cards.extend(word_cards(ident, '开场词汇', welcome, pictures=False))
                            topic = ['姓名和年龄', '我的家人', '认识马戏团', '描述人物'][n - 1]
                            intro_quiz = grammar(ident + '-intro', topic, practice[:2])
                            if n == 2:
                                intro_quiz['items'][0]['id'] += '-parents'
                            cards.append(intro_quiz)
                            cards.append(speak(ident + '-talk', '我来介绍', q, r))
                        else:
                            cards.append(comprehension(ident + '-details', '听懂故事', dialogue, sc, n, p, pos))
                            cards.append(build(ident + '-build', g2, practice[2:]))
                            cards.append(read_sentences(ident + '-say', examples[2:]))
                    elif p >= 120:
                        if n < 3:
                            vals = (
                                [('twelve', '十二'), ('seventeen', '十七'), ('twenty', '二十')]
                                if n == 1
                                else [('twenty-one', '二十一'), ('forty', '四十'), ('a hundred', '一百')]
                            )
                            cards.append(
                                read(
                                    ident + '-say',
                                    '数字跟读',
                                    [
                                        {'id': ident + str(i), 'kind': 'word', 'sentenceEn': e, 'meaningZh': z}
                                        for i, (e, z) in enumerate(vals)
                                    ],
                                )
                            )
                        else:
                            cards.append(
                                independent_exercise(ident + '-grammar', '换个句子试试', exercises[f'{n}.{p}'])
                            )
                    elif pos in (0, 11):
                        if pos == 0:
                            talk = speak(ident + '-talk', '先聊一聊', q, r)
                            if (n, u) == (2, 5):
                                # The question explicitly refers to the three animal pictures.
                                part = sc['studyParts'][-1]
                                image = sc['pageImages'][0]
                                talk.update(
                                    previewImages=[image],
                                    pageRegions=[{'image': image, 'top': part['top'], 'bottom': part['bottom']}],
                                    lilyGuideZh='看看图中的三种动物，听问题，再说说你的想法。',
                                )
                            cards.append(talk)
                        else:
                            cards.append(build(ident + '-build', '单元回顾', [practice[1], practice[3]]))
                            cards.append(speak(ident + '-mission', mission, *prompts[4:]))
                    elif pos in (1, 4):
                        cards.extend(word_cards(ident, title, one if pos == 1 else two))
                    elif pos in (3, 5):
                        batch = practice[:2] if pos == 3 else practice[2:]
                        cards.append(read_sentences(ident + '-read', examples[:2] if pos == 3 else examples[2:]))
                        cards.append(grammar(ident + '-grammar', title, batch))
                        cards.append(build(ident + '-build', title, batch))
                    elif pos in (2, 6, 8):
                        cards.append(
                            comprehension(
                                ident + '-detail',
                                '听读小问答',
                                {2: dialogue, 6: fact, 8: reading}[pos],
                                sc,
                                n,
                                p,
                                pos,
                            )
                        )
                    elif pos == 7:
                        cards.append(speak(ident + '-talk', '介绍一个发现', *prompts[:2]))
                    elif pos == 9:
                        cards.append(speak(ident + '-talk', '我的想法', *prompts[2:4]))
                    elif pos == 10:
                        cards.append(independent_exercise(ident + '-check', '选词练习', exercises[key][:2]))
                    elif pos == 12:
                        collected = [
                            w
                            for w in glossary.values()
                            if FIRST[n][u - 2] <= w['number'] < end and len(w['word']) > 2
                        ]
                        mixed = random.Random(ident).sample(collected, 8)
                        # Paths are confined to the active unit. Include the earlier
                        # units' cards in the review so it also works offline.
                        for w in mixed:
                            source = max(j for j, start in enumerate(FIRST[n]) if w['number'] >= start)
                            if source != u:
                                for path in [w['image'], w['audio']]:
                                    if path:
                                        shutil.copyfile(folder(out, source) / path, directory / path)
                        cards.extend(word_cards(ident, '复习三个单元', mixed))
                    else:
                        review = [q for j in range(u - 2, u + 1) for q in exercises[f'{n}.{j}'][2:]]
                        cards.append(independent_exercise(ident + '-check', '句型挑战', review))
                else:
                    cards.append(sc)
            if u and pos == 10:
                cards.extend(extra_cards(ident, directory, 'test', key, directions))
            if u and pos == 13:
                cards.extend(extra_cards(ident, directory, 'review', key, directions))
            if u and pos == 11:
                home = activity(
                    ident + '-home',
                    'rolePlayMission',
                    'At home',
                    '家庭活动',
                    '看图说一说，也可以和家人一起玩。',
                    previewImages=['pages/home-1.jpg', 'pages/home-2.jpg'],
                    replyTurns=[{'questionEn': q, 'sampleEn': r}],
                )
                paper(home, 'home', '家庭活动')
                cards.append(home)
            for card in cards:
                for field in ('items', 'sentenceItems', 'readItems'):
                    for item in card.get(field, []):
                        if item['id'] in REVISED_ITEMS:
                            item['id'] += '-v2'
            lessons.append(
                {
                    'id': ident,
                    'order': pos + 1,
                    'kind': 'review' if pos >= 11 else 'practice',
                    'badge': f'Unit {u}',
                    'title': title,
                    'titleZh': title,
                    'pbPage': p,
                    'abPage': p if p <= 120 else 0,
                    'outcomeZh': title,
                    'lilyOpeningZh': intro,
                    'cards': cards,
                }
            )
        if u:
            attach_sheets(n, u, directory, lessons, s, sheets)
        templates = [exercise(z)[0] for z in practice]
        unit = {
            'id': unitid,
            'courseID': course,
            'unitNumber': u,
            'title': name,
            'titleZh': zh,
            'literacyStage': stage,
            'outcomesZh': [v1, v2, g1, g2, mission],
            'keyPatterns': templates,
            'phonicsFocus': v1,
            'crossCurricularTopic': world,
            'vocabulary': vocab,
            'lessons': lessons,
            'homeBookletPages': ['pages/home-1.jpg', 'pages/home-2.jpg'] if u else [],
        }
        write(directory / 'unit.json', unit)
        summaries.append(
            {
                'id': unitid,
                'unitNumber': u,
                'title': name,
                'titleZh': zh,
                'subtitleZh': f'{v1} · {v2}',
                'literacyStage': stage,
                'coverImage': f'{unitid}/pages/pb-{STARTS[u]:03}.jpg',
                'folder': unitid,
                'available': True,
                'lessonCount': len(lessons),
                'videoCount': len(video),
                'vocabPreview': [w['word'] for w in vocab[:5]] if u else [v1, v2],
            }
        )
    if directions or sheets:
        raise ValueError(f'Unmatched instructions: {sorted(directions)} {sorted(sheets)}')
    write(
        out / 'course.json',
        {
            'courseID': course,
            'title': f'Power Up {n}',
            'titleZh': f'剑桥英语 · Power Up {n}',
            'edition': 'Second Edition',
            'units': summaries,
        },
    )


def attach_sheets(level, unit, directory, lessons, prefix, sheets):
    """Pair a sheet and its own optional soundtracks with the matching lesson."""
    for file in sorted((directory / 'docs').glob('*.pdf')):
        label = file.stem
        if label in ('test', 'review', 'home'):
            continue
        name = SHEETS[label]
        offset = {
            'vocab1': 1,
            'vocab': 1,
            'vocab2': 4,
            'grammar': 3,
            'grammar1': 3,
            'grammar2': 5,
            'mission': 11,
            'culture': 7,
        }.get(label, 9 if 'writ' in label or 'speak' in label else 8)
        lesson = lessons[offset]
        tracks = []
        for audio in sorted((directory / 'audio').glob(label + '-*.mp3')):
            if not audio.stem[len(label) + 1 :].isdigit():
                continue
            tracks.append(
                {
                    'id': audio.stem,
                    'titleZh': '录音 ' + audio.stem.split('-')[-1],
                    'titleEn': 'Audio',
                    'file': 'audio/' + audio.name,
                }
            )
        if not tracks and not any(
            c.get('printablePdf')
            for c in lesson['cards']
            if c['type'] == 'studyPage' and c['id'].endswith('ab' + str(lesson['abPage']))
        ):
            page = next(c for c in lesson['cards'] if c['id'].endswith('ab' + str(lesson['abPage'])))
            with pdf.PdfDocument(file) as document:
                preview = f'pages/{label}-preview.jpg'
                render(document[0], directory / preview, 960)
            paper(page, label, name, preview=preview)
        else:
            with pdf.PdfDocument(file) as document:
                for j, p in enumerate(document, 1):
                    image = f'pages/{label}-{j}.jpg'
                    render(p, directory / image, 1280)
                    title, instruction = sheets.pop(f'{level}.{unit}.{label}-{j}')
                    # Level 3 pairs a listening sheet with a different reading
                    # and writing sheet in the same PDF. Only page 1 uses audio.
                    page_tracks = [] if level == 3 and label == 'skills' and j == 2 else tracks
                    page = study(
                        prefix + '-' + label,
                        'ab',
                        j,
                        '可以指着图直接说，也可以打开纸上选做。',
                        [(0, 100, instruction)],
                        [],
                        page_tracks,
                    )
                    page['titleZh'] = title + '加练'
                    page['titleEn'] = f'Worksheet · {j}'
                    page['pageImages'] = [image]
                    paper(page, label, name)
                    lesson['cards'].append(page)
