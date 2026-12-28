"""Easter egg 7 of Shipwreck Bay, the fire brigade (story_script.md): a Water partner in front puts out
the burning straw at the crossroads, gets a bucket for a helmet and leads the way. The trainers then
carry water themselves: three presses save a house that still stands, and it needs no rebuilding.

On quiet days a partner that can may water the vegetable patch of the aunt. Whoever got the bucket wears it
until the trainer leaves the bay; its huts and the hold belong to it.

Everything the egg changes is written in one step, at the third mouthful (begin): whatever ends the scene
before it leaves the fire burning and the egg waiting, and nothing after it can be lost.
"""
from math import dist

from creatures.field_data import FORMS, ability
from i18n import say
from stories import eggs
from stories.bay_data import AUNT, BAY, BRIGADE, CALLS_FROM, DOUSED, FIRE, GIVEN, HOUSE_NAME, LIVED_IN, NEXT_HOUSE, PAIL, PHOTO, SAVABLE, SAVED, WITHIN
from stories.eggs import (Cast, Egg, Picture, Take, emote, face, go, line, mark, pose, prop, run, sound,
                          together, wait)
from world.places import SPOTS
from world.regions import TILE, TOWN, center

EGG = 'bay_brigade'
THIRSTY, LAMP_HINT = 'bay_thirsty', 'bay_lamp_hint'  # in seen: these hints were given


def spray(count):
    """One mouthful of water on the straw, drawn by campfire() in web/bay.js."""
    def pour(f, scene):
        f.bay_work[FIRE] = [count, f.now]
    last = (mark(),) if count == 3 else ()
    return together(pose('partner', 'puff', .7), sound('splash'), run(pour), *last), wait(.5)


# Whose head carries a bucket, seen in pictures from the front and from the side. For all others
# (long necks, long ears, fish, those that lean forward) it stands at their feet.
HEADS = ('squirtle', 'wartortle', 'psyduck', 'poliwag', 'poliwhirl', 'poliwrath', 'marill', 'wooper')
FEET = '_feet'
# Everybody who can put a fire out.
WATER = {**eggs.of_type('water', 'beside'), **{f: 'beside' for f in FORMS if ability(f) == '渡水'}, **eggs.forms(HEADS, 'worn')}


def helmet(f, scene):
    """The bucket of this very partner, however tall it is."""
    form = scene['cast']['partner']['form']
    scene['props']['pail'] = form if form in HEADS else form+FEET


def begin(f, seats):
    seat = f.egg_scene['seat']
    f.bay_douse(seat)
    f.flags[BRIGADE] = 'w'+''.join(str(n) for n in SAVABLE if f.bay_state(n) in ('whole', 'burning'))  # these wait for them
    f.bay_wear(seat)


def brigade(*thanks):
    return Take(
        steps=(
            go('partner', 46, 33, run=True), face('partner', 'north'), *spray(1),
            face('partner', 'south'), wait(.4), face('partner', 'north'), *spray(2), *spray(3),
            go('aunt', 45, 33, run=True), face('aunt', 'east'), face('partner', 'south'),
            line('aunt', '好孩子！那边，那边还有！'),
            run(helmet), sound('itemGet'), together(pose('partner', 'hop', .9), emote('partner', 'note')), *thanks),
        note='它顶着水桶当头盔，带着大家去救火。' if len(thanks) == 2 else '它守着自己的水桶，带着大家去救火。', done=begin,
        picture=Picture(ground='dirt', cast=(('aunt', 52, 78, 'east'),), partner=(92, 84, 'south')))


EGGS = (Egg(
    EGG, '消防队', 'shipwreck_bay', at=(46, 32), place=FIRE, who=WATER, verb='浇水',
    label='路口的火', when=lambda f: f.bay_visible(FIRE) and f.bay_phase() in ('burn', 'ready'), grows=False,
    cast={'aunt': Cast(spot=AUNT)}, props={'pail': (46, 33)},
    takes={
        'worn': brigade(line('', '海生婶把一只水桶倒扣在它头上，正好当头盔。'), line('B', '它走路都挺起胸了。走，我们也提水去！', either=True)),
        'beside': brigade(line('', '海生婶把一只水桶放在它脚边：这只归它了。'), line('B', '它把胸都挺起来了。', either=True), line('A', '走，我们也提水去！', either=True)),
    }),)


