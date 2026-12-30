"""Easter eggs 11 and 12 on North Wind Mountain (docs/story_script.md, eggs.py).

11: a partner of fire makes the last of Tang's snowmen a head shorter and runs off to the bridge ashamed; one of ice
breathes on another, and that one shines for ever. 12: Machamp and a leading partner of its own family put their hands
on the old stump, while Mubo looks on; the grown one lasts from noon to dusk, and then the stump gives in.
"""
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take
from stories.north_data import MACHAMP, MUBO, SNOW, STUMP, TANG
from world.sky import RAIN

SNOWMEN, ARMS = 'north_snowmen', 'north_arms'
SHORT, SHINES, STOOL = 'north_snow_short', 'north_snow_shines', 'north_stool'  # what stays, in flags
P = eggs.PARTNER
BESIDE = 43, 6  # where Tang comes to look: between her door and the row, in the picture


# ---- What stays ----
def melts(f, scene):
    f.flags[SHORT] = f.egg_morning()
    f.want_save = True


def freezes(f, scene):
    f.flags[SHINES] = 1
    f.want_save = True


def breaks(f, scene):
    f.flags[STOOL] = 1
    f.want_save = True


def wrestles(f, scene):
    f.n_arms = f.now


def lets_go(f, scene):
    f.n_arms = None


def calls(text, later):
    """What Tang calls: over the gorge, or to her grandfather beside her."""
    return eggs.run(lambda f, scene: f.egg_say(TANG, later if f.north_step() == 'done' else text))


def comes(*people):
    """Whoever takes part begins where they stand at this hour."""
    def place(f, scene):
        for key in people:
            who = f.north_folk_of(key)
            scene['cast'][key].update(pos=list(who['pos']), face=who['face'])
    return eggs.run(place)


def leaves(*people):
    """They walk back to what they were doing from where the scene has taken them."""
    def place(f, scene):
        for key in people:
            f.north_folk_of(key).update(pos=list(scene['cast'][key]['pos']), path=None)
    return eggs.run(place)


# ---- When ----
def snow_open(f):
    return (f.north_step() in ('gather', 'done') and not f.n_show and f.north_outside(TANG)
            and not f.north_evening() and not f.north_folk_of(TANG)['moving'] and f.north_folk_of(TANG)['goal'][1] < 9 and f.flags.get(SHORT) != f.egg_morning())


def arms_open(f):
    mubo = f.north_folk_of(MUBO)
    return (f.north_step() == 'done' and mubo['doing'] == 'stump' and not mubo['moving'] and f.sky not in RAIN
            and STOOL not in f.flags)


FIRE = (
    comes(TANG), eggs.together(eggs.go(P, 46, 7), eggs.go(TANG, *BESIDE, run=True)), eggs.face(P, 'west'), eggs.face(TANG, P), eggs.wait(.5),
    eggs.pose(P, 'gaze', 1), eggs.run(melts), eggs.sound('bump'), eggs.wait(.9), eggs.emote(TANG, 'alert', 1.2), eggs.emote(P, 'alert', 1.2), eggs.pose(P, 'shake', .7), eggs.go(P, 45, 8), eggs.go(P, 40, 8, run=True),
    eggs.face(P, 'west'), eggs.pose(P, 'puff', 1.4), eggs.face(TANG, P), eggs.pose(TANG, 'hop', 1),
    eggs.line(TANG, '没关系——！它本来就太胖了——！'), eggs.mark(), eggs.face(P, TANG), eggs.pose(P, 'nod', .8), leaves(TANG))
FIRE_AGAIN = (
    comes(TANG), eggs.together(eggs.go(P, 46, 7), eggs.go(TANG, *BESIDE, run=True)), eggs.face(P, 'west'), eggs.face(TANG, P), eggs.wait(.5), eggs.run(melts),
    eggs.pose(P, 'shake', .7), eggs.line(TANG, '它又瘦了一点！'), leaves(TANG))
ICE = (
    comes(TANG), eggs.together(eggs.go(P, 46, 7), eggs.go(TANG, *BESIDE, run=True)), eggs.face(P, 'west'), eggs.wait(.5), eggs.pose(P, 'puff', 1.4), eggs.run(freezes), eggs.sound('itemGet'), eggs.wait(1.2),
    eggs.face(TANG, P), eggs.emote(TANG, 'heart'), eggs.pose(TANG, 'hop', 1.4),
    calls('它在发光——！爷爷你看见没有——！', '它在发光——！爷爷你快来看——！'), eggs.wait(2.6), eggs.mark(), eggs.pose(P, 'hop', .9), leaves(TANG))
TO_THE_STUMP = (
    comes(MUBO), eggs.together(eggs.go(MUBO, 25, 19), eggs.go(MACHAMP, 28, 17), eggs.go(P, 26, 17)),
    eggs.face(MACHAMP, 'west'), eggs.face(P, 'east'), eggs.face(MUBO, P), eggs.wait(.6), eggs.run(wrestles))
SMALL = (
    *TO_THE_STUMP, eggs.pose(P, 'shake', 1.2), eggs.pose(P, 'hop', 1.6), eggs.line('', '它又推又蹦，使足了劲。怪力的手一动也不动。'),
    eggs.pose(MACHAMP, 'nod', .8), eggs.line('', '怪力咳了一声，自己把手放倒了。'), eggs.run(lets_go), eggs.pose(P, 'hop', 1.4),
    eggs.line(MUBO, '老伙计，你也有输的时候啊。'), eggs.mark(), eggs.emote(MACHAMP, 'heart'))
