"""Hidden elites are tracked across three marks and a stake-out before they can be challenged."""
import unittest
from math import dist

from activities.life import HOUR
from field.trails import TRAILS, TRAIL_STAY
from field.wild import Field
from rooms import saves
from world.places import SPOTS
from world.regions import Z, center, route


def game(solo=False):
    return Field([dict(partner=0), dict(partner=1)], solo, seed=3)


class Trail(unittest.TestCase):
    def setUp(self):
        self.f = game()
        self.f.life.offset = 10*HOUR-self.f.now  # ten in the morning

    def stand(self, key, i=0):
        f = self.f
        p = f.players[i]
        p['region'] = SPOTS[key]['z']
        s = f.nearest(i, key)
        p['pos'] = center(s['x'], s['y'])
        return s

    def look(self, key, i=0):
        self.stand(key, i)
        self.f.act(i, 'site', key)
        return self.f.view(i)['trip']['point']

    def spot(self, key, i=0):
        return next(s for s in self.f.view(i)['trip']['spots'] if s['id'] == key)

    def test_marks_are_spread_and_reachable(self):
        self.assertEqual({'elite9'}, set(TRAILS))
        for key, pts in TRAILS.items():
            z = SPOTS[key]['z']
            for a, b in zip(pts, pts[1:]):
                self.assertTrue(8 <= dist(a, b) <= 13, (key, a, b))
                self.assertTrue(route(center(*a), center(*b), z, True), key)

    def test_footprint_never_shows_the_elite(self):
        f = self.f
        self.stand('elite9')
        s = self.spot('elite9')
        self.assertEqual(('', 0), (s['form'], s['level']))
        self.assertTrue(s['hidden'])
        a = self.look('elite9')
        names = [c for c, _ in a['buttons']]
        self.assertNotIn('fight', names)
        self.assertEqual('', a['form'])
        self.assertIn('痕迹往', a['text'])
        # The footprint moved on. Its new place is the second mark, not the den.
        s = f.nearest(0, 'elite9')
        self.assertEqual(TRAILS['elite9'][1], (s['x'], s['y']))
        # The trail is part of the shared map: the friend sees the same, second mark (couch halves agree).
        f.players[1]['region'] = SPOTS['elite9']['z']
        self.assertEqual(TRAILS['elite9'][1],
                         (f.nearest(1, 'elite9')['x'], f.nearest(1, 'elite9')['y']))
        self.assertEqual(1, f.trail_stage(1, 'elite9'))

    def test_either_trainer_moves_the_shared_trail_on(self):
        f = self.f
        self.look('elite9')
        f.panel[0] = None
        # The friend picks up from the second mark; both now follow the third.
        a = self.look('elite9', 1)
        self.assertIn('痕迹往', a['text'])
        self.assertEqual([2, 2], [f.trail_stage(i, 'elite9') for i in (0, 1)])
        self.assertEqual(f.nearest(0, 'elite9'), f.nearest(1, 'elite9'))

    def test_hidden_marks_cannot_be_auto_walked(self):
        f = self.f
        self.look('elite9')
        f.panel[0] = None
        f.players[0]['pos'] = center(*TRAILS['elite9'][0])
        f.players[0]['pos'][0] += 0
        far = dist(f.players[0]['pos'], center(*TRAILS['elite9'][1]))
        self.assertGreater(far, 200)
        f.act(0, 'site', 'elite9')
        self.assertFalse(f.paths[0])
        self.assertIn('在你的西边', f.notices[0][1])
        self.assertIn('自己找', f.notices[0][1])

    def test_search_gives_a_bearing_not_a_route(self):
        f = self.f
        z = SPOTS['elite9']['z']
        f.players[0].update(region=z, pos=center(32, 24))
        for k in [s['id'] for s in f.spots_for(0, z) if not s.get('hidden')]:
            f.seen[0][k] = 'x'
        f.act(0, 'search', None)
        self.assertFalse(f.paths[0])
        self.assertIn('边', f.notices[0][1])

    def follow_to_den(self, key):
        for _ in range(3):
            a = self.look(key)
            self.f.panel[0] = None
        return self.look(key)

    def test_stake_out_reveals_then_challenge(self):
        f = self.f
        a = self.follow_to_den('elite9')
        self.assertEqual(TRAILS['elite9'][2],
                         (f.nearest(0, 'elite9')['x'], f.nearest(0, 'elite9')['y']))
        self.assertEqual(['wait'], [c for c, _ in a['buttons']])
        f.act(0, 'resolve', [a['ticket'], 'wait'])
        f.tick(1)
        self.assertEqual(3, f.trail_stage(0, 'elite9'))
        f.tick(TRAIL_STAY[0])
        self.assertEqual(4, f.trail_stage(0, 'elite9'))
        a = f.view(0)['trip']['point']
        self.assertEqual('persian', a['form'])
        self.assertIn('coop', [c for c, _ in a['buttons']])
        self.assertEqual('persian', self.spot('elite9')['form'])
        self.assertFalse(self.spot('elite9')['hidden'])

    def test_elite_victory_captures_once_per_week_and_persists(self):
        from tempfile import TemporaryDirectory
        from test_saves import room, restored
        key = 'elite9'
        with TemporaryDirectory() as folder:
            r = room(folder)
            f = self.f = r.game.field
            for i in (0, 1):
                f.act(i, 'dismiss', None)
            f.seen[0]['trail:'+key] = 4
            a = self.look(key)
            f.act(0, 'resolve', [a['ticket'], 'fight'])
            f.finish_trial(f.fights[0], 'B')
            self.assertFalse(f.elite_captured_this_week(key))
            self.assertIsNotNone(f.nearest(0, key))
            f.close_result(0)
            a = self.look(key)
            f.act(0, 'resolve', [a['ticket'], 'fight'])
            ally = self.look(key, 1)
            elite = f.fights[0]
            f.finish_trial(elite, 'A')
            self.assertTrue(f.elite_captured_this_week(key))
            self.assertEqual(dict(level=elite.foe['level'], boxed=False),
                             f.results[0]['eliteCapture'])
            self.assertEqual('persian', f.books[0][-1]['form'])
            self.assertEqual([10, 10], [bag['balls'] for bag in f.life.bags])
            # The friend could not start one of their own meanwhile, only wait for this battle.
            self.assertEqual('help_friend', ally['id'])
            f.act(1, 'resolve', [ally['ticket'], 'fight'])
            f.begin_trial(1, key, False)
            self.assertIsNone(f.fights[1])
            self.assertEqual([2, 1], list(map(len, f.books)))
            r.save()
            back = restored(r.path).game.field
            for i in (0, 1):
                self.assertIsNone(back.nearest(i, key))
            self.assertEqual(key, back.books[0][-1]['bond'])
            from activities.life import HOUR
            back.life.offset += 6*24*HOUR
            self.assertTrue(back.elite_captured_this_week(key))
            back.life.offset += 24*HOUR
            self.assertFalse(back.elite_captured_this_week(key))
            for i in (0, 1):
                self.assertEqual(0, back.trail_stage(i, key))
                self.assertIsNotNone(back.nearest(i, key))
            back.seen[1]['trail:'+key] = 4
            self.f = back
            a = self.look(key, 1)
            back.act(1, 'resolve', [a['ticket'], 'fight'])
            back.finish_trial(back.fights[1], 'A')
            self.assertEqual([2, 2], list(map(len, back.books)))
            self.assertTrue(back.elite_captured_this_week(key))

    def test_walking_away_spoils_the_wait(self):
        f = self.f
        a = self.follow_to_den('elite9')
        f.act(0, 'resolve', [a['ticket'], 'wait'])
        f.players[0]['pos'][0] += 60
        f.tick(.5)
        self.assertIsNone(f.lurk[0])
        self.assertEqual(3, f.trail_stage(0, 'elite9'))
        self.assertIn('惊动', f.notices[0][1])

    def test_sneaking_halves_the_wait(self):
        f = self.f
        a = self.follow_to_den('elite9')
        f.players[0]['sneak'] = True
        f.act(0, 'resolve', [a['ticket'], 'wait'])
        f.tick(TRAIL_STAY[1]+.1)
        self.assertEqual(4, f.trail_stage(0, 'elite9'))

    def test_old_saves_keep_seen_elites_revealed(self):
        f = self.f
        f.seen[0]['elite9'] = '隐秘足迹'
        self.assertEqual(4, f.trail_stage(0, 'elite9'))
        # Saves from before the shared trail line up on the furthest progress.
        self.assertEqual(4, f.trail_stage(1, 'elite9'))

    def test_friend_at_the_den_still_has_to_wait(self):
        # Review B1: the friend inspecting the shared den must not count as an old-save reveal.
        f = self.f
        self.follow_to_den('elite9')
        f.panel[0] = None
        self.assertEqual([3, 3], [f.trail_stage(i, 'elite9') for i in (0, 1)])
        a = self.look('elite9', 1)
        self.assertEqual(['wait'], [c for c, _ in a['buttons']])
        self.assertEqual([3, 3], [f.trail_stage(i, 'elite9') for i in (0, 1)])
        self.assertEqual(3, f.seen[1]['trail:elite9'])

    def test_split_progress_from_old_saves_lines_up(self):
        f = self.f
        f.seen[0]['trail:elite9'] = 2
        f.seen[1]['trail:elite9'] = 0
        self.assertEqual([2, 2], [f.trail_stage(i, 'elite9') for i in (0, 1)])

    def test_hidden_elite_sends_no_battle_data(self):
        from field.catalog import WORLD
        self.assertNotIn('form', WORLD['spots']['elite9'])
        self.stand('elite9')
        s = self.spot('elite9')
        for k in ('form', 'power', 'ally', 'terrain'):
            self.assertFalse(s.get(k), k)

    def test_no_auto_walk_to_next_mark(self):
        f = self.f
        self.look('elite9')
        f.panel[0] = None
        f.act(0, 'site', 'elite9')
        self.assertFalse(f.walk_to[0])
        self.assertEqual(1, f.trail_stage(0, 'elite9'))

    def test_progress_survives_checkpoint(self):
        f = self.f
        self.look('elite9')
        snap = saves.snapshot(type('R', (), dict(game=type('G', (), dict(field=f))(),
                                                 saved_keys=['k'], tokens=['k']))())
        self.assertEqual(1, snap['data']['seen'][0]['trail:elite9'])


