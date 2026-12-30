"""Small things to do outdoors: sit, swing, build a sand castle, feed birds, ring crystals, kick a
ball. Positions are in map_detail.PLAY and the drawing in web/map_detail.js.
They are light: no panel, one press starts them and one step ends them. They give no coins or
items, write no journal lines and are not places in SPOTS.
- Whoever sits down walks to the place before that seat first. There they stay; `rest` only tells the
client to draw them on the seat.
Saves, collisions and map changes need no special case.
- As many people can sit as there are seats, and the solo companion walks up and joins.
- flags holds how high a castle or cairn is as "day:height". Both players build together, and the
next day it is gone.
"""
from math import dist, hypot

from field.movement import direction
from i18n import say
from stories.episode import Episode
from world import map_detail
from world.regions import OUTDOORS, TILE, Z, cell, center, clear
from world.sky import RAIN

SPOTS = {p['id']: dict(p, z=Z(name)) for name, rows in map_detail.PLAY.items() for p in rows}
HERE = {}
for _p in SPOTS.values():
    HERE.setdefault(_p['z'], []).append(_p)
# Reach in pixels, as for story places.
REACH = 46
BALL_HOME = (Z(map_detail.BALL[0]), center(*map_detail.BALL[1:]))
FEED_TIME = 25
# How long hands stay on a thing, and how long somebody looks into the distance (`work` and `eye`).
WORK_TIME, GAZE_TIME = 1.7, 7
# After using something with a `stand`, a person is drawn there at work for so many seconds.
WORK = 1.8
SHOW = 3  # seconds a press at a thing is worth watching
BEFORE = 14  # pixels from the place before a seat at which one simply sits down
MATE_WALK = 8  # seconds the companion has to get to her seat

