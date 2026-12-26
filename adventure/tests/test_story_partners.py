"""Partners of the story travel with both trainers: each gets them once, with a card of their own."""
import tempfile
import unittest

from field.wild import Field
from stories.bay_data import CARP, GYARADOS
from stories.lake import FIRST, LAKE, LAPRAS, LEGEND, NET, SHORE
from stories.lake_stage import SWUM
from stories.north_data import MACHAMP
from test_saves import restored, room
from world.places import SPOTS
from world.regions import TOWN, center


def field(solo=False):
    f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], solo, seed=3)
    f.tide_story['active'] = True
    return f


def count(f, key):
    return [sum(m.get('bond') == key for m in book) for book in f.books]


class StoryPartners(unittest.TestCase):
    def boss(self, f, key):
        for i in (0, 1):
            f.seen[i][key] = '胜利'
            s = SPOTS[key]
            f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
            f.ticket += 1
            f.panel[i] = (key, f.ticket)

    def test_a_boss_joins_both_for_one_ball(self):
        f = field()
        self.boss(f, 'stele')
        tickets = [f.actions(i)['ticket'] for i in (0, 1)]
        # both press in the same step, and one of them twice
        for i in (0, 1, 0):
            f.resolve(i, [tickets[i], 'befriend'])
        self.assertEqual([1, 1], count(f, 'stele'))
        self.assertEqual([9, 10], [bag['balls'] for bag in f.life.bags])
        for i in (0, 1):
            self.assertEqual(SPOTS['stele']['form'], f.gains[i][2])
            self.assertEqual('bond', f.bonded(i, len(f.books[i])-1))

    def test_no_ball_no_partner(self):
        f = field()
        self.boss(f, 'stele')
        f.life.bags[0]['balls'] = 0
        f.resolve(0, [f.actions(0)['ticket'], 'befriend'])
        self.assertEqual([0, 0], count(f, 'stele'))

    def test_a_busy_or_absent_friend_sees_the_card_later(self):
        for away in ('offline', 'result'):
            f = field()
            if away == 'offline':
                f.offline[1] = True
            else:
                f.results[1] = dict(kind='wildResult')
            f.join_team(0, LAPRAS)
            self.assertEqual([1, 1], count(f, LAPRAS))
            self.assertIsNone(f.gains[1])
            f.offline[1], f.results[1] = False, None
            f.tick(.05)
            serial = f.gains[1][0]
            self.assertEqual('lapras', f.gains[1][2])
            for _ in range(10):
                f.tick(1)
            self.assertEqual(serial, f.gains[1][0])  # shown once

    def test_two_partners_show_one_card_after_the_other(self):
        f = field()
        f.join_team(0, LAPRAS)
        f.join_team(1, MACHAMP)
        self.assertEqual(['lapras']*2, [g[2] for g in f.gains])
        for _ in range(9):
            f.tick(1)
        self.assertEqual(['machamp']*2, [g[2] for g in f.gains])

    def test_solo_play_gives_nothing_to_the_companion(self):
        f = field(solo=True)
        f.join_team(0, LAPRAS)
        self.assertEqual([1, 0], count(f, LAPRAS))
        f.settle_records()
        self.assertEqual([1, 0], count(f, LAPRAS))

    def test_both_inviting_lapras_at_once(self):
        f = field()
        f.flags.update({FIRST: '1', NET: '1', SWUM: '1'})  # Lapras has swum over to the landing
        s = SPOTS[SHORE]
        for i in (0, 1):
            f.players[i].update(region=LAKE, pos=center(s['x'], s['y']))
            f.tide_open(i, SHORE)
        tickets = [f.actions(i)['ticket'] for i in (0, 1)]
        for i in (0, 1):
            f.act(i, 'resolve', [tickets[i], 'join'])
        self.assertEqual([1, 1], count(f, LAPRAS))
        f.tick(.05)  # the welcome waited until both pages were answered
        self.assertEqual(['lake_welcome']*2, [p and p[0] for p in f.panel])

    def test_an_old_save_gives_it_to_the_other_exactly_once(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            keys = (LAPRAS, CARP, GYARADOS, MACHAMP, LEGEND, 'hollow')
            for n, key in enumerate(keys):
                i = n % 2
                f.add_mon(i, f.story_mon(i, key), source='throw')
                f.seen[i]['caught:'+key] = True
            # an elite belongs to the one who fought it
            f.add_mon(0, dict(f.story_mon(0, 'stele'), bond='elite9'), source='throw')
            for _ in range(3):
                r.save()
                r = restored(r.path)
                f = r.game.field
                for key in keys:
                    self.assertEqual([1, 1], count(f, key), key)
                self.assertEqual([1, 0], count(f, 'elite9'))
            self.assertLessEqual(max(map(len, f.party)), 6)

    def test_a_card_that_waits_survives_a_reload(self):
        with tempfile.TemporaryDirectory() as folder:
            r = room(folder)
            f = r.game.field
            f.offline[1] = True
            f.join_team(0, LAPRAS)
            r.save()
            f = restored(r.path).game.field
            f.offline = [False, False]
            f.tick(.05)
            self.assertIsNone(f.gains[0])
            self.assertEqual('lapras', f.gains[1][2])
            self.assertEqual([1, 1], count(f, LAPRAS))
            self.assertEqual(TOWN, f.players[1]['region'])


if __name__ == '__main__':
    unittest.main()