class Lamplight(unittest.TestCase):
    def setUp(self):
        self.f = game()

    def talk(self, hour):
        f = self.f
        f.life.offset = hour*HOUR-f.now
        f.players[0].update(region=9, pos=center(SPOTS['lamplight']['x'], SPOTS['lamplight']['y']))
        f.act(0, 'site', 'lamplight')
        return f.view(0)['trip']['point']

    def test_only_at_dusk(self):
        f = self.f
        f.life.offset = 10*HOUR-f.now
        self.assertIsNone(f.nearest(0, 'lamplight'))
        f.life.offset = 20*HOUR-f.now  # still there after resting until eight in the evening
        self.assertIsNotNone(f.nearest(0, 'lamplight'))

    def test_evidence_unlocks_the_signal(self):
        f = self.f
        a = self.talk(18)
        self.assertEqual([], a['buttons'])
        self.assertNotIn('fight', str(a))
        f.panel[0] = None
        f.finds[0].update({Z('room.lighthouse'), Z('room.photo_studio'), Z('room.wreck_hold')})
        self.assertEqual([], self.talk(18)['buttons'])
        f.panel[0] = None
        f.finds[0].add(Z('room.windmill'))
        self.assertEqual([], self.talk(16)['buttons'])  # the sun is not down yet
        f.panel[0] = None
        a = self.talk(18)
        self.assertEqual(['stay'], [c for c, _ in a['buttons']])
        balls, coins = f.life.bags[0]['balls'], f.life.coins[0]
        f.act(0, 'resolve', [a['ticket'], 'stay'])
        self.assertEqual((balls+3, coins+20), (f.life.bags[0]['balls'], f.life.coins[0]))
        self.assertEqual([], f.view(0)['trip']['point']['buttons'])
        self.assertTrue(next(s for s in f.view(0)['trip']['spots']
                             if s['id'] == 'lamplight')['done'])
        # One promise for both, and the present too.
        self.assertEqual('done', f.seen[1].get('lamplight'))
        self.assertEqual(coins+20, f.life.coins[1])

    def test_solo_reads_both_halves(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        f.players[0].update(region=Z('room.lighthouse'), pos=center(5, 3))
        f.walk_to[0] = (center(5, 3), ('inspect', Z('room.lighthouse')))
        f.arrive(0)
        self.assertIn('签退', f.seen[0]['evidence:room.lighthouse'])
        self.assertIn('白漆', f.seen[0]['evidence:room.lighthouse'])


class DuelDropout(unittest.TestCase):
    def test_online_rival_can_leave_a_paused_duel(self):
        from rooms.room import Room
        from battle.trials import Trial
        r = Room()
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        f = g.field
        open_ = type('C', (), dict(closed=False))()
        r.clients = [open_, open_]
        f.act(0, 'duel', None)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIsInstance(f.fights[0], Trial)
        r.clients = [open_, None]  # the friend is disconnected, the room is paused
        self.assertFalse(r.running())
        r.act(0, dict(action='retreat'))
        self.assertIsNone(f.fights[0])
        self.assertIsNone(f.fights[1])
        self.assertTrue(r.running())


class Sprites(unittest.TestCase):
    def test_every_open_world_form_has_a_wild_sprite(self):
        from transport.resources import sprites
        from creatures.roster import PARTNERS
        from field.catalog import WORLD
        partners = {p['id'] for p in PARTNERS}
        missing = [k for k in WORLD['forms'] if k not in partners
                   and 'wild_'+k+'Idle' not in sprites]
        self.assertEqual([], missing)


if __name__ == '__main__':
    unittest.main()
