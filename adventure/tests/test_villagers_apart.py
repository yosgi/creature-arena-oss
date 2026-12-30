"""On the four newest maps no two people stand on one spot or before each other's face, at any hour and stage."""
import unittest

import test_maple_presses as maple
import test_mist_pines_presses as pines
import test_north_presses as north_presses
import test_red_rock_valley_presses as valley_presses
from field.somebody import SOMEBODY
from presses import set_hour
from stories import maple_story, maple_town, north_data, north_folk, school, valley_words
from stories.registry import hooks
from test_north_story import finish_gather, make
from world.regions import Z, center, sign_landing

AWAY = Z('starfall_lake')
WIDE, HIGH = 20, 20  # pixels: nearer than this in both directions, the head of one lies on the face of the other
SKIES = '晴', '小雨'


def standing(f, z):
    """[(name, pixels)] of everybody on this map who does not walk: as spots, and as the stories keep them."""
    spots = []
    for s in SOMEBODY.get(z, ()):
        here = f.place_now(s, z)
        if here and ('trainer' in here or s.get('stays')):
            spots.append((s['id'], center(here['x'], here['y'])))
    spots += [('resident', r.pos) for r in f.life.residents if r.z == z and (r.met or not r.moving)]
    return spots, [('story', p) for people in hooks('people') for p in people(f, z) or ()]


def close(p, q, within=(WIDE, HIGH)):
    return abs(p[0]-q[0]) < within[0] and abs(p[1]-q[1]) < within[1]


def crowded(f, z):
    spots, kept = standing(f, z)
    # The same person is often in both lists.
    both = spots+[row for row in kept if not any(close(row[1], at, (6, 6)) for _, at in spots)]
    return {(a, b, tuple(map(round, p)), tuple(map(round, q))) for rows in (both, kept)
            for n, (a, p) in enumerate(rows) for b, q in rows[n+1:] if close(p, q)}


class Apart(unittest.TestCase):
    def look(self, name, f, z, rooms=()):
        """Every half hour of a day, dry and in the rain. People go to their places while nobody looks."""
        found = {}
        for sky in SKIES:
            for half in range(48):
                set_hour(f, half/2+.05)
                for region in (AWAY, z):
                    for i, p in enumerate(f.players):
                        f.stop(i)
                        x, y = sign_landing(region)
                        p.update(region=region, pos=center(x+i, y))
                        f.panel[i], f.words[i], f.unread[i], f.grace[i] = None, [], [], f.now+99
                    for _ in range(3):
                        f.sky = sky
                        f.tick(.25)
                for where in (z, *rooms):
                    for row in crowded(f, where):
                        found.setdefault(row, (where, sky, half/2))
        self.assertEqual({}, found, name)

    def test_north_wind_mountain(self):
        for step in ('new', *north_data.ORDER, 'untold'):
            with self.subTest(step):
                f = make(False)
                if step == 'new':
                    f.flags.pop('north_met')
                elif step != 'gather':
                    finish_gather(f)
                    f.flags[north_data.STEP] = 'done' if step == 'untold' else step
                    if step in ('beam', 'nail', 'walk', 'soup', 'done', 'untold'):
                        f.flags['north_nest'] = 1
                    if step in ('done', 'untold'):
                        f.flags.update(north_presses.DONE)
                    if step == 'untold':  # old Mubo waits at the post, whatever the hour
                        f.flags.pop(north_data.TOLD, None)
                f.north_reset()
                self.look(step, f, north_data.WIND, (north_folk.SHED, north_folk.HOUSE))

    def test_red_rock_valley(self):
        for stage in (*valley_presses.STAGES, 'kept'):
            with self.subTest(stage):
                f = valley_presses.field('choice' if stage == 'kept' else stage, False)
                if stage == 'kept':  # the last day of the village
                    f.flags.update({valley_words.FOX: valley_words.LEAVE, valley_words.DAY: str(f.life.day(f.now)+1)})
                    f.init_valley()
                self.look(stage, f, valley_words.VALLEY)

    def test_mist_pines_and_the_school(self):
        for stage in pines.STATES:
            with self.subTest(stage):
                f = pines.game(False)
                f.flags.update(pines.STATES[stage])
                self.look(stage, f, school.FOREST, (school.SCHOOL,))

    def test_maple_town(self):
        for stage in maple.READ:
            with self.subTest(stage):
                f = maple.game(False)
                for i in (0, 1):
                    for key in maple.READ[stage]:
                        f.note_read(i, key)
                    if stage == 'after':
                        f.seen[i]['maple'] = '胜利'
                self.look(stage, f, maple_town.TOWN, (maple_town.LOBBY, maple_story.ROOF, maple_story.GYM, maple_town.STATION))
