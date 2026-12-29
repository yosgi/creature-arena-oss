"""The fourth figure (easter egg 10, docs/story_easter_eggs.md): on an evening in the Mist Pines a Gastly, Haunter or
Gengar walks in front, and Shade puts its head out behind the old pine. It has never met anybody of its own kind.

Then they play once more: the two trainers hide, and the two ghosts count to ten and search. They look behind four things,
the first of them always one where nobody is. Whoever has not been found when the time is up has won. A battle, another map
or a lost connection ends the game quietly (egg_scene.py); the figure on the drawing stays, for it is there before the game.
"""
from math import dist

from i18n import say
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from stories.school import FOURTH, GHOST, KEEPER
from world.regions import TILE, center, route

ID, SHADE_ID = FOURTH
COUNT, SEARCH = 9, 32  # seconds
# Where they look, a free cell beside each: number five, the thickest pine, the woodpile, the shed.
PLACES = ((35, 32), (11, 14), (28, 10), (41, 20))
LOOKS = 1.6  # seconds at each
SPEED = 130  # pixels per second
SEES, PASSES = 2.6*TILE, 1.5*TILE  # how near they have to come, looking about and on their way
COUNTING = ('一……二……三……', '四……五……六……', '七……八……九……')
BOTH = ('shade', eggs.PARTNER)


def night_leads(f):
    """Who walks in front, by night when the story is over, else nobody."""
    if not (f.school_over() and f.life.night(f.now)):
        return []
    return [f.books[i][f.players[i]['slot']] for i in (0, 1) if f.books[i]]


def ready(f):
    """Shade itself never leads then: it cannot meet itself. Once it has met the small one (shade_ready), that was it."""
    leads = night_leads(f)
    return bool(leads) and not f.egg_seen(SHADE_ID) and not any(m.get('bond') == GHOST for m in leads)


def shade_ready(f):
    """Shade has come along and leads: then a small wild one looks out from behind the pine. The drawing has room for
    one fourth figure, so it is this evening or the other."""
    leads = night_leads(f)
    return (any(m.get('bond') == GHOST for m in leads) and not f.egg_seen(ID)
            and all(m.get('bond') == GHOST for m in leads if m['form'] == 'gengar'))


def hiders(f, scene):
    z = scene['egg'].z
    return [i for i in (0, 1) if f.players[i]['region'] == z and not f.offline[i]]


def begin(f, scene):
    scene.update(seek=dict(at=f.now, said=0, left=list(range(len(PLACES))), goal=None, look=0, found=None))
    for i in hiders(f, scene):
        f.notice(i, '快藏起来！数字木牌、最粗的松树、柴堆、工具棚，后面都能藏。')


def next_place(f, scene):
    """The first one is wrong, for fun; afterwards any that is left, the near ones rather."""
    q = scene['seek']
    here = [f.players[i]['pos'] for i in hiders(f, scene)]
    empty = [n for n in q['left'] if all(dist(center(*PLACES[n]), p) > 5*TILE for p in here)]
    if len(q['left']) == len(PLACES) and empty:
        n = f.school_rng.choice(empty)
    else:
        at = scene['cast']['shade']['pos']
        n = f.school_rng.choice(sorted(q['left'], key=lambda n: dist(center(*PLACES[n]), at))[:2])
    q['left'].remove(n)
    return n


def walk(f, scene, n):
    z = scene['egg'].z
    x, y = PLACES[n]
    for k, name in enumerate(BOTH):
        a, to = scene['cast'][name], center(x+k, y)
        a['path'] = route(a['pos'], to, z, True, f.walls(scene['seat'], z)) or [to]
        a.update(speed=SPEED, up=False)


def seek(f, scene):
    """Asked in every step of the game. True: somebody was found."""
    q = scene['seek']
    since = f.now-q['at']
    if since < COUNT:
        while q['said'] < len(COUNTING) and since >= q['said']*COUNT/len(COUNTING):
            f.egg_say('shade', COUNTING[q['said']])
            q['said'] += 1
        return False
    if q['said'] == len(COUNTING):
        q['said'] += 1
        f.egg_say('shade', '十！')
        for i in hiders(f, scene):
            f.notice(i, '它们来找了。别出声！')
    looking = q['goal'] is not None and not any(scene['cast'][name]['path'] for name in BOTH)
    for i in hiders(f, scene):
        if f.solo and i:
            continue  # she stays with whoever she walks beside
        if any(dist(scene['cast'][name]['pos'], f.players[i]['pos']) < (SEES if looking else PASSES) for name in BOTH):
            q['found'] = i
            return True
    if q['goal'] is None or looking and f.now > q['look']:
        if not q['left']:
            q['left'] = list(range(len(PLACES)))
        q['goal'] = next_place(f, scene)
        walk(f, scene, q['goal'])
        q['look'] = 0
    elif looking and not q['look']:
        q['look'] = f.now+LOOKS
        scene['cast']['shade'].update(emote=eggs.EMOTES['question'], emote_until=f.now+LOOKS)
    return False


