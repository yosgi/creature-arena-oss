"""The skewer stall on the quay of Tide town and its easter egg (story_script.md, 彩蛋 1): the sea
wind blows the charcoal out until Charmander, Charmeleon or Charizard walks in front."""
from stories import eggs
from stories.eggs import (Cast, Egg, Picture, Take, emote, face, go, line, mark, pose, prop, sound,
                          together, wait)
from stories.episode import Episode
from world.regions import Z
from world.sky import RAIN

COOK = 'tide_cook'
EGG = 'skewers'
REACH = 82  # pixels from the owner: the whole front of the stall
STALL = (31, 34)  # the tray; the partner stands south of it, its owner at the fire
POST = (30, 34)
MARK = (31.5, 34)  # what the page outlines: the fire, not the man beside it


def turn(state):
    """One round of turning the skewers."""
    return together(prop('grill', state), sound('rustle'), pose('partner', 'nod', 1))


UP = (go('partner', 31, 35), face('partner', 'north'))
def reach(n, state):
    """Charizard at the counter takes hold of skewer n (0 to 2) with its own claw. The picture of it from
    behind and a little from the side shows its face and the arm (web/maps/tide_town_grill.js, NEAR)."""
    return (go('partner', 30.21+n/3, 34.45), face('partner', 'northeast'),
            together(prop('grill', state), sound('rustle'), pose('partner', 'hold', 1.3)))


# The cook makes room; three skewers, one after the other.
ONE_BY_ONE = (go('cook', 29, 34), face('cook', 'east'), go('partner', 30.21, 34.45), face('partner', 'northeast'),
              prop('grill', 'raw'), pose('partner', 'hold', .9),
              *reach(0, 'first'), *reach(1, 'second'), *reach(2, 'done'))

SMALL = Take(
    steps=(
        *UP, prop('grill', 'cold'), emote('cook', 'question'), line('cook', '你想试试？'),
        pose('partner', 'lean', 1.2), prop('grill', 'raw'), sound('confirm'),
        together(emote('cook', 'alert'), line('cook', '着了！')), mark(),
        turn('first'), turn('second'), turn('done'),
        line('B', '它翻得可认真了。'),
        together(line('cook', '出师了。'), pose('partner', 'hop', .9)), prop('grill', 'lit')),
    short=(*UP, prop('grill', 'raw'), turn('first'), turn('second'), turn('done'),
           together(emote('partner', 'note'), line('cook', '还是你来稳当。')), prop('grill', 'lit')),
    note='它把尾巴尖凑到炭上，然后一串一串地翻，翻得可认真。',
    stays={'grill': 'lit'}, gift=(('skewer', 1),),
    picture=Picture(ground='stone', things=(('tt_grill', 62, 66),), cast=(('cook', 40, 68, 'east'),),
                    partner=(84, 88, 'north')))

MIDDLE = Take(
    steps=(
        *UP, prop('grill', 'cold'), line('cook', '八串，都等着呢。'),
        pose('partner', 'puff', .9), prop('grill', 'blaze'), sound('surge'), wait(1),
        prop('grill', 'done'), together(emote('cook', 'alert'), line('cook', '八串，一起熟？！')), mark(),
        face('partner', 'south'), prop('apron', 'worn'), sound('itemGet'),
        line('cook', '来，系上。明天还来上班啊。'),
        together(pose('partner', 'hop', .9), emote('partner', 'note')), line('A', '它找到工作了。'),
        prop('apron', 'hung'), prop('grill', 'lit')),
    short=(*UP, prop('apron', 'worn'), prop('grill', 'raw'), pose('partner', 'puff', .8),
           prop('grill', 'done'), line('cook', '一天没迟到过。'), prop('apron', 'hung'),
           prop('grill', 'lit')),
    note='一口气，八串一起熟。摊主给它系了条小围裙。',
    stays={'grill': 'lit', 'apron': 'hung'}, gift=(('skewer', 1),),
    picture=Picture(ground='stone', things=(('tt_grill', 62, 66),), cast=(('cook', 40, 68, 'east'),),
                    partner=(88, 88, 'south')))

BIG = Take(
    steps=(
        *UP, prop('grill', 'cold'), line('cook', '轻、轻一点啊。'),
        pose('partner', 'puff', .8), prop('grill', 'roar'), sound('beamFire'), wait(1.3),
        prop('grill', 'ash'), line('', '炭没了，串没了，摊主的眉毛也没了。'),
        line('cook', '外焦。里也焦。'), mark(),
        line('A', '它小时候烤得挺好的！'), pose('partner', 'sit', 1.4),
        *ONE_BY_ONE,
        line('', '它伸出爪子尖，学小时候那样，一串一串地翻。'),
        line('cook', '……这串能吃。'), emote('partner', 'heart'), prop('grill', 'lit')),
    short=(*ONE_BY_ONE,
           line('cook', '外焦，里嫩。火候回来了。'), emote('partner', 'heart'), prop('grill', 'lit')),
    note='轻轻哈了一口气，全没了。后来它伸出爪子尖，又一串一串地翻。',
    stays={'grill': 'lit'}, gift=(('skewer', 1),),
    picture=Picture(ground='stone', things=(('tt_grill', 58, 66),), cast=(('cook', 36, 68, 'east'),),
                    partner=(96, 90, 'west')))

EGGS = (Egg(
    EGG, '海边烤串', 'tide_town', at=(31, 35), place=COOK,
    who=eggs.family('charmander', 'small', 'middle', 'big'),
    label='烤串摊', verb='借个火', reach=REACH+4,
    local=('摊主', '谁能借个火？'), local_at=POST,
    cast={'cook': Cast(spot=COOK, face='east')}, props={'grill': STALL, 'apron': (31, 35)},
    takes={'small': SMALL, 'middle': MIDDLE, 'big': BIG}, again='day',
    # Whoever watches from right in front would hide the fire and the claw.
    front=(28.6, 33.6, 32.8, 35.6), sides=(((33, 35), (34.2, 35)), ((29, 36), (28, 35)))),)


def words(f):
    """What the owner says to everybody else, by what happened at the stall."""
    if not f.egg_seen(EGG):
        return ('下雨好。下雨天，谁家的火都点不着。' if f.sky in RAIN else
                '收摊？火都没点着，收什么摊。' if f.life.night(f.now) else '这风！今天算是白串了。')
    if f.egg_seen(EGG, 'big'):
        day = f.egg_log[EGG]['big']['day']
        return ('眉毛会长回来的。……会的吧？' if day == f.life.day(f.now) else
                '眉毛长回来了！你看，左边快一点。')
    if f.egg_seen(EGG, 'middle'):
        return '小围裙挂着呢。它的，谁也不借。'
    return '从那天起，这火就没灭过。风拿它没办法。'


def panel(f, i, key, ticket):
    return f.story_panel(dict(ticket=ticket, id=key, title='摊主', text='「'+words(f)+'」', buttons=[],
                              form='', level=0))


def decorate(f, i, spots):
    for s in spots:
        if s['id'] == COOK:
            s['mark'] = MARK
            fits = f.egg_offer(EGGS[0], i) == 'on'
            s.update(label=EGGS[0].label, verb=EGGS[0].verb) if fits else s.update(verb='对话')


EPISODE = Episode(
    'tide_grill',
    register=lambda places: places.spot(COOK, Z('tide_town'), *POST, '摊主', 'story', trainer=6,
                                        outfit='tide_cook', reach=REACH),
    places=frozenset({COOK}), talks=frozenset({COOK}), panel=panel, decorate=decorate,
    resolve=lambda f, i, key, cmd: None, beside=True, eggs=EGGS)
