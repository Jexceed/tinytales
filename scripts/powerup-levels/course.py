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
ACTIONS = {
    'song': '先听原唱，找到歌词里的新词。熟悉后可以跟着伴奏唱。',
    'chant': '听一遍，再跟着节奏读。',
    'numberChant': '跟着节奏从一数到二十。',
    'alphabet': '听字母歌，指着字母唱一遍。',
    'listenSpell': '听清每个词，再试着把它拼出来。',
    'checkAudio': '先按题目填好，再听录音核对。',
    'interview': '看提示提出问题，听一听对方怎么回答。',
    'answer': '听清问题，用自己的话回答。',
    'sayLine': '听一句，在图中找到说这句话的人，学着说一遍。',
    'finishLine': '听录音，补全句子，再说一遍。',
    'correct': '对照故事，找出录音里说错的地方并改正。',
    'sceneNumber': '边听边看故事，说出对应的图号。',
    'yesNo': '对照故事，判断听到的句子对不对。',
    'mistake': '听录音，找出和图里不一样的地方。',
    'listenFind': '听录音，指出对应的图片，按顺序说一说。',
    'listenSay': '听完一小段，暂停下来模仿一句。',
    'listenPick': '先听清细节，再指一指或说出你选的答案。',
    'listen': '听本页原声，试着说出听到的要点。',
    'friend': '听一听他们怎样互相介绍。想知道是谁，可以打开人物卡。',
    'opener': '看看下面的选项，选一个，用自己的话回答图上的问题。',
    'mission': '把刚学的词或句子用到这个小任务里。可以先说，再动手做。',
    'age': '先听孩子们怎样问好，再说说你听到了几岁。',
    'colour': '指一指你听到的颜色和数字，再自己说一个。',
    'story': '边听边看故事。挑一句角色的话，试着模仿。',
    'reader': '先看标题和插图，再读一段，找出一条重要的线索。',
    'goal': '看看单元任务，选一件你想学会用英语做的事。',
    'favourites': '回想这学期学过的词，选三个你喜欢的，试着造句。',
    'reference': '找一个例句，换掉里面的人或事物，再说一遍。',
    'verbs': '先读左边的动词，再试着说出它的过去式。',
    'scene': '看图听录音，说一说你看到了什么、听到了什么。',
    'film': '看图回想短片，用一句话说说你看到了什么。',
    'talk': '和同伴轮流问答，也可以自己扮演两个角色。',
    'readFind': '先读题，再到文中找一句能说明答案的话。',
    'readChoose': '先读一读句子或题目，选出合适的词并大声读出来。',
    'supply': '先看例子，试着把缺少的词说出来，再读完整句。',
    'pick': '比较几个选项，选好后大声读出来。',
    'look': '仔细看这一组图，说出你找到的对应关系。',
    'make': '先说说你的想法。准备好纸笔后，还可以把它画下来。',
    'say': '选一句练习，换个角色再说一遍。',
    'read': '读一小段，用自己的话说说它的意思。',
    'study': '看看这一页，试着用英语说出你的答案。',
}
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
    return {
        row[0]: row[1:]
        for row in (s.split('|') for s in (DATA / file).read_text().splitlines() if s and not s.startswith('#'))
    }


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
        (r'\((?:possible|suggested) (?:answers?|questions?|sentences?|differences?)\)', '（示例）'),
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
        body = re.sub(pattern.replace(' ', r'\s+'), replacement, body, flags=re.I | re.S)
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
            clean = re.sub(r'©\s*Cambridge[^\n]*|\bSecond Edition\b|\bAudioscripts\b', '', body)
            clean = re.sub(r'(?m)^\s*(?:Unit|Review Units|Page)\s+\d+[^\n]*$', '', clean)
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
        bank[i] = dict(
            id=f'l{n}-fc{i}',
            number=i,
            group=group,
            word=word,
            zh=meaning,
            image=f'cards/{i}.jpg',
            audio=None if i in LOCAL[n] else f'cards/{i}.mp3',
        )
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
            entry = dict(id=file.stem, file='audio/' + file.name, titleZh=tag, titleEn='Track ' + tag)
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
    listening = [
        i
        for i, (_, tag) in enumerate(areas)
        if tag.startswith('listen') or tag in ('film', 'scene', 'story', 'friend', 'age', 'colour', 'reader')
    ]
    # The optional third column in pages-N lists one-based activity numbers
    # in recording order. Only a single activity admits a safe default.
    if track_parts is None:
        if len(areas) > 1 and tracks:
            raise ValueError(f'Missing recording assignments on {lesson}')
        track_parts = [1] * len(tracks)
    if len(track_parts) != len(tracks) or any(i < 1 or i > len(areas) for i in track_parts):
        raise ValueError(f'Invalid recording assignments on {lesson}')
    bypart = defaultdict(list)
    for track, number in zip(tracks, track_parts):
        bypart[number - 1].append(track['id'])
    # A dialogue and its follow-up may both need the same illustrated scene.
    shared = all(top == 0 for top, _ in areas)
    for j, (top, tag) in enumerate(areas):
        end = areas[j + 1][0] if not shared and j + 1 < len(areas) else 100
        assigned = bypart[j]
        auto = bool(
            assigned
            and len(assigned) == 1
            and (len(tracks) == 1 or shared)
            and (tag.startswith('listen') or tag in ('story', 'reader'))
        )
        action = ACTIONS[tag]
        if assigned and not listening and tag == 'study':
            action = '听本页原声，看图试着用英语说出你的答案。'
        parts.append(
            dict(
                id=f'{lesson}-s{j}',
                top=top,
                bottom=end,
                actionZh=action,
                trackIDs=assigned,
                autoplay=auto,
            )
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
            dict(
                id=f'{id}-i{j}',
                promptZh=cue,
                promptEn=english,
                options=[other, correct] if idx else [correct, other],
                correctIndex=idx,
                feedbackZh=feedback,
            )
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
        card['pageRegions'] = [dict(image=next_page, top=0, bottom=extra[0])]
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
            dict(
                id=f'{id}-s{j}',
                sentenceEn=phrase,
                words=phrase[:-1].split(),
                punctuation=phrase[-1],
                hintZh=title + '，先找句子的开头。',
            )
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
        replyTurns=[dict(questionEn=question, sampleEn=reply)],
    )


