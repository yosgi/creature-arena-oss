"""The current weather of a room and the rare legends that depend on it."""
from random import Random

from stories.registry import hooks
from world.regions import STORM_ZONES
from world.sky import RAIN, SKY, SKY_START, weather_at

# Raikou only comes during a thunderstorm, and each storm has a 20% chance.
RAIKOU_CHANCE = .2
STORM_ROLL = 'storm-roll'
ENTEI_CHANCE = .2  # Entei: rolled once per clear spell, after the village story is finished
SUN_ROLL = 'sun-roll'


class Weather:
    """Mixed into Expedition."""

    def init_weather(self, seed):
        self.sky_step = -1
        self.storm_rng = Random(seed)
        self.entei_near = False
        self.sky = '晴'
        self.tide = False

    def start_weather(self):
        h = self.life.hour(self.now)
        self.tide = int(h)%6 < 3
        cycle, k, sky = weather_at(self.life.offset+self.now-SKY_START)
        # A story may ask for rain where its trainers stand, so nobody waits for the weather.
        wet = any([calls(self) for calls in hooks('calls_rain')])
        step = (cycle*len(SKY)+k, wet)
        if step == self.sky_step:
            return
        self.sky_step = step
        self.sky = '小雨' if wet and sky not in RAIN else sky
        if self.sky == '雷雨' and self.raikou_comes(cycle):
            self.storm_zone = STORM_ZONES[cycle%len(STORM_ZONES)]
        else:
            self.storm_zone = -1
        # Entei stays away until the village story is over, so that it does not stand in the
        # middle of it.
        self.entei_near = (self.sky == '晴' and 'village' in self.flags
                           and self.legend_comes(SUN_ROLL, step[0], ENTEI_CHANCE))

    def raikou_comes(self, cycle):
        return self.legend_comes(STORM_ROLL, cycle, RAIKOU_CHANCE)

    def legend_comes(self, roll, span, chance):
        """Whether a legend comes in this weather slot. Rolled once per slot and saved, so
        restarting the game does not roll again.
        """
        last, _, came = str(self.flags.get(roll, '')).partition(':')
        if last != str(span):
            came = '1' if self.storm_rng.random() < chance else '0'
            self.flags[roll] = str(span)+':'+came
            self.want_save = True
        return came == '1'
