"""The Ampharos under the lighthouse and the old photo in its room.

While the story of Tide town (stories/tide.py) is active that story writes the panels. In rooms
without it, and once it is over, whoever has seen what is left of its owner in three places may sit
with Ampharos at dusk.
"""
from i18n import listing, say
from stories.bay_data import BELL, BOX, GIVEN, PHOTO
from stories.dragon_photo import DRAGON_SPOTS
from stories.episode import COMMON, Episode
from world.places import SPOTS
from world.regions import MAPS, TOWN, Z

LIGHTHOUSE, STUDIO, WRECK = Z('room.lighthouse'), Z('room.photo_studio'), Z('room.wreck_hold')
LAMP_KEY = {LIGHTHOUSE, STUDIO, WRECK}  # one thing seen in each of them is enough, whoever of the two saw it
# What counts besides the thing on the wall or the counter (finds): places somebody has looked at.
ALSO = {LIGHTHOUSE: {'old_photo'}, STUDIO: set(), WRECK: {BOX, BELL}}
DUSK = 18, 21  # hours
# What the things are called once the photo has been given: the button and the journal say the same.
OLD_PHOTO, NEGATIVE = '电龙的旧照片', '电龙的旧底片'
RISE = 'lamp_rise'  # the button of whoever sits beside it and has seen enough of the sea
SITS = 7.4  # seconds until the first words: they sit for about six of them (web/tide.js shows the answer from the sea)
RISES = 2.4  # no button before that, or the press that chose to sit down would end it
LAMP = ('年迈的电龙坐在灯塔台阶上，望着沉船湾的方向。尾巴尖的灯一下一下地亮着。',
        '你说起灯塔里的救援日志。电龙转过头，用鼻子碰了碰你的口袋，又回去看海。',
        '它一直盯着太阳，好像在等天黑。',
        '太阳沉进海里。电龙站起来，尾巴上的灯对准了沉船湾：三短，三长，再三短。',
        '电龙靠着你坐下，尾巴上的灯慢慢暗了。它好像没那么着急了。')
LAMP_END = ('远处的海面上，好像有一点光回应了一下。也许只是浪花。'
            '电龙把一枚褪色的救援队徽章放进你手心。背面刻着两个字：白川。')


def register(places):
    places.spot('lamplight', Z('tide_town'), 22, 37, '灯塔下的电龙', 'story', 'ampharos', stays=True)
    places.spot('old_photo', Z('room.lighthouse'), 9, 6, '小桌上的旧照片', 'story')


def visible(field, key):
    if key == 'old_photo':
        return field.tide_story['active']
    if field.lake_dragon_here():
        return False
    return field.tide_story['active'] or 15 <= field.life.hour(field.now) < 21


