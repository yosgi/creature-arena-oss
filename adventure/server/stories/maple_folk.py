"""Nine people of Maple Town and their days.

Everyone has one place at a time: one for the day, one for the evening, their own home for the night, and
somewhere dry when it rains. What they say follows the hour, the sky and what the two have done in the town.
Nothing here is needed for the main story.
"""
from math import atan2, dist, pi

from field.movement import direction
from stories.maple_story import LAPPED, RAILS
from world.regions import TILE, Z, cell, center
from world.sky import RAIN

TOWN = Z('maple_bridge')
HOME = 'home'
DRIVER = 'town_driver'
SPEED = 38
SEEN = 400, 260  # pixels from a trainer: a little more than one half of the picture
DAY, EVENING, NIGHT = 7, 16.5, 20.5  # from these hours on
# key: name, look in web/maple_folk_looks.js with its figure, then where they are by day, in the evening, at
# night and in the rain. A place is (cell, what they do there, which way they look: 0 down, 2 left, 4 up,
# 6 right) or HOME.
PEOPLE = {
    'town_v0': ('阿九', 2, 'maple_nine', ((22, 25), 'count', 0), ((25, 40), 'count', 6), HOME, ((22, 15), 'dry', 0)),
    'town_v1': ('芝芝', 4, 'maple_treat', ((36, 24), 'treat', 0), ((35, 36), 'treat', 0), HOME, ((28, 15), 'dry', 0)),
    'town_v2': ('老靴', 1, 'maple_boots', ((12, 25), 'boots', 6), ((8, 35), 'boots', 6), HOME, ((8, 35), 'boots', 6)),
    'town_v3': ('阿哇', 6, 'maple_dizzy', ((24, 34), 'dizzy', 0), ((24, 34), 'dizzy', 0), HOME, ((41, 45), 'dry', 0)),
    'town_v4': ('阿律', 3, 'maple_nodder', ((48, 24), 'nod', 0), ((48, 33), 'nod', 0), HOME, HOME),
    'town_v5': ('蛾嫂', 0, 'maple_moth', HOME, ((53, 24), 'moths', 0), ((53, 24), 'moths', 0), HOME),
    'town_v6': ('小丰', 5, 'maple_third', ((33, 36), 'medal', 0), ((44, 27), 'medal', 0), HOME, ((41, 24), 'dry', 0)),
    # Once he has told his stories he spends an hour or two beside the engine he used to drive.
    'town_driver': ('坐过站的爷爷', 0, 'grandpa', ((59, 44), 'rest', 2), HOME, HOME, HOME),
    'town_v7': ('棉姨', 7, 'maple_quilt', ((6, 30), 'quilt', 0), ((10, 28), 'quilt', 0), HOME, ((6, 30), 'fold', 0)),
}
# What each says: always, then in the evening or at night, in the rain, after the badge of this trainer, and
# after they saw the rails from the roof. The newest matter comes first.
OUT = (15, 16.5)
LINES = {
    'town_driver': dict(
        any=('这辆就是我开的。那时候她是全镇最快的。', '把手上那只手印，你把手放上去试试。……大一点吧？那是我的。', '坐一会儿就走，小火车还等着我去打瞌睡。'),
        late=(), rain=(),
        badge=('听说你们赢了双胞胎。他们小时候也坐过这车，一人占一边窗。',),
        rails=('北边那条线，我年轻时替人开过一趟。冷得很，我把帽子拉到了鼻子上。',)),
    'town_v0': dict(
        any=('我数过了，镇上一共有九十九只猫。', '不对，刚才那只数过两遍。'),
        late=('晚上只数眼睛就行，两只算一只。', '有一只只睁一只眼，我不知道该怎么算。'),
        rain=('下雨天猫都不见了。今天先记零只。',),
        badge=('你们打赢了那对双胞胎？道馆后门那只也看见了，它点了头。',),
        rails=('屋顶上有猫吗？……没有啊。那就是九十八只。',)),
    'town_v1': dict(
        any=('我约了三个朋友，来了五个。', '多出来的两位正在吃我的冰淇淋。'),
        late=('五个人都说改天请我。没有一个说是哪天。',),
        rain=('下雨他们也来了。来了六个。',),
        badge=('赢了要庆祝吧？去哪家？我就问问，没说我也去。',),
        rails=('那么高的楼上能看见冰淇淋摊吗？排队的人多不多？',)),
    'town_v2': dict(
        any=('刚钓上来的靴子，左脚的。', '右脚那只昨天钓到的，正好一双！'),
        late=('傍晚钓上来的都是拖鞋。鞋也要下班。',),
        rain=('雨天水涨，靴子浮得高。我这身雨衣也是钓的。',),
        badge=('听说双胞胎输给你们了。来，这只左脚的……算了，你们穿不下。',),
        rails=('铁轨那头冷。要去的话，先找我挑一双厚的。',)),
    'town_v3': dict(
        any=('我家伙伴坐摩天轮，会一直喊「哇」。', '其实喊的是我。'),
        late=('晚上坐更好，看不见有多高。', '……其实看得见。'),
        rain=('下雨天轮子照转。我一点也不高兴。真的。',),
        badge=('在双胞胎面前也没喊「哇」？你们真沉得住气。',),
        rails=('你们上过屋顶了？没有栏杆那种？……有啊。那我也不去。',)),
    'town_v4': dict(
        any=('送货机器人见人就点头。', '所以我也见它就点头，已经点了一早上了。'),
        late=('它收工前也点了一下。我想那是「明天见」。',),
        rain=(),
        badge=('恭喜！……你看，它也朝你点头了。',),
        rails=('那栋楼里的人也点头，可是没有机器人点得认真。',)),
    'town_v5': dict(
        any=('新路灯晚上特别亮，我家窗台上天天有蛾子开会。', '它们比我们睡得还晚。'),
        late=('今晚来了十二只。最大的那只坐在主位上。',),
        rain=(),
        badge=('你们赢的那天晚上，蛾子绕着道馆的灯转了好久。',),
        rails=('你们从屋顶往下看，我家窗台是不是最热闹？',)),
    'town_v6': dict(
        any=('赛跑那天，我的伙伴拿了第三。', '一共三只。我们庆祝了一整晚！'),
        late=('我们每天晚上还练一圈。它练，我喊。',),
        rain=('雨天不练。它说的。我听它的。',),
        badge=('第一名是什么感觉？……和第三名差不多吧？我们那天也特别高兴。',),
        rails=('从屋顶跑下来要多久？别真跑，我就是问问。',)),
    'town_v7': dict(
        any=('在这儿晾被子，会多出一股红叶味。', '小火车一过，被子还会朝你招手。'),
        late=('太阳下山了，再晒就晒进月亮了。凉的。',),
        rain=('快帮我看看，还有没有落下的？……没有？那就好。',),
        badge=('赢了也要好好睡觉。被子晒过，做的梦都是干的。',),
        rails=('往北走？那边冷。被子可不能只带一条。',)),
}