# What is said when sitting down, by time and weather; `day` is the default.
SEAT_LINES = {
    'sand_loungers': dict(day='太阳晒得肚皮暖洋洋的。远处有一只呆呆兽，尾巴还泡在海里。', night='椅子还留着白天的一点热气。海星一闪一闪的，像在回应天上。',
                          rain='雨点打在伞面上，噼里啪啦的。伞底下刚刚好。'),
    'sand_hammock': dict(day='吊床晃一下，椰子叶也跟着晃一下。', night='躺着看，星星全都在慢慢地摇。', rain='椰子叶真大，雨一滴也没漏下来。'),
    'sand_lookout': dict(day='坐得高，看得远。海和天中间有一条细细的白线。', night='灯塔的光扫过来，又扫过去。'),
    'sand_drift': dict(day='木头被海水磨得滑滑的。不知道它在海上漂了多久。', night='脚边的沙子凉凉的，海浪在说悄悄话。'),
    'mead_swing': dict(day='风从麦田那头吹过来，正好推了你一把。', night='荡到最高的地方，好像能碰到月亮。', rain='绳子湿漉漉的，树冠底下倒是干的。'),
    'mead_hay': dict(day='干草暖烘烘的，有太阳的味道。那朵云像不像一只毽子草？', night='躺在草垛上，整片天都是你的。',
                     rain='雨不大。草垛里面还是干的，再躺一会儿吧。'),
    'mead_picnic': dict(day='篮子里有三明治，还有一张纸条，「路过的人也请吃一块」。', night='有人把灯留在了垫子上。',
                        rain='篮子盖得好好的，三明治没有淋湿。'),
    'orch_tub': dict(day='咕叽，咕叽。脚底凉凉的，果子的香味全冒出来了！', night='踩呀踩，月亮也掉进了桶里。'),
    'orch_bench': dict(day='整片果园都在脚下。风一吹，哪棵树熟了闻得出来。', night='山下枫桥镇的灯，一盏一盏亮着。'),
    'rock_bench': dict(day='浪拍在礁石上，碎成一把一把的盐。', night='海面黑黑的，海豹们在石头上挤成一团睡着了。',
                       rain='海和天都是灰的，浪声比平时近。'),
    'maple_fire': dict(day='红薯在灰里埋着，已经能闻到甜味了。', night='火光照得脸热热的。红薯掰开，冒出一大团白气。',
                       rain='树叶挡住了雨，火苗矮了一点，还在烧。'),
    'maple_ring': dict(day='一片叶子落在膝盖上。抬头看，还有好多片在排队。', night='风停了，还能听见叶子落地的声音。'),
    'maple_tea': dict(day='壶里的茶还是温的。谁走之前，给下一位倒好了。', night='亭子里点着灯，茶杯里也有一盏。',
                      rain='雨顺着檐角滴下来，一滴，又一滴。'),
    'ever_stump': dict(day='一圈一圈地数，数到一百多就数乱了。你坐的地方，它小时候也是一棵苗。', night='猫头鹰没有来，倒是走路草从旁边排着队过去了。'),
    'ever_tree': dict(day='从这儿看下去，森林像一片绿色的海。', night='树叶底下全是萤火虫，比星星还多。', rain='雨打在树屋的顶上，屋里一点也不湿。'),
    'cave_bench': dict(day='洞顶开了一个口子，太阳正好照在这一小块草地上。', night='月光从洞顶漏下来。难怪这里叫月见洞。',
                       rain='雨从洞口细细地落下来，亮晶晶的。'),
    'town_bench': dict(day='花坛里的花是麦子种的，每一朵都朝着镇子。', night='镇上的窗子亮着，能闻到明天的面包。'),
    'lake_bench': dict(day='湖面平平的，偶尔有一条鱼跳起来。', night='星星落在湖里，难怪叫星落湖。',
                       dark='天上有星星，湖里一颗也没有。水黑沉沉的。'),
}
LOOK_LINES = {
    'sand_clam': dict(day='耳朵贴上去，里面有一整片海。', night='贝壳缝里漏出一点点光，它在做梦吧。'),
    'orch_crow': dict(day='你把草帽扶正了。肩膀上的稻草鸦歪头看了看，又把它弄歪了。', night='稻草人睡不睡觉呢？肩膀上的稻草鸦倒是睡着了。'),
    'rock_beacon': dict(day='石灯里积着一层旧蜡油。天黑以后，总有人来把它点上。', night='灯亮着。海上的船看见它，就知道该往哪边转弯。'),
    'cave_pool': dict(day='水面一动不动。你眨眼，水里的你也眨眼。', night='月亮掉在池子正中间。你忍住了，没有伸手去捞。'),
    'lake_scope': dict(day='能看清对岸的芦苇，还有一只正在打瞌睡的可达鸭。', night='星星一下子变得好近。有三颗连起来，像一只在跑的小马。',
                       rain='镜头上都是水珠，每一颗里都有一个湖。'),
}
BUILD_LINES = {
    'sand_castle': ('先堆一个圆圆的沙台子。', '墙有了！再拍一拍，拍结实一点。', '加了一座小塔。', '又一座塔，顶上插了一根海草当旗子。',
                    '沙堡建好啦！门口还摆了两只贝壳当守卫。'),
    'rock_cairn': ('放下最大的一块，稳稳的。', '第二块也站住了。', '第三块，歪了一点，没关系。', '第四块。屏住呼吸……好了！', '第五块！风都不敢吹了。',
                   '最上面放了一颗小小的白石头。走远了也能看见它。'),
}
BUILD_FULL = {'sand_castle': '已经是一座很神气的沙堡了。明早涨潮之前，它都在。', 'rock_cairn': '再放就要倒了。让它就这样站着吧。'}
for _id, _s in SPOTS.items():  # words kept in the map's own file
    if 'lines' in _s:
        dict(seat=SEAT_LINES, look=LOOK_LINES)[_s['do']][_id] = _s['lines']
    if 'steps' in _s:
        BUILD_LINES[_id], BUILD_FULL[_id] = _s['steps'], _s['full']