class Lamplight:
    """Mixed into Field."""

    # ---- What they still have to see ----
    def lamp_left(self):
        """The rooms where nobody has seen a trace of its owner yet, in the order they are named in."""
        finds, seen = self.finds[0]|self.finds[1], self.seen[0].keys()|self.seen[1].keys()
        return [room for room in (LIGHTHOUSE, STUDIO, WRECK) if room not in finds and not ALSO[room] & seen
                and not (room == WRECK and PHOTO in self.flags)]

    def lamp_dusk(self):
        return DUSK[0] <= self.life.hour(self.now) < DUSK[1]

    def lamp_done(self, i):
        return self.seen[i].get('lamplight') == 'done'

    def lamp_ready(self, i):
        """Whether they may sit down beside it now. The photo in the bag comes first."""
        return not self.lamp_done(i) and not self.bay_photo_waits() and not self.lamp_left() and self.lamp_dusk()

    def lamp_open(self, i):
        """The photo is given, and the evening beside it still to come."""
        return GIVEN in self.flags and not self.lamp_done(i)

    def lamp_hint(self):
        left = self.lamp_left()
        if left:
            log = not self.tide_story['active']  # the photo on the little table belongs to that story
            things = {LIGHTHOUSE: '灯塔墙上的「救援日志」' if log else '灯塔里小桌上的「电龙的旧照片」',
                      STUDIO: '照相馆柜台右端的「电龙的旧底片」', WRECK: '沉船底舱墙上的「黄铜铭牌」'}
            return say('它在等的那个人，到底是谁呢？{things}，还没去看过。', things=listing([things[room] for room in left], '，还有'))
        if self.lamp_dusk():
            return '太阳正在落山。去灯塔下和电龙说句话，陪它坐一会儿吧。'
        return '该看的都看过了。等太阳落山前后，傍晚六点到九点，来灯塔下陪它坐一会儿。'

    def lamp_view(self, i, z):
        """For the browser: the second entry of the journal, and what in this room still waits to be seen."""
        if GIVEN not in self.flags:
            return {}
        out = {}
        if z == STUDIO:
            out['item'] = NEGATIVE
        if self.lamp_open(i):
            out['aside'] = dict(name='灯塔下的电龙', hint=self.lamp_hint())
            if z in self.lamp_left():
                x, y = (SPOTS['old_photo']['x'], SPOTS['old_photo']['y']) if z == LIGHTHOUSE else MAPS[z]['inspect']
                out['at'] = [[x, y]]
        return dict(lamp=out) if out else {}

    # ---- Sitting there ----
    def lamp_rests(self, i):
        s = self.tide_scene
        return bool(s and 'after' in s and i in s['seats'] and self.now-s['at'] >= RISES)

    def lamp_buttons(self, i, z):
        if z != TOWN or not self.lamp_rests(i):
            return []
        x, y = self.players[i]['pos']
        return [dict(id=RISE, z=TOWN, x=(x-12)/24, y=(y-12)/24, name='起身', label='', verb='起身', kind='story',
                     hidden=True, first=True)]

    def lamp_rise(self, i, action, value):
        """True when somebody who sits there has seen enough: the words come now, for both."""
        if action == 'site' and value == RISE and self.lamp_rests(i):
            self.tide_end()
            return True
        return False

    def lamp_panel(self, i, key, ticket):
        if self.tide_story['active']:
            point = self.tide_point(i, key, ticket)
            return self.bay_lamp_button(point) if key == 'lamplight' else point
        if key != 'lamplight' or not self.nearest(i, key):
            return None
        left, buttons = self.lamp_left(), []
        if self.lamp_done(i):
            text = LAMP[4]
        elif self.bay_photo_waits() or len(left) == len(LAMP_KEY):
            text = LAMP[0]
        elif left:
            text = LAMP[1 if LIGHTHOUSE not in left else 0]+'\n'+self.lamp_hint()
        elif not self.lamp_dusk():
            text = LAMP[2]+'\n'+self.lamp_hint()
        else:
            text = LAMP[3]
            buttons.append(['stay', '陪它坐一会儿'])
        return self.bay_lamp_button(dict(ticket=ticket, id=key, title='电龙', text=text,
                                         buttons=buttons, form='ampharos', level=0))

    def lamp_resolve(self, i, key, cmd):
        if cmd == 'give_photo':
            return self.bay_give_photo(i) if self.nearest(i, key) else None
        if self.tide_story['active'] and cmd != 'stay':
            return self.tide_resolve(i, key, cmd)
        if cmd != 'stay' or not self.beside(i, key):
            return COMMON
        if self.lamp_done(i):
            return
        if self.tide_story['active']:
            # They sit down beside it first. The words come when that is over, and only then the presents: told once,
            # it must not lie behind the page on which it was chosen.
            self.tide_play('sit', self.tide_near_seats(i))
            self.tide_scene.update(after=('dusk', i), lasts=SITS)
        else:
            self.lamp_answer(i)

    def lamp_answer(self, i):
        fresh = [seat for seat in self.team(i) if not self.lamp_done(seat)]
        if i not in fresh:
            return
        self.mark(i, 'lamplight', 'done')
        self.want_save = True
        for seat in fresh:  # nobody gets the badge twice
            bag = self.life.bags[seat]
            # Balls received on a held day go to the homing society first and come back together.
            if not self.ch4_gain_balls(seat, 3):
                bag['balls'] = min(30, bag['balls']+3)
            self.life.coins[seat] += 20
            self.record(seat, say('灯塔的约定 · {story}', story=LAMP_END))
            self.tell(seat, [('旁白', line) for line in (LAMP_END, '乔叔送来 3 个精灵球和 20 金币。')], '电龙', both=False)

    def lamp_decorate(self, i, spots):
        for s in spots:
            if s['id'] == 'lamplight' and self.tide_story['active']:
                s['done'] = bool(self.tide_story['choice'][i]) and not self.lamp_open(i)
                s['fed'] = 'give' in self.tide_story['choice']
                s['act'] = self.dragon_moment()
            if s['id'] == 'old_photo' and GIVEN in self.flags:
                s['name'] = OLD_PHOTO
                # While it is looked for, the stove beside it does not take the button.
                s['first'] = self.lamp_open(i) and LIGHTHOUSE in self.lamp_left() and self.stands_at(i, s, 4)
            if s['id'] in DRAGON_SPOTS:
                s['photo'] = bool(self.dragon_photo())


EPISODE = Episode(
    'lamplight', Lamplight,
    register=register,
    places=frozenset(DRAGON_SPOTS),
    talks=frozenset(DRAGON_SPOTS),
    visible=visible,
    panel=lambda f, i, key, ticket: f.lamp_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.lamp_resolve(i, key, cmd),
    tick_first=lambda f: f.tick_dragon(),
    decorate=lambda f, i, spots: f.lamp_decorate(i, spots),
    view=lambda f, i, z: f.lamp_view(i, z),
    actions_here=lambda f, i, z: f.lamp_buttons(i, z),
    skip=lambda f, i, action, value: f.lamp_rise(i, action, value),
    # In a journey with the story of Tide town, that story points at Ampharos itself.
    goals_over={'lamplight': lambda f, i: (f.tide_story['active']
                                           or f.seen[i].get('lamplight') == 'done')})
