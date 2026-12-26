"""The flock comes home in the evening, and whoever likes walks along behind the last sheep.

Nothing depends on it and nothing is handed out. One of the two sees that the last one is slow; when
all eleven are in the fold, one of them says so. Once an evening. The sheep themselves are drawn by
web/maps/ranch_flock.js, which has the same timetable as world/ranch_flock.py.
"""
from math import dist

from stories.ranch_blanket import RANCH
from world import ranch_flock
from world.regions import center

SEES, BEHIND = 170, 100  # pixels from the last sheep: somebody notices it; somebody walks with it
WALKED = 5  # seconds beside it that count as having come along
FOLD, NEAR = (17, 22), 230  # who stands this near sees them all together
LATE = 8  # minutes of the game after which it is no news any more
SLOW = '最后那只走得好慢。陪它走一段？'
CAME_ALONG = ('十一只，都到齐了！最后那只一路上老回头看你。', '到齐啦！有人陪着，最后那只今天走得真稳。',
              '都进圈了。最后那只还在看你呢，像是说明天见。')
ALL_IN = ('一，二，三……十一。都到家了。', '你听，进了圈，铃铛就慢慢不响了。', '都回来啦。挤成一团，真暖和。')


class RanchDusk:
    def init_dusk(self):
        self.dusk_day, self.dusk_said, self.dusk_with = None, set(), [0, 0]

    def tick_dusk(self, dt):
        minutes, day = self.life.hour(self.now)*60, self.egg_morning()
        if day != self.dusk_day:
            self.dusk_day, self.dusk_said, self.dusk_with = day, set(), [0, 0]
        if not ranch_flock.LEAVE <= minutes <= ranch_flock.HOME+LATE or not self.tide_story['active']:
            return
        here = [i for i in self.farm_seats() if self.players[i]['region'] == RANCH and not self.offline[i]]
        tail = ranch_flock.tail(minutes)
        if tail:
            for i in here:
                far = dist(self.players[i]['pos'], tail)
                if far < BEHIND:
                    self.dusk_with[i] += dt
                if far < SEES:
                    self.dusk_say(i, 'slow', SLOW)
        elif minutes >= ranch_flock.HOME:
            for i in sorted(here, key=lambda i: -self.dusk_with[i]):
                if dist(self.players[i]['pos'], center(*FOLD)) < NEAR:
                    rows = CAME_ALONG if self.dusk_with[i] >= WALKED else ALL_IN
                    self.dusk_say(i, 'home', rows[day % len(rows)])

    def dusk_say(self, i, what, text):
        """The friend beside trainer i says it, or i alone to themselves. It interrupts nothing: while
        something goes on, it waits."""
        if what in self.dusk_said or not self.bond_free(i) or any(self.speech) or self.playing_here(i):
            return
        beside = self.solo or len(self.witnesses(i)) > 1
        self.dusk_said.add(what)
        self.speak_up(1-i if beside else i, text)

    def playing_here(self, i):
        from stories.registry import hooks  # which imports this story
        return any(self.players[i]['region'] in (playing(self) or ()) for playing in hooks('playing'))
