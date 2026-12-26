"""Things to do at Starfall Lake that need words or a state of their own (see map_play.py)."""
from activities.map_play import HANDLERS, VIEWS

# The house the two brothers have divided. A door answers only while its brother is inside (stories/lake_folk.py);
# whoever knocks on one half hears about the other. Otherwise nobody comes to the window either.
VOICES = {
    'lake_halves_blue': (
        '「睡了。隔壁打呼噜，你去敲他那边。」',
        '「轻点敲，墙薄。……隔壁听见了又要说我吵。」',
        '「鱼是我的。」门里停了一下，「你问的不是这个？那没事了。」'),
    'lake_halves_red': (
        '「睡了睡了。打呼噜的是隔壁，不是我。」',
        '「你先敲的哪边？……算了，不用告诉我。」',
        '「鱼是我的。」门里停了一下，「他那边是不是也这么说？」'),
}
EMPTY = {
    'lake_halves_blue': (
        '没人应。门上夹着张纸条：「在栈道上。隔壁那个也在。」',
        '没人应。窗台上的花刚浇过水。'),
    'lake_halves_red': (
        '没人应。门上夹着张纸条：「不在。隔壁也不在。别问我怎么知道的。」',
        '没人应。窗户上那道裂缝还没修。'),
}
OUTSIDE = '没人应。……主人就在院子里，正看着你呢。'
NEAR_THE_HOUSE = ('evening', 'door')


def doing(f, key):
    from stories.lake_folk import BOBBER, SINKER  # which needs this package first
    return f.lake_folk_of(BOBBER if key == 'lake_halves_blue' else SINKER)['doing']


def knock(f, i, s):
    key, now = s['id'], doing(f, s['id'])
    n = f.toys[key] = f.toys.get(key, -1)+1
    f.play_at[key] = f.now
    f.toys[key+':home'] = now == 'home'
    lines = VOICES[key] if now == 'home' else (OUTSIDE,) if now in NEAR_THE_HOUSE else EMPTY[key]
    f.share(i, lines[n % len(lines)])


def view_door(f, row, s):
    if f.toys.get(s['id']+':home'):
        row['door'] = 1  # somebody comes to the window: no hint over them meanwhile (web/world.js)


HANDLERS['halves'], VIEWS['halves'] = knock, view_door