def read(id, title, items):
    return activity(
        id, 'readAloud', 'Listen and read', title, '先听再跟读，试着回听自己的声音。', readItems=items
    )


def read_sentences(id, title, examples):
    return read(
        id,
        '句子跟读',
        [
            dict(id=id + '-r' + str(j), kind='sentence', sentenceEn=exercise(s)[0], meaningZh=title)
            for j, s in enumerate(examples)
        ],
    )


def word_cards(id, title, words, pictures=True):
    cards = []
    # Keep the word tabs within the single-screen lesson even for longer phrases.
    for first in range(0, len(words), 6):
        items = [
            dict(
                id=id + '-read-' + w['id'],
                kind='word',
                sentenceEn=w['word'],
                meaningZh=w['zh'],
                image=w['image'],
                audio=w['audio'],
            )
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
                dict(
                    id=id + '-hear-' + w['id'],
                    promptEn=w['word'],
                    wordAudio=w['audio'],
                    promptZh='听到的是哪一幅图？',
                    options=[x['word'] for x in choices],
                    optionImages=[x['image'] for x in choices],
                    correctIndex=choices.index(w),
                    feedbackZh=w['zh'],
                )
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
            dict(
                id=id + '-spell-' + w['id'], word=w['word'], hintZh=w['zh'], image=w['image'], audio=w['audio']
            )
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
            dict(
                id=id + '-phrase-' + w['id'],
                sentenceEn=w['word'],
                words=w['word'].split(),
                punctuation='',
                hintZh='看图听音，排出短语。' + w['zh'],
                image=w['image'],
                audio=w['audio'],
            )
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


def extra_cards(prefix, directory, exam):
    result = []
    files = sorted((directory / 'pages').glob(exam + '-*.jpg'))
    with pdf.PdfDocument(directory / 'docs' / f'{exam}.pdf') as doc:
        track = next((j for j, p in enumerate(doc, 1) if re.search(r'\blisten\b', pdf_text(p), re.I)), 1)
    for j in range(1, len(files) + 1):
        audio = (
            [dict(id=exam, titleEn='Listening', titleZh='测验原声', file=f'audio/{exam}.mp3')]
            if j == track
            else []
        )
        page = study(
            prefix,
            exam,
            j,
            '按卷面顺序口头作答，写字和画线可在纸上选做。',
            [(0, 'listen' if audio else 'readFind')],
            [],
            audio,
        )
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


def appendix_practice(n, p, patterns):
    if p == 127:
        return ['We [went/go] to school yesterday.', 'Last night I [wrote/write] a story.']
    # Each grammar reference page spans one or more units.
    examples = {
        3: [
            [(1, 0), (1, 2)],
            [(2, 0), (2, 2), (3, 0)],
            [(3, 2), (4, 0)],
            [(4, 2), (5, 0), (5, 2)],
            [(6, 0), (6, 2), (7, 0)],
            [(7, 3), (8, 0)],
            [(8, 2), (9, 0), (9, 2)],
        ],
        4: [
            [(1, 0), (1, 2)],
            [(2, 0), (2, 2)],
            [(3, 0), (3, 2)],
            [(4, 0), (4, 2), (5, 2)],
            [(6, 0), (6, 2)],
            [(7, 0), (7, 2), (8, 1)],
            [(8, 2), (9, 0), (9, 2)],
        ],
    }
    return [patterns[f'{n}.{u}'][i] for u, i in examples[n][p - 120]]


def compile_level(n, base, out, labels):
    index = read_data('units.psv')
    patterns = read_data('grammar.psv')
    discussions = read_data('speaking.psv')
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
        practice = patterns[key]
        prompts = discussions.get(key, [])
        start = FIRST[n][u]
        end = FIRST[n][u + 1] if u < 9 else NUMBERS[n] + 1
        vocab = [glossary[i] for i in range(start, end)]
        one = [w for w in vocab if w['group'] == 'vocab1']
        two = [w for w in vocab if w['group'] == 'vocab2']
        s = 'L' + str(n) + '-' + unitid
        lessons = []
        review = [patterns[f'{n}.{j}'][i] for j in range(max(1, u - 2), u + 1) for i in (0, 2)]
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
                has_film = any(c['type'] == 'videoPlayer' for c in cards)
                if not has_film:
                    areas = [
                        (y, ('scene' if (book, p) in perpage else 'look') if tag == 'film' else tag)
                        for y, tag in areas
                    ]
                if book == 'pb':
                    if pos == 8 and len(areas) == 1:
                        areas = [(0, 'reader')]
                    if n >= 3 and p >= 120:
                        areas = [(0, 'verbs' if p == 127 else 'reference')]
                elif p == 120:
                    areas = [(0, 'favourites')]
                elif u and pos == 0:
                    areas = [(0, 'goal')]
                # Avoid pointing children to a non-existent passage on standalone grammar/vocab drills.
                if book == 'ab' or (u and pos not in (2, 6, 7, 8, 9)):
                    areas = [(y, 'readChoose' if tag == 'readFind' else tag) for y, tag in areas]
                spots = []
                for number, x, y in points:
                    w = glossary[number]
                    spots.append(
                        dict(
                            id=ident + book + '-tap' + str(number),
                            labelEn=w['word'],
                            labelZh=w['zh'],
                            x=x / 1000,
                            y=y / 1000,
                            radius=0.045,
                            audio=w['audio'],
                        )
                    )
                guide = (
                    '按图中的顺序试一试，需要前面的线索时可以看整页。'
                    if book == 'ab'
                    else '先看图和题目，找到这一课要用的词和句子。'
                )
                if book == 'ab' and pos == 0 and u:
                    guide = '看看这个单元要完成什么，选一个你最想练的目标。'
                if book == 'pb' and p >= 120:
                    guide = '选一个词或例句读一读，再换成你自己的说法。'
                if book == 'ab' and p == 120:
                    guide = '翻翻前面的课，挑出自己最喜欢的新词。'
                if book == 'pb' and u and pos == 2:
                    guide = '边听边看，想一想。' + dialogue.split('/')[0]
                if book == 'pb' and pos == 8:
                    guide = '读一读，找找看。' + reading.split('/')[0]
                if book == 'ab' and pos == 11:
                    guide = '选一个格子里的问题，试着说出自己的答案。'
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
                if not u:
                    sc['cardIDs'] = [w['id'] for w in vocab]
                # The practice that follows the book is independently answerable.
                if book == 'pb':
                    cards.append(sc)
                    if u == 0:
                        if pos == 0:
                            welcome = [
                                dict(id=f'{ident}-word{i}', word=word, zh=meaning, image=None, audio=None)
                                for i, (word, meaning) in enumerate(WELCOME[n])
                            ]
                            cards.extend(word_cards(ident, '开场词汇', welcome, pictures=False))
                            intro_quiz = grammar(ident + '-intro', '介绍自己', practice[:2])
                            if n == 2:
                                intro_quiz['items'][0]['id'] += '-parents'
                            cards.append(intro_quiz)
                            cards.append(speak(ident + '-talk', '我来介绍', q, r))
                        else:
                            cards.append(comprehension(ident + '-details', '听懂故事', dialogue, sc, n, p, pos))
                            cards.append(build(ident + '-build', g2, practice[2:]))
                            cards.append(read_sentences(ident + '-say', g2, practice[2:]))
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
                                        dict(id=ident + str(i), kind='word', sentenceEn=e, meaningZh=z)
                                        for i, (e, z) in enumerate(vals)
                                    ],
                                )
                            )
                        else:
                            cards.append(
                                grammar(ident + '-grammar', '换个句子试试', appendix_practice(n, p, patterns))
                            )
                    elif pos in (0, 11):
                        if pos == 0:
                            cards.append(speak(ident + '-talk', '先聊一聊', q, r))
                        else:
                            cards.append(build(ident + '-build', '单元回顾', [practice[1], practice[3]]))
                            cards.append(speak(ident + '-mission', mission, *prompts[4:]))
                    elif pos in (1, 4):
                        cards.extend(word_cards(ident, title, one if pos == 1 else two))
                    elif pos in (3, 5):
                        batch = practice[:2] if pos == 3 else practice[2:]
                        cards.append(read_sentences(ident + '-read', title, batch))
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
                        cards.append(grammar(ident + '-check', '选词练习', [practice[0], practice[3]]))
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
                        cards.append(grammar(ident + '-check', '句型挑战', review))
                else:
                    cards.append(sc)
            if u and pos == 10:
                cards.extend(extra_cards(ident, directory, 'test'))
            if u and pos == 13:
                cards.extend(extra_cards(ident, directory, 'review'))
            if u and pos == 11:
                home = activity(
                    ident + '-home',
                    'rolePlayMission',
                    'At home',
                    '家庭活动',
                    '看图说一说，也可以和家人一起玩。',
                    previewImages=['pages/home-1.jpg', 'pages/home-2.jpg'],
                    replyTurns=[dict(questionEn=q, sampleEn=r)],
                )
                paper(home, 'home', '家庭活动')
                cards.append(home)
            lessons.append(
                dict(
                    id=ident,
                    order=pos + 1,
                    kind='review' if pos >= 11 else 'practice',
                    badge=f'Unit {u}',
                    title=title,
                    titleZh=title,
                    pbPage=p,
                    abPage=p if p <= 120 else 0,
                    outcomeZh=title,
                    lilyOpeningZh=intro,
                    cards=cards,
                )
            )
        if u:
            attach_sheets(n, u, directory, lessons, s)
        templates = [exercise(z)[0] for z in practice]
        unit = dict(
            id=unitid,
            courseID=course,
            unitNumber=u,
            title=name,
            titleZh=zh,
            literacyStage=stage,
            outcomesZh=[v1, v2, g1, g2, mission],
            keyPatterns=templates,
            phonicsFocus=v1,
            crossCurricularTopic=world,
            vocabulary=vocab,
            lessons=lessons,
            homeBookletPages=['pages/home-1.jpg', 'pages/home-2.jpg'] if u else [],
        )
        write(directory / 'unit.json', unit)
        summaries.append(
            dict(
                id=unitid,
                unitNumber=u,
                title=name,
                titleZh=zh,
                subtitleZh=f'{v1} · {v2}',
                literacyStage=stage,
                coverImage=f'{unitid}/pages/pb-{STARTS[u]:03}.jpg',
                folder=unitid,
                available=True,
                lessonCount=len(lessons),
                videoCount=len(video),
                vocabPreview=[w['word'] for w in vocab[:5]] if u else [v1, v2],
            )
        )
    write(
        out / 'course.json',
        dict(
            courseID=course,
            title=f'Power Up {n}',
            titleZh=f'剑桥英语 · Power Up {n}',
            edition='Second Edition',
            units=summaries,
        ),
    )


def attach_sheets(level, unit, directory, lessons, prefix):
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
                dict(
                    id=audio.stem,
                    titleZh='录音 ' + audio.stem.split('-')[-1],
                    titleEn='Audio',
                    file='audio/' + audio.name,
                )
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
                    page = study(
                        prefix + '-' + label,
                        'ab',
                        j,
                        '可以指着图直接说，也可以打开纸上选做。',
                        [(0, 'study')],
                        [],
                        tracks,
                    )
                    page['titleZh'] = name + '加练'
                    page['titleEn'] = f'Worksheet · {j}'
                    page['pageImages'] = [image]
                    paper(page, label, name)
                    lesson['cards'].append(page)