def ending(f, scene):
    found = scene['seek']['found']
    for name in BOTH:
        a = scene['cast'][name]
        a.update(path=[], moving=False)
    if found is None:
        text = '时间到，谁也没找着。你们赢了！两只鬼急得原地打转。'
    else:
        text = say('找到{name}啦！两只鬼笑得比谁都大声。', name=f.players[found]['name'])
    for i in hiders(f, scene):
        f.notice(i, text)


def take(touch, first='阿影从树影里探出头，愣住了。它从来没见过跟自己一样的。', after=()):
    p, s = eggs.PARTNER, 'shade'
    game = (eggs.line('', '再来一回吧。这次你们藏，它们找！'), eggs.face(s, 'west'), eggs.run(begin),
            eggs.roam(COUNT+SEARCH, seek), eggs.run(ending),
            eggs.together(eggs.pose(p, 'spin', 1.4), eggs.pose(s, 'spin', 1.4)), eggs.emote(s, 'heart'), eggs.wait(1.4), *after)
    meet = (eggs.go(p, 27, 12), eggs.face(p, 'west'), eggs.show(s, 26, 11),
            eggs.emote(s, 'alert'), eggs.wait(.8), eggs.face(s, p), eggs.face(p, s))
    steps = (*meet, eggs.line('', first), eggs.emote(s, 'question'),
             eggs.go(s, 26, 12), eggs.face(s, p), eggs.face(p, s), eggs.wait(.4),
             eggs.together(eggs.pose(s, 'lean', 1.2), eggs.pose(p, 'lean', 1.2)),
             # Nobody holds out a hand: they come closer and walk right through each other.
             eggs.together(eggs.go(s, 27, 12), eggs.go(p, 26, 12), eggs.line('', touch)),
             eggs.face(s, p), eggs.face(p, s), eggs.emote(s, 'alert'),
             eggs.wait(.9), eggs.together(eggs.pose(s, 'spin', 2), eggs.pose(p, 'spin', 2), eggs.line('', '它们笑得在地上打滚。')),
             eggs.sound('pageTurn'), eggs.mark(), eggs.line('', '手记里的那张画上，多了第四个小人。'), *game)
    return Take(steps, '阿影画的那一页上，三个小人变成了四个。', short=(*meet, eggs.emote(s, 'heart'), eggs.wait(.8), *game),
                picture=Picture(ground='grass', sky='night', cast=((s, 58, 80, 'east'),), partner=(104, 80, 'west')))


EGGS = (Egg(
    ID, '第四个小人', 'mist_pines', at=(27, 13), who={'gastly': 'small', 'haunter': 'big', 'gengar': 'big'},
    label='老松树的影子', verb='看看', when=ready, again='day', grows=False, hush='别出声，正捉迷藏呢。',
    cast={'shade': Cast(spot=KEEPER, form='gengar', at=(26, 11))},
    takes={'small': take('小的那只凑过去看，越凑越近……从对方身上穿过去了！'),
           'big': take('它们你看我，我看你，越凑越近……从对方身上穿过去了！')}),
    Egg(SHADE_ID, '第四个小人', 'mist_pines', at=(27, 13), who={'gengar': 'any'},
        label='老松树的影子', verb='看看', when=shade_ready, again='day', grows=False, hush='别出声，正捉迷藏呢。',
        cast={'shade': Cast(form='gastly', at=(26, 11))},
        takes={'any': take(
            '阿影凑过去看，越凑越近……从对方身上穿过去了！',
            '老松树后面探出一只小鬼斯，愣住了。阿影也愣住了，它从来没见过跟自己一样的。',
            (eggs.go('shade', 26, 12), eggs.line('', '小鬼斯钻回树影里去了。明天晚上，它还在这儿等。'), eggs.hide('shade')))}))
