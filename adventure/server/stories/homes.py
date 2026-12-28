"""The houses of Maple town and of the fishing village, and the floors of Sprout Biotech: people to
talk to, and small things to do with one's hands.

Nothing here opens a panel. A press answers with a line over the thing, and the page draws the rest
by the server clock (web/rooms/), so both trainers see the same cup being filled. What stays (the
grown seedling, the lit lanterns, handprints) is in the shared flags; everything else is gone with
the room. Presents come once and for both trainers, wherever the friend is.
"""
from math import dist

from i18n import say
from stories.bay_data import HOUSE_LINES
from stories.bay_folk import HOSTS_AT
from stories.episode import Episode
from stories.homes_data import (BAY_ROOMS, CARDS, GROWING, GROWN, HOSTS, LAMP, LANTERNS, LIGHTING,
                                LIT, PRINTS, PRIZES, PUDDING, SEEDLING, SKY, THINGS, TOGETHER)
from world.places import SPOTS
from world.regions import TILE, Z, center

ROOMS = {Z(row[0]) for row in (*HOSTS.values(), *THINGS.values())}  # includes Sprout's floors
MAPLE = Z('maple_bridge')
SAY_TIME = 5.5  # seconds a line stays up
REST = .5  # seconds between two uses of the same thing
CLOSE = 6  # two uses by different people within this many seconds count as together


def register(places):
    for key, (room, x, y, name, look, outfit, *_) in HOSTS.items():
        places.spot(key, Z(room), x, y, name, 'story', trainer=look, outfit=outfit, home=True,
                    verb='对话')
    for key, (room, x, y, name, verb, _) in THINGS.items():
        places.spot(key, Z(room), x, y, name, 'story', home=True, verb=verb)


