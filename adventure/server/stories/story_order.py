"""The fixed order of the story from the lake on: which part must be over before the next zones open.

The meadow and the ranch open in their own stories. From the lake on STAGES decides, and
every way of travelling asks the same rule (Roads.gate_open): roads, boats, shortcuts, signposts,
flying and mounts at sea. docs/story_script.md tells the story in this order.

Saves from before this order keep every stage they already set foot in, so nobody is shut out of a
place or left between two closed roads.
"""
from collections import namedtuple

from field.awake import waits_for
from stories.episode import Episode
from stories.lake import FIRST, NET
from stories.north_data import MACHAMP
from stories.ranch import FRAUD
from world.regions import Z

# done(field): whether the part before these zones is over; news: what the two hear then.
Stage = namedtuple('Stage', 'zones done news')
STAGES = [Stage(frozenset(map(Z, zones)), done, news) for zones, done, news in (
    # The gym of the ranch belongs to the main story; one badge in the team is enough.
    (('starfall_lake',), lambda f: FRAUD in f.flags and f.order_badge('wind'),
     '芦苇径的路开了，一直往东，就是星落湖。'),
    (('fog_woods',), lambda f: f.lake_roads_open(),
     '湖东的雾桥能走了。黑衣人就是往那边撤的。'),
    (('shipwreck_bay', 'white_sand', 'rocky_shore', 'evergreen_wood'), lambda f: f.fog_done(),
     '雾林边上有新的车辙，一直通到海边。去沉船湾的路开了。'),
    (('red_rock_valley', 'moonview_cave'), lambda f: f.bay_over(),
     '「他们往北去了。」那就也往北走。去赤岩谷的路开了。'),
    (('mist_pines',), lambda f: f.valley_phase() in ('ruin', 'rest', 'kept'),
     '村子西边，褪色的古道通了。沿着它走，就是雾松林。'),
    (('north_wind',), lambda f: f.school_over(), '雾松林的尽头能看见雪山。去北风山的路开了。'),
    (('maple_wood', 'maple_bridge'), lambda f: MACHAMP in f.flags,
     '桥通了，山那边是一片枫树林。去枫桥镇的路开了。'))]


class StoryOrder:
    """Mixed into Field."""

    def init_order(self):
        self.order_told = None  # number of stages the two have heard about, None before the first look

    def load_order(self, value):
        self.order_told = value if type(value) is int and 0 <= value <= len(STAGES) else None

    def order_badge(self, gym):
        return any(row.get(gym) == '胜利' for row in self.seen[:1 if self.solo else 2])

    def order_stage(self):
        """How many stages are open: up to the farthest one the two have been to, and from there
        every one whose condition is met. What an old save skipped before that does not hold it up.
        """
        been = self.reached_zones()
        n = max((n for n, stage in enumerate(STAGES, 1) if been & stage.zones), default=0)
        while n < len(STAGES) and STAGES[n].done(self):
            n += 1
        return n

    def order_opens(self):
        return frozenset().union(*(stage.zones for stage in STAGES[:self.order_stage()]))

    def order_goal(self, i):
        """Far away from the ranch or the lake, point back at the story there that is still open."""
        if not self.tide_story['active'] or not all(self.goal_done(i, k) for k in ('road', 'wind')):
            return None
        if FRAUD not in self.flags:
            return self.ranch_goal(Z('ranch'))
        return None if self.lake_roads_open() else NET if FIRST in self.flags else FIRST

    def tick_order(self):
        """Say which road has opened, once nobody is in the middle of something."""
        from stories import scenes
        from stories.registry import hooks  # which imports this module
        if not self.tide_story['active']:
            return
        n = self.order_stage()
        if (self.order_told is None or n <= self.order_told
            or self.reached_zones() & STAGES[n-1].zones):  # they are there already
            self.order_told = n
            return
        here = [i for i in self.team(0) if not self.offline[i]]
        if here and not scenes.showing(self) and not any((self.fights[i] or waits_for(self, i)) and (
                self.busy(i) or self.words[i] or self.talk_coming(i) or self.cards_due[i]
                or self.now-(self.gains[i] or (0, -9))[1] < 8  # the card of a new partner
                or any(holds(self, i) for holds in hooks('holds'))) for i in here):
            self.order_told = n
            self.big_all(STAGES[n-1].news)


EPISODE = Episode(
    'order', StoryOrder,
    start=lambda f: f.init_order(),
    tick=lambda f, dt: f.tick_order(),
    opens=lambda f: f.order_opens(),
    # Kept, so that news still waiting when the game is closed is told next time.
    save_key='storyOrder',
    save=lambda f: f.order_told,
    load=lambda f, value: f.load_order(value),
    later_goal=lambda f, i: f.order_goal(i))
