"""Easter egg 7 of Shipwreck Bay, the fire brigade (story_script.md): a Water partner in front puts out
the burning straw at the crossroads, gets a bucket for a helmet and leads the way. The trainers then
carry water themselves: three presses save a house that still stands, and it needs no rebuilding.

On quiet days a partner that can may water the vegetable patch of the aunt. Whoever got the bucket wears it
until the trainer leaves the bay.
"""
from creatures.field_data import ability
from i18n import say
from stories import eggs
from stories.bay_data import AUNT, BAY, BRIGADE, DOUSED, FIRE, PAIL, SAVABLE, SAVED
from stories.eggs import (Cast, Egg, Picture, Take, emote, face, go, line, mark, pose, prop, run, sound,
                          together, wait)

EGG = 'bay_brigade'


def spray(count):
    """One mouthful of water on the straw, drawn by campfire() in web/bay.js."""
    def pour(f, scene):
        f.bay_work[FIRE] = [count, f.now]
        if count == 3:
            f.bay_douse(scene['seat'])
    return together(pose('partner', 'puff', .7), sound('splash'), run(pour)), wait(.5)


# Whose head carries a bucket, seen in pictures from the front and from the side. For all others
# (long necks, fish, those that lean forward) it stands at their feet.
HEADS = ('squirtle', 'wartortle', 'psyduck', 'poliwag', 'poliwhirl', 'poliwrath', 'marill', 'azumarill', 'wooper')
FEET = '_feet'


def helmet(f, scene):
    """The bucket of this very partner, however tall it is."""
    form = scene['cast']['partner']['form']
    scene['props']['pail'] = form if form in HEADS else form+FEET
    f.bay_wear(scene['seat'])


def begin(f, seats):
    f.flags[BRIGADE] = '1'


def brigade(*thanks):
    return Take(
        steps=(
            go('partner', 46, 33, run=True), face('partner', 'north'), *spray(1),
            face('partner', 'south'), wait(.4), face('partner', 'north'), *spray(2), *spray(3), mark(),
            go('aunt', 45, 33, run=True), face('aunt', 'east'), face('partner', 'south'),
            line('aunt', '好孩子！那边，那边还有！'),
            run(helmet), sound('itemGet'), together(pose('partner', 'hop', .9), emote('partner', 'note')), *thanks),
        note='它顶着水桶当头盔，带着大家去救火。' if len(thanks) == 2 else '它守着自己的水桶，带着大家去救火。', done=begin,
        picture=Picture(ground='dirt', cast=(('aunt', 52, 78, 'east'),), partner=(92, 84, 'south')))


EGGS = (Egg(
    EGG, '消防队', 'shipwreck_bay', at=(46, 32), place=FIRE, who={**eggs.of_type('water', 'beside'), **eggs.forms(HEADS, 'worn')}, verb='浇水',
    label='路口的火', when=lambda f: f.bay_visible(FIRE) and f.bay_phase() in ('burn', 'ready'), grows=False,
    cast={'aunt': Cast(spot=AUNT)}, props={'pail': (46, 33)},
    takes={
        'worn': brigade(line('', '海生婶把一只水桶倒扣在它头上，正好当头盔。'), line('B', '它走路都挺起胸了。走，我们也提水去！')),
        'beside': brigade(line('', '海生婶把一只水桶放在它脚边：这只归它了。'), line('B', '它把胸都挺起来了。'), line('A', '走，我们也提水去！')),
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

    def bay_pails(self):
        """By seat: where the partner in front has its bucket, 'head', 'feet' or ''. It stays in the bay."""
        return ['' if str(i) not in self.flags.get(PAIL, '') or ability(p['lead']) != '渡水' else
                'head' if p['lead'] in HEADS else 'feet' for i, p in enumerate(self.players)]

    def tick_bay_pails(self):
        worn = self.flags.get(PAIL)
        if worn:
            kept = ''.join(i for i in worn if self.players[int(i)]['region'] == BAY)
            if kept != worn:
                self.flags.pop(PAIL)
                if kept:
                    self.flags[PAIL] = kept

    def bay_saved(self, n):
        return SAVED+str(n) in self.flags

    def bay_can_save(self, n):
        """A house that still stands and has not been wetted yet, once the brigade is on its way."""
        return (BRIGADE in self.flags and n in SAVABLE and not self.bay_saved(n)
                and self.bay_phase() in ('burn', 'ready') and self.bay_state(n) in ('whole', 'burning'))

    def bay_save_house(self, i, n):
        self.flags[SAVED+str(n)] = '1'
        self.bay_set_house(n, 'out')
        self.stats[i]['rescues'] += 1
        left = sum(self.bay_can_save(k) for k in SAVABLE)
        done = sum(self.bay_saved(k) for k in SAVABLE)
        if not left:
            self.bay_note(say('消防队保住了{n}间屋子。', n=done))
        self.announce(say('这间保住了！还有{left}间。', left=left) if left else '能保的都保住了！海生婶在那边朝你们挥手。')
