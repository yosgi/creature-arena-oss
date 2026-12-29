"""The Ampharos under the lighthouse and the old photo in its room.

While the story of Tide town (stories/tide.py) is active that story writes the panels. In rooms
without it, and once it is over, whoever has read enough old keepsakes may sit with Ampharos at
dusk.
"""
from i18n import say
from stories.dragon_photo import DRAGON_SPOTS
from stories.episode import COMMON, Episode
from world.regions import Z

# Keepsakes to read for the lighthouse Ampharos: the lighthouse first, then the photo studio and
# the wreck hold (LAMP_KEY), four rooms in total.
LAMP_KEY = {Z('room.lighthouse'), Z('room.photo_studio'), Z('room.wreck_hold')}
LAMP_ROOMS = LAMP_KEY|{Z('room.windmill'), Z('room.bakery'), Z('room.miner_shelter')}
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

    def lamp_panel(self, i, key, ticket):
        if self.tide_story['active']:
            point = self.tide_point(i, key, ticket)
            return self.bay_lamp_button(point) if key == 'lamplight' else point
        if key != 'lamplight' or not self.nearest(i, key):
            return None
        read, buttons = len(LAMP_ROOMS & self.finds[i]), []
        if self.seen[i].get('lamplight') == 'done':
            text = LAMP[4]
        elif read < 2 or Z('room.lighthouse') not in self.finds[i]:
            text = LAMP[0]
        elif read < 4 or not LAMP_KEY <= self.finds[i]:
            text = LAMP[1]+'\n（灯塔、照相馆和沉船里的旧物，也许能说明它在等谁。）'
        elif not self.life.night(self.now):
            text = LAMP[2]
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
        if self.seen[i].get('lamplight') == 'done':
            return
        if self.tide_story['active']:
            # They sit down beside it first. The words come when that is over, and only then the presents: told once,
            # it must not lie behind the page on which it was chosen.
            self.tide_play('sit', self.tide_near_seats(i))
            self.tide_scene['after'] = ('dusk', i)
        else:
            self.lamp_answer(i)

    def lamp_answer(self, i):
        if self.seen[i].get('lamplight') == 'done':
            return
        self.mark(i, 'lamplight', 'done')
        self.want_save = True
        for seat in self.team(i):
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
                s['done'] = bool(self.tide_story['choice'][i])
                s['fed'] = 'give' in self.tide_story['choice']
                s['act'] = self.dragon_moment()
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
    # In a journey with the story of Tide town, that story points at Ampharos itself.
    goals_over={'lamplight': lambda f, i: (f.tide_story['active']
                                           or f.seen[i].get('lamplight') == 'done')})
