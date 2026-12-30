"""The upper floors of Sprout Biotech: two things that take two people.

- Showroom (fifth floor): two footprints in front of a large mirror. While somebody stands on each,
  the mirror wakes up and shows both partners grown up overnight.
- Archive (sixth floor): the dial of an iron cabinet wants four signs. They are in the night book,
  whose page only stays open while somebody holds it, and the signs change every time it closes. So
  one trainer reads and the other turns the dial.

A solo player's companion walks over and takes the other part by herself. For a trainer whose friend is asleep,
offline or on another map, their own partner does it: it walks to the other footprint, or to the desk to put a paw on
the page, and stays there meanwhile. The people and the smaller
things of the tower are rows in homes_data.py; lift, check-up and wristband are in maple_town.py.
What people say here may sound odd, but nothing explains it: no journal line, card or goal.
"""
import math
import random

from field.awake import dozes
from field.movement import direction, walk_speed
from i18n import listing, say
from stories.episode import Episode
from world.places import SPOTS
from world.regions import Z, center, route

SHOWROOM, ARCHIVE = Z('room.sprout_showroom'), Z('room.sprout_archive')
PADS = ('sprout_pad_l', 'sprout_pad_r')
LEDGER, BOX, LETTER = 'sprout_ledger', 'sprout_box', 'sprout_letter'
ROWS = {
    PADS[0]: (SHOWROOM, 9, 6, '左边的脚印', '站上去'),
    PADS[1]: (SHOWROOM, 13, 6, '右边的脚印', '站上去'),
    LEDGER: (ARCHIVE, 9, 7, '值班册', '翻开按住'),
    BOX: (ARCHIVE, 15, 6, '铁皮柜', '转转盘'),
}
ON_PAD = 14  # pixels from the middle of a footprint
WAKE = 1.2  # seconds both stand still before the mirror wakes up
SHOW = 9.0
AWAY = 12  # pixels a reader may shift before the page closes

SIGNS = ('叶子', '水滴', '星星', '爪印')
LETTERS = (
    '「不用回信。我只是想告诉你们，它叫小圆。\n表格上没有写名字的地方，我就写在这儿了。」\n\n右上角盖着章：已归档。',
    '「谢谢你们的营养膏！才一个星期，它就长到我肩膀那么高了。\n就是……它不太认得自己的玩具了。这是正常的吗？」\n\n右上角盖着章：已归档。',
    '「它现在跑得好快，我追不上了。\n有没有让它等等我的那一种？」\n\n右上角盖着章：已归档。',
)


def register(places):
    for key, (z, x, y, name, verb) in ROWS.items():
        places.spot(key, z, x, y, name, 'story', home=True, verb=verb)


