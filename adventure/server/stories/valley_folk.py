"""The two who really live in Red Rock Valley: Auntie Pomegranate, who sells warm stones and baked yams from a big cart
by the south road, and her boy Ember. Her grandmother left the village as a child. They know nothing of what Ninetales
does; before the story ends they only say what everybody there says, and afterwards somebody remembers.

Everything follows from the hour, the sky and the ending; nothing of it is saved. They walk on the server, round
houses and people; web/valley.js draws them.
"""
from field.give_way import give_way, in_the_way
from stories.valley_words import AUNTIE, TINDER, VALLEY
from world.regions import center, route
from world.sky import RAIN

PACE = 46  # pixels per second
# Where the list of places has them; nobody is seen there before the hour is known.
HOME = {AUNTIE: (38, 37), TINDER: (40, 31)}
PONY = (41, 35)
# (from hour, what they do) and where.
DAY = ((6, 'dry'), (11, 'sort'), (17, 'supper'), (21, 'night'))
PLACES = {
    AUNTIE: dict(dry=(41, 19), sort=(38, 36), supper=(38, 37), rain=(38, 36), night=(38, 36), grave=(19, 26)),
    TINDER: dict(dry=(38, 39), sort=(42, 29), supper=(35, 37), rain=(40, 36), night=(40, 36), sow=(29, 31)),
}
WORDS = {
    AUNTIE: dict(
        dry=('这石板省柴。辣椒摊一上午，下午就能收。', '你要是背疼，躺一会儿，不收钱。'),
        sort=('热石头，揣怀里能暖半天！往北走的都要买一块。', '挑石头有讲究。敲一敲，声音脆的凉得慢。',
              '西头那边，天一黑就有饼香。我奶奶说，闻见了就点个头，别进去吵人家。'),
        supper=('锅里是辣椒炖豆子。坐，多一双筷子的事。', '西头那边，天一黑就有饼香。我奶奶说，闻见了就点个头，别进去吵人家。'),
        rain=('进来躲躲！雨落在石头上全是白汽，路都看不清。',),
        after=('我奶奶小时候，就住在西头那个村子里。后来水干了，他们一车一车往南边搬。', '她说村里有个卖花的绯姨，谁家孩子哭，就给谁一枝花。',
               '热石头，揣怀里能暖半天！往北走的都要买一块。'),
        grave=('奶奶临走还念叨，说给绯姨留了三袋米，不知道够不够吃。', '……我给她补上。')),
    TINDER: dict(
        dry=('嘘，蛋在下面睡觉呢。数到十才能叫它。', '这水是从湖那边渗过来的。我妈小时候，这儿还是干的！', '太早提上来是稀的！我妈能喝，我不行。'),
        sort=('别站那么近，它会「噗」！', '这一个是我的，那一个也是我的。……好吧，那一个给你。'),
        supper=('妈，好了没？妈，现在呢？', '火炭比我先吃！它是马，它要长个子。'),
        rain=('你看火炭，雨一淋，它头上就冒烟。',),
        after=('妈，那边的花是真的！我摸过了！', '我种的花籽要一天浇一回水。我都记着呢。'),
        sow=('一个坑，三颗籽。一颗给鸟，一颗给风，一颗给绯婆婆。', '你别踩！……好了，这边可以踩。')),
}


class Local:
    """As field/give_way.py wants somebody who walks."""

    def __init__(self, key):
        self.key, self.z = key, VALLEY
        self.pos, self.goal, self.waypoints = center(*HOME[key]), HOME[key], []
        self.direction, self.aside, self.part, self.turn = 0, None, '', [0, 0]


class ValleyFolk:
    """Mixed into ValleyStory."""

    def init_valley_folk(self):
        self.valley_locals = {key: Local(key) for key in (AUNTIE, TINDER)}
        self.valley_settled = False
        self.valley_steps = None  # who is about to take a step, and is not in their own way

    def valley_over(self):
        """Days since the village has gone for good, or None."""
        return self.valley_days() if self.valley_phase() in ('ruin', 'rest') else None

    def valley_local_part(self, key):
        hour, days = self.life.hour(self.now), self.valley_over()
        part = next((name for start, name in reversed(DAY) if hour >= start), 'night')
        if self.sky in RAIN and part != 'night':
            return 'rain'
        if days and key == AUNTIE and 6 <= hour < 9:
            return 'grave'
        if days and key == TINDER and 14 <= hour < 17:
            return 'sow'
        return part

    def valley_local_in(self, key):
        """In the cart, asleep behind the cloth."""
        who = self.valley_locals[key]
        return who.part == 'night' and not who.waypoints

    def valley_local_words(self, i, key):
        who, name = self.valley_locals[key], '石榴婶' if key == AUNTIE else '小灶'
        part = 'after' if self.valley_over() and who.part in ('sort', 'supper', 'dry') and who.turn[i] % 2 else who.part
        lines = WORDS[key].get(part) or WORDS[key]['sort']
        return ((name, lines[(max(1, who.turn[i])-1) % len(lines) if part != 'after' else who.turn[i]//2 % len(lines)]),)

    def tick_valley_folk(self, dt):
        here = self.valley_here()
        for key, who in self.valley_locals.items():
            part, self.valley_steps = self.valley_local_part(key), key
            goal = PLACES[key][part]
            if not here or not self.valley_settled:
                who.part, who.goal, who.pos, who.waypoints, who.aside = part, goal, list(center(*goal)), [], None
                continue
            if any(self.panel[i] and self.panel[i][0] == key for i in here):
                i = next(i for i in here if self.panel[i] and self.panel[i][0] == key)
                who.direction = self.valley_facing(who.pos, self.players[i]['pos'])
                continue  # nobody walks off in the middle of a talk
            if part != who.part:
                who.part, who.turn = part, [0, 0]
            if goal != who.goal:
                who.goal, who.aside = goal, None
                who.waypoints = route(who.pos, center(*goal), VALLEY, travel=True, blocked=self.valley_walls())
                if not who.waypoints:
                    who.pos = list(center(*goal))
            if who.aside and not who.waypoints and give_back(self, who):
                who.waypoints, who.aside = [list(who.aside['back'])], None
            if give_way(self, who, self.valley_walls()):
                continue
            left = PACE*dt
            while who.waypoints and left > .01:
                q = who.waypoints[-1]
                gap = max(.001, ((q[0]-who.pos[0])**2+(q[1]-who.pos[1])**2)**.5)
                who.direction = self.valley_facing(who.pos, q) if gap > 1 else who.direction
                k = min(1, left/gap)
                who.pos = [a+(b-a)*k for a, b in zip(who.pos, q)]
                left -= gap*k
                if k == 1:
                    who.waypoints.pop()
            if not who.waypoints and not who.aside:
                who.direction = 4 if part in ('dry', 'grave', 'sow') and key == AUNTIE or part == 'sort' and key == TINDER else 0
        self.valley_settled, self.valley_steps = bool(here), None

    def valley_folk_view(self):
        """[look, x, y, face, whether they walk, pose] of those who are out."""
        return [['auntie' if key == AUNTIE else 'tinder', *(round(v, 1) for v in who.pos), who.direction, int(bool(who.waypoints)), '']
                for key, who in self.valley_locals.items() if not self.valley_local_in(key)]


def give_back(f, who):
    """Whether the place somebody stood on is free again."""
    return all((who.aside['back'][0]-pos[0])**2+(who.aside['back'][1]-pos[1])**2 >= room**2 for pos, room, *_ in in_the_way(f, VALLEY))
