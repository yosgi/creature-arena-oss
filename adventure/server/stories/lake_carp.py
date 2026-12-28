"""Easter egg 5: the Magikarp that jumps highest (docs/story_script.md, eggs.py).

A Magikarp who walks in front jumps beside the boardwalk of Starfall Lake: as high as the planks on the
first visit, as high as the rail on the second, and on the third right over the boardwalk. Old Sinker cuts
a notch for each. The third jump makes the two brothers speak to each other for the first time in eleven
years. A Gyarados lays its back beside the planks and lets the little ones jump over it.

The brothers are part of it, so it happens while both sit and fish: by day, in dry weather, in clear water.
For the seconds of the jump the partner of the scene is hidden and the page draws it on its way
(web/maps/starfall_lake_carp.js), by the times this module gives.
"""
from math import dist

from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from stories.lake_data import LAKE
from stories.lake_stage import ASKED, NET
from world.regions import TILE, center
from world.sky import RAIN

CARP = 'leaping_carp'
DEEP = 'lake_deep'  # the place whose button starts it
HINT = 6  # cells: as far as the partner notices the water, the button is there too
BESIDE = 40  # pixels: whoever is this near to somebody means them
BOBBER, SINKER = 'lake_bobber', 'lake_sinker'
AT = (38, 22)  # on the planks, where the rail in the south is open
SOUTH, NORTH = (38.6, 26.3), (38, 19)  # the water on both sides, clear of the planks and the shore
DEEP_WATER = (38, 25)  # what the button is for
REST = (39.4, 26.6)  # where Gyarados lies
MOST = 3  # notches on the post
AIR = {1: 1.0, 2: 1.25, 3: 1.7, 4: 1.7}  # seconds in the air
SWIM = .9  # seconds under water before it comes back to the planks
HOP = .55  # seconds of a hop between water and planks
RUN_UP = 1.7  # seconds from the planks to the jump
LITTLE = (1.9, 3.1, 4.3)  # when the little ones jump over Gyarados
LITTLE_AIR, UP_AGAIN = 1.1, 6.2


def times(n):
    """[into the water, out of it, back in it, up to the planks, there], in seconds."""
    land = RUN_UP+AIR[n]
    return [HOP, RUN_UP, land, round(land+SWIM, 2), round(land+SWIM+HOP, 2)]


# ---- Steps of the scene ----
def dives(f, scene):
    """The page draws it from here on."""
    a, n = scene['cast'][eggs.PARTNER], scene.get('carp', 0)
    a.update(air=-1, air_at=f.now-9, path=[], moving=False)
    f.lake_leap = dict(n=n, at=f.now, form=a['form'], shiny=bool(a.get('shiny')), scale=a.get('scale', 1))
    f.refresh = 0


def lands(f, scene):
    scene['cast'][eggs.PARTNER].update(air=0, pos=center(*AT), path=[], moving=False)
    f.lake_leap = None


def notches(f, scene):
    """What they have seen counts, and the post has one notch more."""
    f.lake_visit = f.egg_morning()
    f.flags['lake_leaps'] = str(min(MOST, f.lake_leaps()+1))
    f.want_save = True


def seen(f, scene):
    f.lake_visit = f.egg_morning()


def lies(f, scene):
    """Wait until Gyarados is back on the planks; how long the words stay depends on the language."""
    if f.lake_leap and f.now < f.lake_leap['at']+UP_AGAIN+HOP:
        scene['next'] -= 2  # the step before this one is a short wait


def ends(f, scene):
    scene['next'] = len(CARPS)


def jump(n, *words):
    """One jump, the nth, with what follows it."""
    into, out, land, up, there = times(n)
    both = lambda step: eggs.together(step(BOBBER), step(SINKER))
    cheer = (eggs.together(both(lambda who: eggs.pose(who, 'hop', 1.7)), both(lambda who: eggs.emote(who, 'note', 1.7))),
             eggs.wait(max(.1, there-land-1.7))) if n > 2 else (eggs.wait(there-land),)
    return (eggs.run(dives), eggs.wait(out), both(lambda who: eggs.face(who, 'west')),
            both(lambda who: eggs.emote(who, 'alert', 1.2)), eggs.wait(land-out), *cheer,
            eggs.run(lands), eggs.face(eggs.PARTNER, 'west'), eggs.mark(),
            eggs.run(notches), *words, eggs.run(ends))


BLOCKS = {
    1: jump(1, eggs.line('A', '你跳这个干嘛？', either=True), eggs.pose(eggs.PARTNER, 'hop', .9),
            eggs.line(SINKER, '……到这儿。记上了。')),
    2: jump(2, eggs.line('B', '这回够到栏杆了！', either=True), eggs.pose(eggs.PARTNER, 'hop', .9),
            eggs.line(SINKER, '又高了一截。')),
    3: jump(3, eggs.line('A', '……我全湿了。', either=True),
            eggs.face(BOBBER, SINKER), eggs.wait(.7), eggs.line(BOBBER, '……看见了？'),
            eggs.wait(.6), eggs.face(SINKER, BOBBER), eggs.wait(.8), eggs.line(SINKER, '看见了。'),
            eggs.line(BOBBER, '比咱们那条跳得还高。'), eggs.line(SINKER, '嗯。还高。'),
            eggs.emote('B', 'heart'), eggs.line('B', '他们说话了！', either=True)),
    4: jump(4, eggs.line('A', '又是我！', either=True)),
}
FIRST_STEPS = (eggs.go(eggs.PARTNER, *AT), eggs.face(eggs.PARTNER, 'south'), eggs.wait(.4))
STARTS, CARPS = {}, ()