class Sprout:
    def init_sprout(self):
        self.sprout_wake = 0.0  # how long both footprints have been taken
        self.sprout_show = None  # [start, partners of the two seats]
        self.sprout_reader = None  # [seat, position] holding the page open
        self.sprout_code = []
        self.sprout_dial = []  # signs that already match
        self.sprout_errand = None  # where the solo companion helps: dict(z, x, y, path)
        # By trainer, where their partner takes the other part: dict(key, z, pos, face, path).
        self.sprout_paw = [None, None]
        self.sprout_page = 0

    # ---- The companion of a solo player ----
    def sprout_help(self, key):
        """Send the companion to this place; she stays until the player goes elsewhere."""
        z, x, y, *_ = ROWS[key]
        mate = self.players[1]
        if not self.solo or mate['region'] != z:
            return
        here = self.sprout_errand
        if here and here['key'] == key:
            return
        goal = center(x, y)
        self.sprout_errand = dict(key=key, z=z, path=route(mate['pos'], goal, z, travel=True),
                                  goal=goal)

    def sprout_walk(self, dt):
        """Walk the companion on her errand; Walking leaves her alone meanwhile."""
        errand, mate = self.sprout_errand, self.players[1]
        if not errand:
            return
        leader = self.players[0]
        wanted = (any(self.sprout_on(0, pad) for pad in PADS) if errand['key'] in PADS
                  else BOX not in self.flags and self.sprout_at_box(0))
        if not wanted or mate['region'] != errand['z'] or leader['region'] != errand['z']:
            self.sprout_errand = None
            return
        path = errand['path']
        if not path:
            if errand['key'] == LEDGER and not self.sprout_reader:
                self.sprout_open(1)
            mate.update(moving=False, face=4)
            return
        x, y = mate['pos']
        u, v = path[-1]
        gap, step = math.hypot(u-x, v-y), walk_speed(False)*1.3*dt
        if gap <= step:
            mate['pos'] = list(path.pop())
        else:
            dx, dy = (u-x)*step/gap, (v-y)*step/gap
            mate.update(pos=[x+dx, y+dy], face=direction(dx, dy), moving=True)

    # ---- The partner of a trainer without a friend ----
    def sprout_fetch(self, i, key):
        """Send the leading partner of trainer i to this place."""
        paw, p = self.sprout_paw[i], self.players[i]
        if not paw or paw['key'] != key:
            z, x, y, *_ = ROWS[key]
            start = paw['pos'] if paw else list(p['pos'])
            self.sprout_paw[i] = dict(key=key, z=z, pos=start, face=p['face'],
                                      path=route(start, center(x, y), z, travel=True))

    def sprout_there(self, i, key):
        paw = self.sprout_paw[i]
        return bool(paw and paw['key'] == key and not paw['path'])

    def tick_paws(self, dt):
        """Partners walk to their part and stay as long as it is needed; True while one walks."""
        walks = False
        for i, paw in enumerate(self.sprout_paw):
            if not paw:
                continue
            on = [n for n, pad in enumerate(PADS) if self.sprout_on(i, pad)]
            wanted = (on and paw['key'] == PADS[1-on[0]] if paw['key'] in PADS
                      else BOX not in self.flags and self.sprout_at_box(i))
            if not wanted or self.players[i]['region'] != paw['z'] or self.fights[i] or not self.sprout_alone(i):
                self.sprout_paw[i] = None
                continue
            left = walk_speed(False)*1.3*dt
            while paw['path'] and left > 0:
                walks = True
                (x, y), (u, v) = paw['pos'], paw['path'][-1]
                gap = math.hypot(u-x, v-y)
                if gap > left:
                    paw.update(pos=[x+(u-x)*left/gap, y+(v-y)*left/gap], face=direction(u-x, v-y))
                else:
                    paw['pos'] = list(paw['path'].pop())
                left -= gap
            if not paw['path']:
                paw['face'] = 4
                if paw['key'] == LEDGER and not self.sprout_reader:
                    self.sprout_open(i, '你的伙伴跑过去，把爪子按在那一页上，图案就在这儿。')
        return walks

    # ---- The mirror ----
    def sprout_on(self, seat, pad):
        z, x, y, *_ = ROWS[pad]
        p = self.players[seat]
        return p['region'] == z and math.dist(p['pos'], center(x, y)) < ON_PAD

    def sprout_alone(self, i):
        """Whether no friend can take the other part now, so that the partner of trainer i does it."""
        return not self.solo and (self.company(i) is None or dozes(self, 1-i))

    def sprout_pads(self):
        """Who stands on each footprint: a seat, or -1. The same seat twice: a trainer and their partner."""
        pads = [next((s for s in (0, 1) if self.sprout_on(s, pad)), -1) for pad in PADS]
        i = max(pads)
        if -1 in pads and i >= 0 and self.sprout_alone(i) and self.sprout_there(i, PADS[pads.index(-1)]):
            return [i]*2
        return pads

    def sprout_watching(self, z):
        """Whether the mirror of the showroom is on, or about to be: nobody chats over it."""
        return z == SHOWROOM and bool(self.sprout_show or -1 not in self.sprout_pads())

    def sprout_leads(self, pads):
        """The partners in the mirror, from left to right as their trainers stand."""
        if pads[0] != pads[1]:
            return [p['lead'] for p in self.players]
        i = pads[0]
        return [self.players[i]['lead'], self.books[i][self.party[i][min(1, len(self.party[i])-1)]]['form']]

    def tick_mirror(self, dt):
        pads = self.sprout_pads()
        if self.solo and 0 in pads:
            self.sprout_help(PADS[1-pads.index(0)])
        for i in (0, 1):
            on = [n for n, pad in enumerate(PADS) if self.sprout_on(i, pad)]
            if on and self.sprout_alone(i):
                self.sprout_fetch(i, PADS[1-on[0]])
        still = -1 not in pads and not any(self.players[s]['moving'] for s in pads)
        self.sprout_wake = min(WAKE, self.sprout_wake+dt) if still else 0.0
        if self.sprout_show and self.now-self.sprout_show[0] > SHOW:
            self.sprout_show = None
        if self.sprout_wake >= WAKE and not self.sprout_show:
            self.sprout_show = [round(self.now, 2), self.sprout_leads(pads)]
            self.homes_say('sprout_guide', '「一夜长大，不用等待！……咦，它们怎么都不看镜子，只看着你们？」')

    # ---- Night book and iron cabinet ----
    def sprout_at_box(self, seat):
        z, x, y, *_ = ROWS[BOX]
        p = self.players[seat]
        return p['region'] == z and math.dist(p['pos'], center(x, y)) < 48

    def sprout_holds(self, i):
        """Whether this trainer keeps the page open while the friend is at the dial."""
        return bool(not self.solo and self.sprout_reader and self.sprout_reader[0] == i and not self.sprout_at_box(i))

    def sprout_open(self, seat, words='按住这一页，图案就在这儿。一松手，它又换一页。'):
        self.sprout_reader = [seat, list(self.players[seat]['pos'])]
        self.sprout_code = [random.randrange(len(SIGNS)) for _ in range(4)]
        self.sprout_dial = []
        self.homes_say(LEDGER, words)
        self.sprout_redraw()

    def tick_book(self):
        if not self.sprout_reader:
            return
        seat, pos = self.sprout_reader
        p = self.players[seat]
        if (p['region'] != ARCHIVE or math.dist(p['pos'], pos) > AWAY or self.fights[seat]
                or not self.solo and self.offline[seat]):
            self.sprout_reader, self.sprout_code, self.sprout_dial = None, [], []
            self.sprout_redraw()

    def sprout_redraw(self):
        """The dial's panel follows the page: write it again for whoever has it open."""
        for seat in (0, 1):
            if self.panel[seat] and self.panel[seat][0] == BOX:
                self.sprout_panel_open(seat, BOX)

    def sprout_panel_open(self, i, key):
        self.ticket += 1
        self.panel[i] = (key, self.ticket)
        self.changes[i] += 1

    def sprout_touch(self, i, key):
        self.seen[i].setdefault(key, SPOTS[key]['name'])
        p = self.players[i]
        if key in PADS:
            self.paths[i] = [center(*ROWS[key][1:3])]
            if self.sprout_alone(i):
                self.homes_say(key, '脚印亮了。你的伙伴看看你，踩到了旁边那一对上。')
            elif self.sprout_pads()[1-PADS.index(key)] < 0:
                self.homes_say(key, '脚印亮了。旁边还有一对，等着另一个人。')
        elif key == LEDGER:
            p['face'] = 4
            if self.sprout_reader and self.sprout_reader[0] != i and not self.sprout_at_box(self.sprout_reader[0]):
                return  # the friend holds it; from a partner's paw one takes over
            self.sprout_open(i)
        else:
            p['face'] = 6
            if BOX in self.flags:
                self.sprout_page += 1
                return self.sprout_panel_open(i, LETTER)
            self.sprout_help(LEDGER)
            if self.sprout_alone(i) and not self.sprout_reader:
                self.sprout_fetch(i, LEDGER)
            self.sprout_panel_open(i, BOX)

    def sprout_decorate(self, spots):
        for spot in spots:
            if spot['id'] == BOX and BOX in self.flags:
                spot['verb'] = '看看信'  # it is open, there is no dial to turn any more

    def sprout_panel(self, i, key, ticket):
        buttons = []
        if key == LETTER:
            title, text = '收好的信', LETTERS[self.sprout_page % len(LETTERS)]
            buttons = [['next', '再看一封'], ['back', '轻轻放回去']]
        else:
            title = SPOTS[BOX]['name']
            buttons = [['sign%d' % n, name] for n, name in enumerate(SIGNS)]
            if not self.sprout_code:
                text = '转盘上有四种图案，要对上四个。\n柜门贴着：「图案在值班册里。请一个人按住那一页，另一个人来转。」'
            elif self.sprout_dial:
                text = say('咔嗒。已经对上：{signs}', signs=listing([SIGNS[n] for n in self.sprout_dial]))
            else:
                text = '有人按住了值班册。第一个图案是？'
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons,
                                     form='', level=0))

    def sprout_resolve(self, i, key, cmd):
        if key == LETTER:
            if cmd == 'next':
                self.sprout_page += 1
                self.sprout_panel_open(i, LETTER)
            else:
                self.homes_say('sprout_clerk', '「……谢谢你们也看过了。这样，就有三个人记得它们。」')
            return
        if BOX in self.flags or not self.sprout_at_box(i):
            return
        if not self.sprout_code:
            self.homes_say(BOX, '转盘空转了一圈。值班册还合着呢。')
        elif self.sprout_code[len(self.sprout_dial)] != int(cmd[-1]):
            self.sprout_dial = []
            self.homes_say(BOX, '咔。弹回去了，从头再来。')
        else:
            self.sprout_dial.append(int(cmd[-1]))
            if len(self.sprout_dial) == len(self.sprout_code):
                return self.sprout_unlock(i)
        self.sprout_panel_open(i, BOX)

    def sprout_unlock(self, i):
        self.flags[BOX] = '1'
        self.want_save = True
        self.sprout_reader, self.sprout_code, self.sprout_dial = None, [], []
        self.sprout_page = 0
        self.homes_say(BOX, '咔嗒——柜门开了。里面是一叠没有回过的信。')
        for seat in self.team(i):
            if self.players[seat]['region'] == ARCHIVE and not (self.solo and seat != i):
                self.sprout_panel_open(seat, LETTER)
            self.big(seat, say('信底下压着{item}和一张字条：「给加班到最晚的人。」',
                               item=self.stow(seat, 'tonic', 1)))

    def tick_sprout(self, dt):
        walks = self.tick_paws(dt)
        if any(p['region'] == SHOWROOM for p in self.players):
            self.tick_mirror(dt)
        else:
            self.sprout_wake, self.sprout_show = 0.0, None
        self.tick_book()
        self.sprout_walk(dt)
        return walks

    def sprout_paws(self, z):
        """[seat, x, y, face, walks] of each partner who takes a part."""
        return [[i, *(round(v, 1) for v in paw['pos']), paw['face'], int(bool(paw['path']))]
                for i, paw in enumerate(self.sprout_paw) if paw and paw['z'] == z]

    def sprout_view(self, z):
        if z == SHOWROOM:
            return dict(pads=self.sprout_pads(), wake=round(self.sprout_wake/WAKE, 2),
                        show=self.sprout_show, paws=self.sprout_paws(z))
        if z == ARCHIVE:
            return dict(code=self.sprout_code, dial=len(self.sprout_dial),
                        open=int(BOX in self.flags), paws=self.sprout_paws(z))
        return None


def touch(field, i, key):
    field.sprout_touch(i, key)
    return True


EPISODE = Episode(
    'sprout', Sprout,
    register=register,
    places=frozenset(ROWS),
    talks=frozenset({BOX, LETTER}),
    again={
        BOX: 'the cabinet stays there',
        LETTER: 'the letters lie in the cabinet',
    },
    touch=touch,
    # Whoever stands on a footprint is not asked to step on it; a press that was still on its way does nothing.
    visible_to=lambda f, i, key: key not in PADS or not f.sprout_on(i, key),
    visit=lambda f, i, key, s: key in PADS and f.sprout_on(i, key),
    decorate=lambda f, i, spots: f.sprout_decorate(spots),
    panel=lambda f, i, key, ticket: f.sprout_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.sprout_resolve(i, key, cmd),
    start=lambda f: f.init_sprout(),
    tick=lambda f, dt: f.tick_sprout(dt),
    seated=lambda f, i: bool(f.sprout_errand and f.solo and i == 1),
    works=lambda f, i: f.sprout_holds(i),
    view=lambda f, i, z: dict(sprout=f.sprout_view(z)))
