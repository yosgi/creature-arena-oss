"""What is left of the old chapter one: the goal of the Maple gym and the state fields of old
saves.
Its story was removed, and Maple town now lives in maple_town.py. The chapter1 field is read and
written unchanged, because chapter five still uses eggs.xiaoman; both go when chapter five is
redesigned. There are no panels or dialogues here, and nothing is blocked.
"""
import copy

from stories.episode import Episode

# Signposts and the red mark (signs.goal): inside chapter one point at the Maple gym first.
GOALS = ['maple']
PUP_STATES = ('lost', 'escort', 'home')
SHELTER_STATES = ('lost', 'rescued', 'hatched')
XIAOMAN_STATES = ('carried', 'taken')
HOW = (None, 'fight', 'lure')


def fresh_state():
    return dict(lost=dict(pup='lost', seat=None, met=False, done=False),
                eggs=dict(shelter=dict(state='lost', how=None, at=None),
                          xiaoman=dict(state='carried', holder='小满')))


def _dict(v):
    return v if isinstance(v, dict) else {}


class ChapterOne:
    def init_ch1(self):
        self.ch1 = fresh_state()

    def ch1_goals(self, i):
        return [k for k in GOALS if self.seen[i].get(k) != '胜利']

    def ch1_state(self):
        return copy.deepcopy(self.ch1)

    def load_ch1(self, v):
        """Without this part (old saves) keep the initial state; bad entries fall back to their
        defaults one by one.
        """
        self.init_ch1()
        v = _dict(v)
        lost, mine = _dict(v.get('lost')), self.ch1['lost']
        if lost.get('pup') in PUP_STATES:
            mine['pup'] = lost['pup']
        mine['met'] = lost.get('met') is True
        mine['done'] = lost.get('done') is True and mine['met'] and mine['pup'] == 'home'
        # Nobody follows any more, so an escort in an old save no longer takes the slot.
        if mine['pup'] == 'escort':
            mine['pup'] = 'home'
        eggs = _dict(v.get('eggs'))
        shelter, egg = _dict(eggs.get('shelter')), self.ch1['eggs']['shelter']
        if shelter.get('state') in SHELTER_STATES:
            egg['state'] = shelter['state']
        if egg['state'] != 'lost':
            egg['how'] = shelter.get('how') if shelter.get('how') in HOW else None
            at = shelter.get('at')
            egg['at'] = at if type(at) in (int, float) else None
        own = _dict(eggs.get('xiaoman'))
        if own.get('state') in XIAOMAN_STATES:
            self.ch1['eggs']['xiaoman']['state'] = own['state']
            if own['state'] == 'taken':
                self.ch1['eggs']['xiaoman']['holder'] = None


EPISODE = Episode(
    'chapter1', ChapterOne,
    start=lambda f: f.init_ch1(),
    chapter=1,
    chapter_goals=lambda f, i: f.ch1_goals(i),
    save_key='chapter1',
    save=lambda f: f.ch1_state(),
    load=lambda f, value: f.load_ch1(value))