class Homes:
    def init_homes(self):
        self.homes_says = {}  # place -> [time, line]
        self.homes_acts = {}  # place -> [number of uses, time, seat]
        self.homes_used = {}  # place -> time of the last use by each seat
        self.homes_turn = {}  # (seat, place) -> lines heard

    def homes_say(self, key, text):
        self.homes_says.pop(key, None)  # the newest line is drawn over the others
        self.homes_says[key] = [self.now, text]

    def homes_count(self, flag):
        value = self.flags.get(flag)
        return int(value) if isinstance(value, str) and value.isdigit() else 0

    def homes_give(self, i, who, item):
        """A present for both trainers; only the caller knows that it is the first time."""
        self.want_save = True
        for seat in self.team(i):
            self.big(seat, say('{who}送了你{item}', who=who, item=self.stow(seat, item, 1)))

    def homes_touch(self, i, key):
        self.seen[i].setdefault(key, SPOTS[key]['name'])
        if key in HOSTS:
            return self.homes_talk(i, key)
        count, at, _ = self.homes_acts.get(key, (0, -9, 0))
        if self.now-at < REST:
            return
        self.players[i]['face'] = 4
        self.homes_acts[key] = [count+1, self.now, i]
        used = self.homes_used.setdefault(key, [-99, -99])
        used[i] = self.now
        if self.solo:
            used[1-i] = self.now  # the companion joins in
        text = self.homes_result(i, key, count)
        if (key in TOGETHER and self.now-used[1-i] < CLOSE
            and self.players[1-i]['region'] == self.players[i]['region']
            and (not self.solo or count % 2)):
            text = TOGETHER[key]
        self.homes_say(key, text)

    def homes_talk(self, i, key):
        name, lines, gift = HOSTS[key][3], HOSTS[key][6], HOSTS[key][7]
        p = self.players[i]
        x, y = center(SPOTS[key]['x'], SPOTS[key]['y'])
        dx, dy = x-p['pos'][0], y-p['pos'][1]
        if abs(dx)+abs(dy) > 6:
            p['face'] = (6 if dx > 0 else 2) if abs(dx) > abs(dy) else 0 if dy > 0 else 4
        n = self.homes_turn.get((i, key), 0)
        self.homes_turn[i, key] = n+1
        self.homes_say(key, lines[n % len(lines)])
        flag = 'home_gift:'+key
        if gift and flag not in self.flags:
            self.flags[flag] = '1'
            self.homes_give(i, name, gift)

    def homes_attends(self, i):
        """The host a trainer talks to at home, while the present is shown and the line stays up: their
        partner keeps off the host."""
        p = self.players[i]
        near = [(dist(at, p['pos']), at) for key, (then, _) in self.homes_says.items()
                if key in HOSTS and SPOTS[key]['z'] == p['region'] and (self.panel[i] or self.now-then < SAY_TIME)
                for at in [center(SPOTS[key]['x'], SPOTS[key]['y'])]]
        return min(near)[1] if near and min(near)[0] < 2*TILE else None

    def homes_result(self, i, key, count):
        """What a thing does, and the line it answers with."""
        lines = THINGS[key][5]
        if key == 'home_seedling':
            return self.homes_step(i, SEEDLING, GROWN, GROWING) or lines[count % len(lines)]
        if key == 'home_light':
            return self.homes_step(i, LANTERNS, LIT, LIGHTING) or lines[0]
        if key == 'sprout_pudding':
            return self.homes_step(i, PUDDING, 1, lines) or lines[count % len(lines)]
        if key == 'home_scope':
            self.homes_step(i, SKY, len(lines), lines)
        elif key == 'home_letter':
            return self.homes_letter(i, lines[count % len(lines)])
        elif key == 'home_ring':
            friend = 1-i
            if (not self.solo and not self.offline[friend]
                and self.players[friend]['region'] == MAPLE):
                self.notice(friend, say('当——钟楼的钟响了，是{name}敲的。', name=self.players[i]['name']))
        elif key == 'home_print':
            if PRINTS[i] not in self.flags:
                for seat in ((0, 1) if self.solo else (i,)):
                    self.flags[PRINTS[seat]] = '1'
                self.want_save = True
                return '啪。凉凉的。墙上多了你的手印，这间屋子也认得你了。'
        elif key == 'home_lamp' and LAMP not in self.flags:
            self.flags[LAMP] = '1'
            self.want_save = True
            return '灯亮了。湾口的水面上，多了一条金色的小路。'
        return lines[count % len(lines)]

    def homes_step(self, i, flag, last, lines):
        """One step of something that is finished once, for both. None when it was finished before."""
        n = self.homes_count(flag)
        if n >= last:
            return None
        self.flags[flag] = str(n+1)
        self.want_save = True
        if n+1 == last:
            self.flags['home_done:'+flag] = '1'
            self.homes_give(i, *PRIZES[flag])
        return lines[n]

    def homes_letter(self, i, line):
        """A postcard to the friend, delivered at once by a very fast Pidgey."""
        name = self.players[1-i]['name']
        if self.solo:
            return say('{line}\n波波飞了三步，交给了{name}。', line=line, name=name)
        self.notice(1-i, say('波波送来一张明信片，是{name}写的。\n{line}', name=self.players[i]['name'],
                             line=line))
        return say('{line}\n波波出发了，收信人：{name}。', line=line, name=name)

    def homes_shut(self, gate):
        """A hut of the fishing village stays closed until it is repaired."""
        z = gate['to']
        return (z in BAY_ROOMS and gate['kind'] == 'door'
                and not self.bay_lived_in(BAY_ROOMS.index(z)))

    def homes_bars(self, i, gate):
        if not self.homes_shut(gate):
            return False
        self.stop(i)
        self.notice(i, HOUSE_LINES[self.bay_state(BAY_ROOMS.index(gate['to']))])
        return True

    def homes_view(self, z):
        if z not in ROOMS:
            return None
        return dict(t=round(self.now, 3),
                    says=[[k, v[1]] for k, v in self.homes_says.items()
                          if SPOTS[k]['z'] == z and self.now-v[0] < SAY_TIME],
                    acts={k: [n, round(at, 3), seat]
                          for k, (n, at, seat) in self.homes_acts.items() if SPOTS[k]['z'] == z},
                    seedling=self.homes_count(SEEDLING), lanterns=self.homes_count(LANTERNS),
                    prints=[int(k in self.flags) for k in PRINTS], lamp=int(LAMP in self.flags))


def touch(field, i, key):
    field.homes_touch(i, key)
    return True


def visible(field, key):
    """The owners of the huts in the fishing village are not at home while they are out (bay_folk.py)."""
    return field.bay_indoors(HOSTS_AT.index(key)) if key in HOSTS_AT else None


EPISODE = Episode(
    'homes', Homes,
    register=register,
    places=frozenset({*HOSTS, *THINGS}),
    touch=touch,
    visible=visible,
    attends=lambda f, i: f.homes_attends(i),
    start=lambda f: f.init_homes(),
    shuts=lambda f, gate: f.homes_shut(gate),
    bars=lambda f, i, gate: f.homes_bars(i, gate),
    view=lambda f, i, z: dict(homes=f.homes_view(z)),
    cards=CARDS)