class BayBrigade:
    """Mixed into BayStory."""

    def bay_douse(self, i):
        if DOUSED not in self.flags:
            self.flags[DOUSED] = '扑灭了路口的小火。'
            self.stats[i]['rescues'] += 1
            self.bay_note(self.flags[DOUSED])

    def bay_wear(self, i):
        self.flags[PAIL] = ''.join(sorted({*self.flags.get(PAIL, ''), str(i)}))

    def bay_can_pour(self, i):
        """Whether the partner in front has water."""
        return self.players[i]['lead'] in WATER

    def bay_pails(self):
        """By seat: where the partner in front has its bucket, 'head', 'feet' or ''. It stays in the bay."""
        s = self.egg_scene
        coming = s and s['egg'].id == EGG and 'pail' not in s['props'] and s['seat']  # not handed over yet
        return ['' if str(i) not in self.flags.get(PAIL, '') or not self.bay_can_pour(i) or coming is not None and coming == i
                else 'head' if p['lead'] in HEADS else 'feet' for i, p in enumerate(self.players)]

    def bay_wait_fire(self, i):
        """The button at the fire while the scene cannot begin yet, for instance during the news of a
        present: it begins as soon as it can, for as long as they stay beside it."""
        self.bay_thirst[i] = 1
        self.notice(i, say('{mon}含着一大口水，等大家都空出手就喷！', mon=FORMS[self.players[i]['lead']]))

    def bay_hint(self, i):
        """Said once when somebody comes near: what a Water partner can do here, and whom the old photo is for."""
        p = self.players[i]
        if self.offline[i] or self.solo and i or self.busy(i, include_walk=False):
            return
        if (p['region'] == BAY and THIRSTY not in self.seen[i] and self.bay_visible(FIRE) and self.bay_can_pour(i)
                and self.bay_phase() in ('burn', 'ready') and not self.egg_scene
                and dist(p['pos'], center(*eggs.TABLE[EGG].at)) <= 4*TILE):
            self.seen[i][THIRSTY] = 1
            self.notice(i, say('{mon}盯着火堆，鼓起了腮帮子。走过去，选「浇水」！', mon=FORMS[p['lead']]))
        elif (p['region'] == TOWN and LAMP_HINT not in self.seen[i] and PHOTO in self.flags and GIVEN not in self.flags
                and dist(p['pos'], center(SPOTS['lamplight']['x'], SPOTS['lamplight']['y'])) <= 7*TILE):
            self.seen[i][LAMP_HINT] = 1
            self.notice(i, '灯塔下的电龙闻了闻，朝你的背包抬起头来。那张旧照就在包里。')

    def tick_bay_brigade(self):
        for i in self.bay_seats():
            self.bay_hint(i)
        for i, waits in enumerate(self.bay_thirst):
            p = self.players[i]
            if waits and (self.egg_scene or self.offline[i] or p['region'] != BAY or not self.bay_visible(FIRE)
                          or dist(p['pos'], center(*eggs.TABLE[EGG].at)) > 4*TILE):
                self.bay_thirst[i] = 0
            elif waits and self.egg_offer(eggs.TABLE[EGG], i) == 'on':
                self.bay_thirst[i] = 0
                self.egg_press(eggs.TABLE[EGG], i)
        # Cut off before the third mouthful, the fire grows again.
        if FIRE in self.bay_work and not self.egg_scene and self.now-self.bay_work[FIRE][1] > 3:
            del self.bay_work[FIRE]
        worn = self.flags.get(PAIL)
        if worn:
            kept = ''.join(i for i in worn if self.players[int(i)]['region'] in WITHIN)
            if kept != worn:
                self.flags.pop(PAIL)
                if kept:
                    self.flags[PAIL] = kept

    def bay_saved(self, n):
        """How a house looks since the brigade saved it: 'saved', 'whole' when no fire had touched it, or ''."""
        kept = self.flags.get(SAVED+str(n), '')
        return kept if kept in LIVED_IN else kept and 'saved'

    def bay_waits(self, n):
        """Whether this house stands until they come: it stood when the brigade began. Older saves have no such list."""
        kept = str(self.flags.get(BRIGADE, ''))
        return kept.startswith('w') and str(n) in kept

    def bay_can_save(self, n):
        """A house that still stands and has not been wetted yet, once the brigade is on its way."""
        return (BRIGADE in self.flags and n in SAVABLE and not self.bay_saved(n)
                and self.bay_phase() in ('burn', 'ready') and self.bay_state(n) in ('whole', 'burning'))

    def bay_next_house(self):
        """The house Auntie Pearl calls them to, or None when nothing is left to save."""
        return next((n for n in NEXT_HOUSE if self.bay_can_save(n)), None)

    def bay_save_house(self, i, n):
        called = self.bay_next_house()
        self.flags[SAVED+str(n)] = 'whole' if self.bay_state(n) == 'whole' else 'saved'
        self.bay_set_house(n, self.bay_saved(n))
        self.stats[i]['rescues'] += 1
        left = sum(self.bay_can_save(k) for k in SAVABLE)
        done = sum(map(bool, map(self.bay_saved, SAVABLE)))
        if not left:
            self.bay_note(say('消防队保住了{n}间屋子。', n=done))
        self.want_save = True
        if not left:
            return self.announce('能保的都保住了！')
        goes, house = self.bay_next_house(), HOUSE_NAME[self.bay_next_house()]
        self.announce(say('这间保住了！还有{left}间。海生婶在{house}那边招手呢！', left=left, house=house) if goes == called
                      else say('这间保住了！还有{left}间。海生婶往{house}跑过去了！', left=left, house=house))

    def bay_calls(self):
        """What Auntie Pearl says while a house is left: at the house itself, or still on her way there."""
        n = self.bay_next_house()
        if dist(self.bay_pair[AUNT].pos, center(*CALLS_FROM[n])) <= 2*TILE:
            if self.bay_state(n) == 'whole':
                return (('海生婶', '火星落到屋顶上了！快，趁还没烧起来，把它浇透！'),)
            return (('海生婶', '这间还立着！快，往屋顶上浇！'),)
        return (('海生婶', say('{house}还立着！我先跑过去，你们快来！', house=HOUSE_NAME[n])),)