# Kinds of things that a map brings itself, by their `do`: HANDLERS[do](field, seat, spot) when used,
# VIEWS[do](field, row, spot) adds what the drawing needs, TICKS run every step.
HANDLERS, VIEWS, TICKS = {}, {}, []


class MapPlay:
    def init_play(self):
        self.toys = {}  # state of those things; nothing in it is saved
        self.rest = [None, None]
        self.mate_seat = None  # the seat the solo companion walks to: (id, seat, until when)
        self.hands = [None, None]  # (thing, when) somebody last worked at
        self.play_at = {}
        self.rung = {}
        self.play_by = {}  # who used a thing last, and when
        self.play_hands = {}  # thing -> {trainer: (when, position, which side)}
        self.play_words = []  # what is said only once the thing has happened: [when, seat, text, thing]
        self.play_pair = {}  # whether the last use was by both at once
        self.ball = dict(pos=list(BALL_HOME[1]), v=[0, 0], roll=0)

    def play_look(self, s):
        """What one sees at a thing to look at or to sit on, by weather, hour and open road."""
        zone, lines = s.get('closed', (None, None))
        if not zone or self.gate_open(s['z'], Z(zone)):
            lines = (SEAT_LINES if s['do'] == 'seat' else LOOK_LINES)[s['id']]
        return self.play_line(lines)

    def play_line(self, lines):
        if self.sky != '晴' and self.sky != '薄雾' and 'rain' in lines:
            return lines.get('snow', lines['rain'])  # on the maps where it snows
        if 'dark' in lines and self.lake_black() and self.life.night(self.now):
            return lines['dark']  # no star lies on black water (stories/lake_folk.py)
        return lines.get('night', lines['day']) if self.life.night(self.now) else lines['day']

    def play_hour(self, s):
        """Its own words for this part of the day, or None: rows (from, to, words) in `hours`, or
        `words`, which gets the minute of the day."""
        now = self.life.hour(self.now)
        if 'words' in s:
            return s['words'](now*60)
        return next((words for a, b, words in s.get('hours', ())
                     if (a <= now < b if a < b else now >= a or now < b)), None)

    def late_hour(self):
        return not 5 <= self.life.hour(self.now) < 18

    def play_busy(self, s):
        """Who has their hands on it or is looking: [trainer, seconds, dx, dy, face, side] each."""
        out, last = [], s.get('hold', WORK_TIME) if 'work' in s else GAZE_TIME
        for n, (at, pos, side) in self.play_hands.get(s['id'], {}).items():
            p = self.players[n]
            if self.now-at < last and p['region'] == s['z'] and dist(p['pos'], pos) < 6:
                out.append([n, round(self.now-at, 2), *(s['work'][side] if 'work' in s else (0, 0, 0)), side])
        return out

    def play_built(self, key):
        """Today's height; yesterday's has been washed away."""
        day, _, n = str(self.flags.get(key, '')).partition(':')
        return int(n) if day == str(self.life.day(self.now)) and n.isdigit() else 0

    def play_there(self, s, revealed=None):
        """What stands at a closed road is gone once that is open. `until` and `shut` name the zone behind
        it; with `shut` it is a fence nobody passes."""
        if s.get('only') and not getattr(self, s['only'])():
            return False  # what a story does there comes first
        zone = s.get('shut') or s.get('until')
        return not zone or not self.gate_open(s['z'], Z(zone), revealed)

    def play_near(self, i, key):
        p, s = self.players[i], SPOTS.get(key)
        return s if s and p['region'] == s['z'] and self.play_there(s) and self.play_from(s, p['pos']) else None

    @staticmethod
    def play_from(s, pos):
        """Whether it can be used from there."""
        # With several seats, any of them counts, and the nearest one is taken.
        x, y = center(*s['at'])
        side = [0, *(q[0] for q in s.get('seats', ())), *(24*n for n in s.get('wide', ()))]
        near = min(max(pos[0], x+min(side)), x+max(side))
        return dist(pos, [near, y]) <= REACH

    def play_view(self, i):
        """Things to do on this map, who is sitting, and the rolling ball."""
        z = self.players[i]['region']
        if z >= OUTDOORS or z not in HERE:
            return {}
        rows = []
        for s in HERE[z]:
            if not self.play_there(s):
                continue
            key, up = s['id'], self.rest[i] and self.rest[i]['id'] == s['id']
            # The button points at the thing itself, which is one cell north of where people
            # stand.
            # At an hour with nothing to do there is still something to look at.
            dx, dy = s.get('aim', (0, -1))
            verb = s.get('leave', '起身') if up else '看看' if s.get('still') and self.play_hour(s) else s['verb']
            row = dict(id=key, x=s['at'][0]+dx, y=s['at'][1]+dy, verb=verb,
                       name=s['name'])
            if s.get('walls'):  # the partners that follow stay out too, see trailCompanion
                row['walls'] = s['walls']
            if 'aim' in s:  # comes before the water or the trees around it
                row['first'], row['post'] = 1, list(s['at'])  # where one stands to use it
            if s.get('water'):  # done at the water: comes before fishing there
                row['water'] = 1
            # Swings and benches have two seats: standing before either one counts.
            if s.get('seats'):
                span = [int((12+q[0])//24) for q in s['seats']]
                if min(span) < 0 or max(span) > 0:
                    row['wide'] = [min(0, *span), max(0, *span)]
            if 'wide' in s:
                row['wide'] = list(s['wide'])
            if s['do'] == 'build':
                row['n'] = self.play_built(key)
            if self.now - self.play_at.get(key, -99) < 40:
                row['ago'] = round(self.now - self.play_at[key], 2)
            if s['do'] in ('ring', 'try'):
                row['n'] = self.rung.get(key, 0)
            if 'work' in s or 'eye' in s:
                busy = self.play_busy(s)
                if busy:
                    row['by'] = busy
                if 'hold' in s:
                    row['hold'] = s['hold']
                if 'eye' in s:
                    row['eye'] = list(s['eye'])
            if self.play_pair.get(key):
                row['two'] = 1
            if s['do'] in VIEWS:
                VIEWS[s['do']](self, row, s)
            rows.append(row)
        out = dict(play=rows, rest=[self.rest_view(n, z) for n in (0, 1)])
        if z == BALL_HOME[0]:
            out['beachBall'] = [round(self.ball['pos'][0], 1), round(self.ball['pos'][1], 1),
                                round(self.ball['roll'], 2)]
        return out

    def rest_view(self, n, z):
        r = self.rest[n]
        if not r and self.hands[n]:
            key, since = self.hands[n]
            s = SPOTS[key]
            if self.now-since < WORK and s['z'] == z == self.players[n]['region']:
                (dx, dy, face), (x, y) = s['stand'][n], center(*s['at'])
                return [x+dx, y+dy, 'work', face, y+dy, key]
        if not r or SPOTS[r['id']]['z'] != z or self.players[n]['region'] != z:
            return None
        s = SPOTS[r['id']]
        x, y = center(*s['at'])
        both = all(q and q['id'] == r['id'] for q in self.rest)
        dx, dy, pose, face, sort = s['pair' if both and 'pair' in s else 'seats'][r['seat']]
        # A seat that is further up while a story says so: (pixels, method of the field).
        up, when = s.get('lift', (0, ''))
        if up and getattr(self, when)():
            dy -= up  # still drawn before the partners who stand around it
        return [x + dx, y + dy, pose, face, y + sort, r['id']]

    def play_part(self, i, key):
        """The place before the nearest part of a thing: some are several cells `wide`."""
        s = SPOTS[key]
        x, y = center(*s['at'])
        ends = [x+TILE*n for n in (0, *s.get('wide', ()))]
        return min(max(self.players[i]['pos'][0], min(ends)), max(ends)), y

    def free_seats(self, i, s):
        taken = {r['seat'] for n, r in enumerate(self.rest) if r and r['id'] == s['id'] and n != i}
        return [n for n in range(len(s['seats'])) if n not in taken]

    def nearest_seat(self, i, s, free):
        x, px = center(*s['at'])[0], self.players[i]['pos'][0]
        return min(free, key=lambda n: abs(x + s['seats'][n][0] - px))

    def seat_front(self, i, s, seat):
        """Where one stands to sit down on this seat."""
        x, y = center(*s['at'])
        spot = [x + s['seats'][seat][0], y]
        return spot if clear(spot, s['z'], self.walls(i, s['z'])) else [x, y]

    def play_target(self, i, key):
        """Where to stop to use it, or the current position when it is already in reach."""
        s = SPOTS.get(key) if isinstance(key, str) else None
        if not s or self.players[i]['region'] != s['z']:
            return None
        free = self.free_seats(i, s) if s['do'] == 'seat' else []
        if free and not (self.rest[i] and self.rest[i]['id'] == key):
            front = self.seat_front(i, s, self.nearest_seat(i, s, free))
            if dist(front, self.players[i]['pos']) <= BEFORE:
                return list(self.players[i]['pos']), ('play', key)
            return self.play_place(i, s, front), ('play', key)
        x, y = self.play_part(i, key)
        # Whoever keeps their hands on a thing (`work`) goes to a place of their own first: stepping
        # aside afterwards would take the hands off again.
        if self.play_near(i, key) and not ('work' in s and not self.solo and self.crowded(i)):
            return list(self.players[i]['pos']), ('play', key)
        return self.play_place(i, s, [x, y]), ('play', key)

    def play_place(self, i, s, front):
        """The own place beside the friend, but never one behind the thing from which it cannot be used."""
        for thing in ([front[0], front[1]-TILE], front):  # a view into the distance is no thing in between
            spot = self.own_place(i, [thing], [front])
            if self.play_from(s, spot):
                return spot
        return list(front)

    def play_use(self, i, key):
        s = self.play_near(i, key)
        if not s:
            return
        x, y = center(*s['at'])
        do = s['do']
        if do == 'seat':
            return self.play_sit(i, s)
        me = self.players[i]
        me['face'] = s.get('face', 4) or direction(x-me['pos'][0], y-me['pos'][1])  # 0: towards it
        if s.get('still') and (words := self.play_hour(s)):
            # Nothing to do at this hour: only words, no hands and nothing that starts to move.
            self.rung[key] = self.rung.get(key, -1) + 1
            return self.share(i, words[self.rung[key] % len(words)])
        if 'stand' in s:
            dx, dy, self.players[i]['face'] = s['stand'][i]
            self.hands[i] = key, self.now
            if clear([x+dx, y+dy], s['z'], self.walls(i, s['z'])):
                self.stop(i)
                self.players[i]['pos'] = [x+dx, y+dy]
        if do in HANDLERS:
            return HANDLERS[do](self, i, s)
        self.play_at[key] = self.now
        if 'work' in s or 'eye' in s:
            # Each takes the nearer side, unless the other one works or stands there; with `first` the
            # first one has the main job.
            taken = [self.play_hands[key][n][2] for n, *_ in self.play_busy(s) if n != i]
            sides = [n for n in range(len(s.get('work', '1'))) if n not in taken] or [0]
            side = sides[0]
            if 'work' in s and not s.get('first'):
                side = min(sides, key=lambda n: (self.play_crowded(1-i, s, n),
                                                 abs(x+s['work'][n][0]-self.players[i]['pos'][0])))
            self.play_hands.setdefault(key, {})[i] = self.now, tuple(self.players[i]['pos']), side
        if do == 'build':
            n = self.play_built(key)
            if n >= s['top']:
                return self.notice(i, s['full_rain'] if 'full_rain' in s and self.sky in RAIN else BUILD_FULL[key])
            self.flags[key] = f'{self.life.day(self.now)}:{n+1}'
            self.want_save = True
            return self.share(i, BUILD_LINES[key][n])
        if do == 'ring':
            self.rung[key] = self.rung.get(key, -1) + 1
            return self.share(i, ('叮。', '咚。', '叮咚。', '嗡……',
                                  '叮！整个山洞都跟着唱了一声。')[self.rung[key] % s['top']])
        if do == 'try':
            # Every press tells the next of `turns`; two people within four seconds get `pair`.
            who, at = self.play_by.get(key, (i, -99))
            both = who != i and self.now - at < 4
            self.play_by[key] = i, self.now
            self.rung[key] = self.rung.get(key, -1) + 1
            turns = self.play_hour(s)
            both = both and not turns
            self.play_pair[key] = both
            turns = turns or s.get('turns_late') and self.late_hour() and s['turns_late'] or self.sky in RAIN and s.get('turns_rain') or s['turns']
            words, after = s['pair'] if both else turns[self.rung[key] % len(turns)], s.get('after')
            if not after:
                return self.share(i, words)
            # after: seconds, by turn, until what it says has been seen
            self.play_words = [w for w in self.play_words if w[1] != i]
            self.play_words.append([self.now+(max(after) if both else after[self.rung[key] % len(after)]), i, words, key])
            return None
        if do == 'feed':
            return self.share(i, '一把谷子撒下去，扑棱棱，都来了。' if not self.life.night(self.now)
                              else '鸟儿们都睡了。谷子留在台子上，明早它们会看见的。')
        if do == 'treat':
            name = self.treat_name(i)
            return self.share(i, say('牌子上写着「一人一个，不用给钱」。{name}咬了一大口，汁水都流到下巴上了。', name=name))
        self.share(i, self.play_hour(s) or self.play_look(s))

    def play_crowded(self, i, s, side):
        """Whether trainer i stands where somebody working on this side would be drawn."""
        p, (x, y) = self.players[i], center(*s['at'])
        dx, dy = p['pos'][0]-x-s['work'][side][0], p['pos'][1]-y-s['work'][side][1]
        return p['region'] == s['z'] and abs(dx) < 24 and -20 < dy < 36

    def treat_name(self, i):
        from creatures.field_data import FORMS
        return FORMS.get(self.players[i].get('lead'), '伙伴')

    def play_sit(self, i, s):
        if self.rest[i] and self.rest[i]['id'] == s['id']:
            return self.play_stand(i)
        self.play_stand(i)
        free = self.free_seats(i, s)
        if not free:
            return self.notice(i, '这里坐满了，等一会儿吧。')
        seat = self.nearest_seat(i, s, free)
        self.stop(i)
        self.rest[i] = dict(id=s['id'], seat=seat, at=self.now)
        self.players[i]['face'] = 0
        self.notice(i, self.play_hour(s) or self.play_look(s))
        # In solo play the companion comes to a free seat when she is near.
        mate = self.players[1]
        rest = [n for n in free if n != seat]
        if (self.solo and i == 0 and rest and mate['region'] == s['z']
            and dist(mate['pos'], center(*s['at'])) < 130):
            from field.placing import way_to  # which imports the stories, and those import this
            front = self.seat_front(1, s, rest[0])
            self.stop(1)
            self.yielded[1] = None
            self.paths[1] = way_to(mate['pos'], front, s['z'], self.walls(1, s['z']))
            self.mate_seat = (s['id'], rest[0], self.now+MATE_WALK)

    def tick_mate_seat(self):
        """The solo companion on the way to the seat beside the player."""
        if not self.mate_seat:
            return
        key, seat, until = self.mate_seat
        here = self.rest[0] and self.rest[0]['id'] == key and self.now < until
        if here and self.paths[1]:
            return
        s, self.mate_seat = SPOTS[key], None
        if here and dist(self.players[1]['pos'], self.seat_front(1, s, seat)) <= BEFORE:
            self.stop(1)
            self.rest[1] = dict(id=key, seat=seat, at=self.now)
            self.players[1]['face'] = 0
        else:
            self.paths[1].clear()

    def walking(self, i):
        axis = self.axis[i]
        return bool(self.paths[i] or axis and axis[2] > self.now and hypot(*axis[:2]) > .2)

    def play_stand(self, i):
        self.rest[i] = None
        if self.solo and i == 0:
            self.rest[1] = self.mate_seat = None

    def tick_play(self, dt):
        self.tick_mate_seat()
        for i, hand in enumerate(self.hands):
            if hand and (self.now-hand[1] > WORK or (self.walking(i) if not (self.solo and i) else not self.hands[0])):
                self.hands[i] = None
        for i, r in enumerate(self.rest):
            if not r:
                continue
            if self.solo and i:
                # The companion sits down and gets up with the player.
                if not self.rest[0]:
                    self.rest[1] = None
                continue
            if (self.walking(i) or self.fights[i] or self.results[i] or self.panel[i]
                or self.players[i].get('ride') or not self.play_near(i, r['id'])):
                self.play_stand(i)
        self.play_say(self.now)
        let_out(self)
        for step in TICKS:
            step(self)
        return self.roll_ball(dt)

    def play_say(self, now):
        for w in list(self.play_words):
            _, i, text, key = w
            # Whoever walked off or got into a battle or a talk hears nothing of it any more.
            gone = self.fights[i] or self.results[i] or self.panel[i] or not self.play_near(i, key)
            if gone or w[0] <= now:
                self.play_words.remove(w)
            if not gone and w[0] <= now:
                self.share(i, text)

    def roll_ball(self, dt):
        """Walking into the beach ball kicks it. It bounces off things, stops at the water and
        returns to its place when nobody is there. Return whether it moves.
        """
        b, (z, home) = self.ball, BALL_HOME
        near = [p for n, p in enumerate(self.players) if p['region'] == z and not self.rest[n]]
        if not near:
            b.update(pos=list(home), v=[0, 0])
            return False
        for p in near:
            dx, dy = b['pos'][0] - p['pos'][0], b['pos'][1] - p['pos'][1]
            d = hypot(dx, dy)
            if p.get('moving') and d < 15:
                k = (170 if p.get('run') else 120) / max(d, .5)
                b['v'] = [dx * k, dy * k] if d > .5 else [0, 120]
        vx, vy = b['v']
        speed = hypot(vx, vy)
        if speed < 6:
            b['v'] = [0, 0]
            return False
        x, y = b['pos']
        walls = self.wild_walls(z)
        nx, ny = x + vx * dt, y + vy * dt
        if not clear([nx, y], z, walls):
            vx, nx = -vx * .6, x
        if not clear([nx, ny], z, walls):
            vy, ny = -vy * .6, y
        drag = max(0, 1 - 1.5 * dt)
        b.update(pos=[nx, ny], v=[vx * drag, vy * drag], roll=b['roll'] + vx * dt / 7)
        return True


def fences(f, z):
    shut = [s for s in HERE.get(z, ()) if 'shut' in s]
    if not shut:
        return []
    revealed = f.story_regions()  # once for all: every step of every wild partner asks
    return [cell for s in shut if f.play_there(s, revealed) for cell in s['walls']]


def let_out(f):
    """Whoever is on the ground behind a fence (an older save, a jump) steps out in front of it."""
    for i, p in enumerate(f.players):
        for s in HERE.get(p['region'], ()):
            if 'shut' in s and cell(p['pos']) in s['walls'] and f.play_there(s):
                f.stop(i)
                p['pos'] = center(*s['at'])


def hush(f, i):
    """For the first moments a thing does what it does, and people look at it; whoever has their
    hands on it is busy until it is done."""
    p = f.players[i]
    if any(n == i for s in HERE.get(p['region'], ()) if 'work' in s for n, *_ in f.play_busy(s)):
        return True
    return any(f.now-at < SHOW and f.play_near(i, key) for key, at in f.play_at.items())


EPISODE = Episode('map_play', walls=fences, wild_walls=fences, tick=lambda f, dt: f.tick_play(dt), hush=hush)