MIDDLE = (
    *TO_THE_STUMP, eggs.pose(MACHAMP, 'lean', 1.1), eggs.pose(P, 'lean', 1.1), eggs.pose(MACHAMP, 'lean', 1.1), eggs.sound('bump'),
    eggs.line('', '木桩吱吱地响。倒过来，又倒过去。'), eggs.together(eggs.pose(MACHAMP, 'shake', 1.4), eggs.pose(P, 'shake', 1.4)),
    eggs.pose(MACHAMP, 'nod', .8), eggs.line('', '怪力又咳了一声。这一次，咳得晚了一点。'), eggs.run(lets_go), eggs.pose(P, 'hop', 1.4),
    eggs.line(MUBO, '老伙计，你也有输的时候啊。'), eggs.mark(), eggs.emote(MACHAMP, 'heart'))
BIG = (
    *TO_THE_STUMP, eggs.together(eggs.pose(MACHAMP, 'shake', 2), eggs.pose(P, 'shake', 2)), eggs.line('', '四只手对四只手。谁也没动。'), eggs.wait(1.5),
    eggs.line('', '影子从左边，慢慢转到了右边。'), eggs.together(eggs.pose(MACHAMP, 'shake', 1.6), eggs.pose(P, 'shake', 1.6)),
    eggs.run(breaks), eggs.sound('rockSearch'), eggs.run(lets_go), eggs.together(eggs.pose(MACHAMP, 'hop', .8), eggs.pose(P, 'hop', .8)),
    eggs.line('', '「咔」的一声。桩子先断了。'), eggs.line(MUBO, '行，行，算平手。剩下这截，正好给我当凳子。'), eggs.mark(),
    eggs.together(eggs.emote(MACHAMP, 'heart'), eggs.emote(P, 'heart')), eggs.wait(1))

EGGS = (
    Egg(SNOWMEN, '不会化的雪人', 'north_wind', at=(45, 6), place=SNOW, verb='凑近看看', hint=5, again='day', grows=False,
        who={**eggs.of_type('ice', 'ice'), **eggs.of_type('fire', 'fire')}, when=snow_open, hush='嘘，看它要干什么。',
        cast={TANG: Cast(look=3, outfit='rose_dress', at=(44, 5), face='east', scale=.84)}, local=('小棠', '太阳一出来，它们就矮一点。'), local_at=(44, 5),
        takes={
            'fire': Take(steps=FIRE, short=FIRE_AGAIN, note='它只是凑近看了一眼。雪人矮了一截，它跑得比谁都快。', gift=(('snack', 1),),
                         picture=Picture(ground='snow', cast=((TANG, 40, 74, 'east'),), partner=(116, 80, 'east'))),
            'ice': Take(steps=ICE, note='它轻轻吹了一口气。这一个，春天来了也不会化。', gift=(('snack', 1),),
                        picture=Picture(ground='snow', sky='night', cast=((TANG, 44, 78, 'east'),), partner=(116, 80, 'west'))),
        }),
    Egg(ARMS, '四只手对四只手', 'north_wind', at=(27, 18), place=STUMP, verb='比一比', hint=6, grows=True,
        who=eggs.family('machop', 'small', 'middle', 'big'), when=arms_open, hush='嘘，正比着呢。',
        # The page of this map draws Mubo itself, with his hat and stick (north_folk_view), so here he is a speck.
        cast={MUBO: Cast(look=20, at=(26, 18), face='north', scale=.001), MACHAMP: Cast(spot=MACHAMP, form='machamp', bond=MACHAMP, face='west')},
        front=(25, 16, 29, 18), sides=(((27, 20), (28, 20)), ((30, 18), (30, 19))),
        takes={
            'small': Take(steps=SMALL, note='它赢了。怪力咳嗽的时候，大家都装作没听见。', gift=(('snack', 1),),
                          picture=Picture(ground='snow', things=(('nw_stump', 80, 74),), cast=((MACHAMP, 104, 76, 'west'),), partner=(56, 76, 'east'))),
            'middle': Take(steps=MIDDLE, note='这一次，怪力咳得晚了一点。', gift=(('snack', 1),),
                           picture=Picture(ground='snow', things=(('nw_stump', 80, 74),), cast=((MACHAMP, 104, 76, 'west'),), partner=(56, 76, 'east'))),
            'big': Take(steps=BIG, note='从中午比到傍晚。先认输的是木桩。', gift=(('snack', 2),),
                        picture=Picture(ground='snow', sky='dusk', things=(('nw_stump', 80, 74, 1),), cast=((MACHAMP, 108, 76, 'west'),), partner=(52, 76, 'east'))),
        }),
)


class NorthEggs:
    """Mixed into NorthStory."""

    def init_north_eggs(self):
        self.n_arms = None  # since when they have been at it

    def north_egg_cast(self):
        """The people and partners of this mountain whom a scene draws meanwhile."""
        s = self.egg_scene
        return set(s['cast']) if s and s['egg'].id in (SNOWMEN, ARMS) else set()

    def north_egg_view(self):
        out = dict(away=sorted(self.north_egg_cast()), short=self.flags.get(SHORT) == self.egg_morning(), shines=SHINES in self.flags, stool=STOOL in self.flags)
        if self.n_arms is not None and self.north_egg_cast():
            out['arms'] = round(self.now-self.n_arms, 2)
        return out
