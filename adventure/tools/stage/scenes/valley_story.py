"""Red Rock Valley: the village without shadows by day, evening and night, its two endings, and the people of the road."""
from battle.encounter import member
from stories import valley as V
from stories.valley_folk import PLACES
from stories.valley_words import (
    AUNTIE, BOWL, CHOICE, DAY, FADE, FLOWER, LEAVE, MET, ODD, REST, SEEN_GRAVE, SEEN_WELL, STOP, TINDER, VALLEY)
from world.regions import center

KNOWN = (V.ENTER, V.LOOK, V.MEMORY)
FLAGS = (V.FOX, MET, ODD, SEEN_WELL, SEEN_GRAVE, CHOICE, FADE, DAY, REST, BOWL, 'valley_laid', 'valley_sent')
LIVE = {MET: '1'}
CLUES = {**LIVE, ODD: '1'}
TRUTH = {**CLUES, SEEN_WELL: '1', SEEN_GRAVE: '1'}


def ready(s, x, y, hour=18, sky='晴', done=None, known=KNOWN, second=None, days=0):
    """The room anew with the story as far as these flags."""
    s.new(s.solo)
    s.station(0)
    f = s.f
    for flag in FLAGS:
        f.flags.pop(flag, None)
    s.at('red_rock_valley', x, y)
    s.clock(hour)
    f.start_weather()
    f.sky = sky
    f.flags.update(done or {})
    if done and V.FOX in done:
        f.flags[DAY] = str(f.life.day(f.now)-days)
    f.grace = [f.now+1e6]*2
    f.pressed_at = [f.now]*2  # nobody has put a controller down
    f.init_valley()
    if done and V.FOX in done and done.get(FADE) != 'wait':
        f.valley_fox = V.Walker(V.FOX_GRAVE)
    for i in (0, 1):
        f.title_seen[i].add('red_rock_valley')  # its card would lie over the people
        f.seen[i].update({key: 1 for key in known})
        if done and MET in done:
            f.seen[i][FLOWER] = 1
    if second:
        f.players[1].update(region=VALLEY, pos=center(*second))
    s.quiet()
    return f


def at(x, y, hour=18, **more):
    return lambda s: ready(s, x, y, hour, **more) and None


def enter(s):
    """Two steps before the first stones of the street: walk left. (Inside it the talk would begin while only one of
    the two pages has joined the new room.)"""
    ready(s, 33, 33, known=(V.LOOK, V.MEMORY), second=(34, 33))


def supper(s):
    ready(s, 19, 33, done=LIVE, second=(21, 33))


def guest(form):
    def play(s):
        f = ready(s, 19, 33, done=LIVE, second=(21, 33))
        f.add_mon(0, member(form, 12, VALLEY))
        f.players[0].update(slot=len(f.books[0])-1, lead=form)
        f.gains = [None, None]
    return play


def shadows(s):
    """On the way to the well: walk left past the oven, and the talk about the ground opens."""
    ready(s, 22, 32, done=CLUES, known=(V.ENTER, V.MEMORY), second=(22, 33))


def twice(s):
    """The friend stands behind a roof; press Lou for the words he has said before."""
    f = ready(s, 22, 33, done=LIVE, second=(25, 35))
    for heard in f.valley_heard:
        heard[V.ALU] = 1


def lead(s):
    """The well has been seen: she sets out for the grave, and the two may follow."""
    f = ready(s, 19, 32, done={**CLUES, SEEN_WELL: '1'}, second=(19, 33))
    f.valley_granny, f.valley_fox = V.Walker((25, 32)), V.Walker((26, 32))


def farewell(s):
    f = ready(s, 28, 35, done={**TRUTH, V.FOX: STOP, FADE: 'wait'}, second=(31, 35))
    f.valley_granny, f.valley_fox = V.Walker(V.MOUTH), V.Walker(V.FOX_MOUTH)


def memory(s):
    choice(s)
    for i in (0, 1):
        s.f.seen[i].pop(V.MEMORY, None)


def kept(s):
    """The day may stay: she walks them to the old road."""
    f = ready(s, 10, 33, done={**TRUTH, V.FOX: LEAVE}, second=(10, 32))
    f.valley_granny, f.valley_fox = V.Walker((12, 33)), V.Walker((13, 33))


def grave(s):
    f = ready(s, 18, 27, done={**CLUES, SEEN_WELL: '1'}, second=(19, 26))
    f.valley_granny, f.valley_fox = V.Walker(V.GRAVE_STAND), V.Walker(V.FOX_GRAVE)


def choice(s):
    f = ready(s, 28, 35, done=TRUTH, second=(31, 35))
    f.valley_granny, f.valley_fox = V.Walker(V.MOUTH), V.Walker(V.FOX_MOUTH)


def dawn(s):
    """The last second of the fading: then the sun rises, and they may stroke Ninetales."""
    f = ready(s, 28, 35, done={**TRUTH, V.FOX: STOP, FADE: 'wait'}, second=(31, 35))
    f.valley_granny, f.valley_fox = V.Walker(V.MOUTH), V.Walker(V.FOX_MOUTH)
    f.valley_told, f.valley_fading = {0, 1}, f.now-V.FADE_END+1
    if s.solo:
        f.mate_news = [['grew', 'cyndaquil', 'quilava', f.now]]


def local(who, hour, dx=0, dy=1, **more):
    def play(s):
        f = ready(s, 38, 37, hour, **more)
        x, y = PLACES[who][f.valley_local_part(who)]
        for i in (0, 1):
            f.players[i].update(pos=center(x+dx+i, y+dy))
    return play


AFTER = {**TRUTH, V.FOX: STOP, FADE: 'done'}
SCENES = {
    'valley-street-day': at(26, 33, 13, done=LIVE), 'valley-street-evening': at(26, 33, 18, done=LIVE),
    'valley-street-night': at(26, 33, 22, done=LIVE), 'valley-street-west': at(13, 32, 18, done=LIVE),
    'valley-enter': enter, 'valley-supper': supper,
    'valley-guest-small': guest('gastly'), 'valley-guest-hands': guest('haunter'), 'valley-guest-big': guest('gengar'),
    'valley-shadows': shadows, 'valley-twice': twice, 'valley-lead': lead,
    'valley-well': at(17, 35, 18, done=CLUES), 'valley-grave': grave, 'valley-memory': memory, 'valley-choice': choice, 'valley-kept': kept, 'valley-farewell': farewell, 'valley-dawn': dawn,
    'valley-ruin': at(24, 33, 8, done=AFTER, days=3), 'valley-ruin-bowl': at(18, 35, 9, done={**AFTER, BOWL: '1'}, days=1),
    'valley-ruin-grave': at(18, 27, 8, done=AFTER, days=3),
    'valley-rest': at(18, 27, 10, done={**TRUTH, V.FOX: LEAVE, REST: '1'}, days=2),
    'valley-dry': local(AUNTIE, 8, 1, 1), 'valley-stones': local(AUNTIE, 13), 'valley-toss': local(TINDER, 13),
    'valley-cart-supper': local(AUNTIE, 18), 'valley-cart-night': at(39, 38, 22), 'valley-cart-rain': at(39, 38, 13, sky='小雨'),
    'valley-sow': local(TINDER, 15, done=AFTER, days=2),
}