def chooses(f, scene):
    """Which jump it is today."""
    scene['carp'] = n = min(MOST+1, f.lake_leaps()+1)
    scene['next'] = STARTS[n]


CARPS = (*FIRST_STEPS, eggs.run(chooses))
for _n, _steps in BLOCKS.items():
    STARTS[_n] = len(CARPS)
    CARPS += _steps

GYARADOS = (
    eggs.go(eggs.PARTNER, *AT), eggs.face(eggs.PARTNER, 'south'), eggs.wait(.4), eggs.run(dives), eggs.wait(1),
    eggs.face(BOBBER, 'south'), eggs.face(SINKER, 'west'),
    eggs.together(eggs.emote(BOBBER, 'alert', 1.2), eggs.emote(SINKER, 'alert', 1.2)),
    eggs.line('B', '它把背放低了。……后面有好多小的！', either=True), eggs.wait(1.6), eggs.sound('clap'),
    eggs.together(eggs.pose(BOBBER, 'hop', 1.2), eggs.pose(SINKER, 'hop', 1.2),
                  eggs.emote(BOBBER, 'note'), eggs.emote(SINKER, 'note')),
    eggs.wait(.1), eggs.run(lies), eggs.run(lands), eggs.mark(), eggs.run(seen), eggs.line('A', '一个都没掉队。', either=True))


def ready(f):
    """Whether the brothers sit there with their rods, and it is another visit than the last one."""
    if NET not in f.flags or ASKED not in f.flags or f.sky in RAIN or f.lake_visit == f.egg_morning():
        return False
    return all(who['doing'] == 'fish' and not who['moving'] for who in map(f.lake_folk_of, (BOBBER, SINKER)))


EGGS = (Egg(
    CARP, '跳得最高的鲤鱼王', 'starfall_lake', at=AT, place=DEEP, hint=HINT, reach=HINT*TILE,
    who=eggs.family('magikarp', 'small', 'big'),
    label='栈道边的深水', verb='让它下水', when=ready, again='always', hush='嘘，看它跳。',
    local=('浮伯', '这段水最深。谁家有条爱跳的鱼，准能跳得高。', '沉叔那根柱子，还等着刻鱼呢。……我可没跟他说话。'), local_at=(40, 21),
    cast={BOBBER: Cast(spot=BOBBER, face='north'), SINKER: Cast(spot=SINKER, face='south')},
    # Both stand at the platform, beside the way of the jump and not under it.
    front=(37, 21, 39, 23), sides=(((36, 22), (36, 23)), ((41, 22), (42, 22))),
    takes={
        'small': Take(steps=CARPS, short=CARPS, note='它在栈道边使劲跳。柱子上那道刻痕，是它的。', gift=(('bait', 2),),
                      picture=Picture(ground='water', partner=(80, 42, 'east'))),
        'big': Take(steps=GYARADOS, short=GYARADOS, note='它把背放低，让小的们一条一条跳过去。', gift=(('bait', 2),),
                    picture=Picture(ground='water', partner=(80, 84, 'west'))),
    }),)


class LakeCarp:
    """Mixed into LakeFolk."""

    def init_lake_carp(self):
        self.lake_leap = None  # what the page draws of the scene: dict(n, at, form, shiny, scale)
        self.lake_visit = None  # the morning on which it jumped, until they leave the lake

    def lake_leaps(self):
        """How often it has jumped so far, 0 to 3."""
        return int(self.flags.get('lake_leaps', 0))

    def lake_deep_open(self):
        """Whether the deep water is a place at all now; for whom, says lake_deep_button."""
        return not self.egg_scene and ready(self)

    def lake_deep_button(self, i, spots):
        """Only whoever can let a partner jump has the button. It is wherever the partner notices the water, and
        comes before fishing and riding there; right beside somebody the key is theirs."""
        spot = next((s for s in spots if s['id'] == DEEP), None)
        if not spot:
            return
        egg = eggs.TABLE[CARP]
        if self.egg_far(egg, i) > HINT*TILE or self.egg_offer(egg, i) != 'on':
            spots.remove(spot)
            return
        spot['verb'] = egg.verb
        at = self.players[i]['pos']
        if not any(dist(at, who['pos']) < BESIDE for who in self.lake_folk.values()):
            spot['first'] = True

    def lake_carp_plays(self):
        s = self.egg_scene
        return bool(s and s['egg'].id == CARP and s['home'] is None)

    def tick_lake_carp(self):
        if self.lake_leap and not self.lake_carp_plays():
            self.lake_leap = None  # they walked away in the middle
        if self.lake_visit is not None and not any(
                p['region'] == LAKE and not self.offline[i] for i, p in enumerate(self.players)):
            self.lake_visit = None

    def lake_leap_view(self):
        leap = self.lake_leap
        out = dict(leap, at=round(leap['at'], 2))
        return dict(out, times=times(leap['n']), way=[AT, SOUTH, NORTH]) if leap['n'] else dict(
            out, times=[HOP, UP_AGAIN, UP_AGAIN+HOP], way=[AT, REST], little=LITTLE, air=LITTLE_AIR)