def part(hour):
    """0 by day, 1 in the evening, 2 at night."""
    return 0 if DAY <= hour < EVENING else 1 if EVENING <= hour < NIGHT else 2


def plan(key, hour, wet=False):
    """(cell, doing, face) of this person now, or HOME."""
    places, now = PEOPLE[key][3:], part(hour)
    if places[now] == HOME or key == DRIVER and not OUT[0] <= hour < OUT[1]:
        return HOME
    return places[3] if wet else places[now]


class MapleFolk:
    """Mixed into Field with MapleTown."""

    def init_maple_folk(self):
        self.maple_folk = {}  # key -> dict(pos, goal, path, doing, face, moving)

    def maple_folk_plan(self, key):
        if key == DRIVER and LAPPED not in self.flags:
            return HOME
        return plan(key, self.life.hour(self.now), self.sky in RAIN)

    def maple_folk_of(self, key):
        """Where this person is. Whoever is at home is not drawn and keeps their last place."""
        if key not in self.maple_folk:
            now = self.maple_folk_plan(key)
            goal, doing, face = (PEOPLE[key][3], HOME, 0) if now == HOME else now
            if now == HOME:
                goal = next(p for p in PEOPLE[key][3:] if p != HOME)[0]
            self.maple_folk[key] = dict(pos=center(*goal), goal=goal, path=[], face=face, doing=doing, moving=False)
        return self.maple_folk[key]

    def maple_folk_held(self, key):
        """Somebody talks to them, is on the way to them, or stands right before them and reads."""
        if any(w and tuple(w[1][:2]) == ('spot', key) for w in self.walk_to):
            return True
        said = self.town_bubbles.get(key)
        return bool(said and self.now-said[0] < 5)

    def maple_folk_watched(self, at):
        return any(p['region'] == TOWN and not self.offline[i] and abs(p['pos'][0]-at[0]) < SEEN[0]
                   and abs(p['pos'][1]-at[1]) < SEEN[1] for i, p in enumerate(self.players))

    def tick_maple_folk(self, dt):
        """Whether somebody walks where a trainer can see it."""
        from activities.life import stroll_route
        seen = any(p['region'] == TOWN and not self.offline[i] for i, p in enumerate(self.players))
        for key in PEOPLE:
            now, who = self.maple_folk_plan(key), self.maple_folk_of(key)
            who['moving'] = False
            if self.maple_folk_held(key):
                continue
            if (now == HOME) != (who['doing'] == HOME) and self.maple_folk_watched(
                    who['pos'] if now == HOME else center(*now[0])):
                continue  # nobody comes or goes before the eyes of a trainer: they wait until nobody looks
            if now == HOME:
                who.update(doing=HOME, path=[])
                continue
            goal, doing, face = now
            if who['doing'] == HOME or not seen:  # out of the door, or with nobody there to see them walk
                who.update(pos=center(*goal), goal=goal, path=[])
            elif goal != who['goal']:
                who['goal'], who['path'] = goal, stroll_route(who['pos'], *goal, TOWN) or []
                if not who['path']:
                    who['pos'] = center(*goal)
            if not who['path']:
                who.update(doing=doing, face=face)
                continue
            who['doing'], left = 'walk', SPEED*dt
            while who['path'] and left > 0:
                (u, v), (x, y) = who['path'][-1], who['pos']
                far = dist((x, y), (u, v))
                if far:
                    who['face'], who['moving'] = round(atan2(x-u, v-y)*4/pi) % 8, True
                if far <= left:
                    who['pos'], left = list(who['path'].pop()), left-far
                else:
                    who['pos'], left = [x+(u-x)*left/far, y+(v-y)*left/far], 0
        return seen and any(who['moving'] for who in self.maple_folk.values())

    def maple_folk_there(self, key):
        return self.maple_folk_of(key)['doing'] != HOME

    def maple_folk_stand(self):
        """Nobody walks through them (field/somebody.py)."""
        return [who['pos'] for key in PEOPLE for who in (self.maple_folk_of(key),)
                if not who['moving'] and who['doing'] != HOME]

    def maple_folk_point(self, point):
        key = point['id']
        if key not in PEOPLE:
            return point
        who = self.maple_folk_of(key)
        x, y = cell(who['pos'])
        point.update(x=x, y=y, px=round(who['pos'][0], 1), py=round(who['pos'][1], 1), face=who['face'],
                     moving=who['moving'], doing=who['doing'])
        said = self.town_bubbles.get(key)
        if said and self.now-said[0] < 5:
            near = min((p['pos'] for p in self.players if p['region'] == TOWN),
                       key=lambda q: dist(q, who['pos']), default=None)
            if near and dist(near, who['pos']) < TILE*3:
                point['heed'] = direction(near[0]-who['pos'][0], near[1]-who['pos'][1])
        return point

    def maple_folk_lines(self, i, key):
        """What this person has to say to this trainer now, the newest first."""
        lines, hour = LINES[key], part(self.life.hour(self.now))
        return (*(lines['rain'] if self.sky in RAIN else lines['late'] if hour else ()),
                *(lines['rails'] if self.has_read(i, RAILS) else ()),
                *(lines['badge'] if self.maple_badge(i) else ()), *lines['any'])
