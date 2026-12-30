"""Scenes 22 to 26 in Maple Town: who hears what when, with a friend who is far away, asleep, busy or offline."""
import json
import tempfile
import unittest
from pathlib import Path

from i18n.catalog import translate
from rooms import saves
from rooms.room import Room
from stories import maple_story as ms, maple_town as mt
from test_maple_town import Town
from world import town_train as tt
from world.places import SPOTS
from world.regions import GATES, cell, center

ROOF_AT = (6, 4)


class Story(Town):
    def setUp(self):
        super().setUp()
        self.f.flags[ms.HIS_PHOTO] = '1'
        for i in (0, 1):
            if mt.TOWN not in self.f.visited[i]:
                self.f.visited[i].append(mt.TOWN)

    def words(self, i):
        point = self.f.actions(i)
        return ''.join(str(row['speaker'])+str(row['text']) for row in point['dialogue'])

    def close(self, *seats):
        for i in seats:
            self.f.act(i, 'dismiss', None)
        self.f.tick(1/30)

    def heard(self, *keys, seats=(0, 1)):
        for i in seats:
            for key in keys:
                self.f.note_read(i, key)

    def awake_both(self):
        self.f.pressed_at = [self.f.now]*2

    def put(self, i, z, x, y):
        self.f.players[i].update(region=z, pos=center(x, y), moving=False)
        self.f.stop(i)


class JournalBefore(Story):
    def test_the_freight_train_comes_after_the_station_master(self):
        """On North Wind Mountain the journal spoke of a train nobody had mentioned yet, and of waiting for it."""
        f = self.f
        for been in (False, True):
            with self.subTest(been=been):
                if not been:
                    f.visited[0].remove(mt.TOWN)
                hint = f.maple_goal_location(0, 'maple')
                self.assertNotIn('货车', str(hint['next']))
                self.assertIn('往北走的人', str(hint['next']))
                self.assertEqual('枫桥镇' if not been else SPOTS[ms.MASTER]['name'], str(hint['name']))
                f.visited[0].append(mt.TOWN)
        self.heard(ms.LOST)
        self.assertIn('货车', str(f.maple_goal_location(0, 'maple')['next']))


class FarTrain(Story):
    def test_the_words_on_arrival_name_the_train(self):
        """Off the long-distance train it said that they had come to a signpost, as from a stone."""
        f = self.f
        s, z = SPOTS['long_train'], next(z for z in range(1, 6) if z != mt.TOWN)
        for i in (0, 1):
            self.put(i, mt.TOWN, s['x'], s['y'])
        f.warp_go(0, z)
        self.assertEqual(z, f.players[0]['region'])
        self.assertIn('坐远途列车来到了', str(f.notices[0][1]))
        self.assertIn('想回去，就找旁边的石碑', str(f.notices[0][1]))  # nobody found the way back in Tide town
        f.warp_go(0, mt.TOWN)
        self.assertNotIn('列车', str(f.notices[0][1]))


class Together(Story):
    def test_the_station_master_tells_both_and_only_once(self):
        f = self.f
        self.go(1, ms.MASTER)
        self.f.tick(1/30)
        for i in (0, 1):
            self.assertEqual(ms.LOST, f.panel[i][0])
            self.assertIn('货车不载客', self.words(i))
        self.close(1, 0)
        self.assertTrue(all(f.has_read(i, ms.LOST) for i in (0, 1)))
        self.go(0, ms.MASTER)
        self.assertNotEqual(ms.LOST, (f.panel[0] or [''])[0])
        self.assertIn(ms.MASTER, f.town_bubbles)

    def test_nobody_stands_on_the_rails_while_he_tells(self):
        f = self.f
        for places in (((34, 17), (36, 17)), ((36, 16), (35, 16)), ((35, 16), (35, 19))):
            f.read = [{}, {}]
            for i, (x, y) in enumerate(places):
                self.put(i, mt.TOWN, x, y)
                f.seen[i].pop('once:'+ms.LOST, None)
            self.awake_both()
            self.f.act(0, 'site', ms.MASTER)
            self.until(lambda: f.panel[0], 8)
            self.run_for(4)
            self.assertEqual({(34, 15), (36, 15)}, {tuple(cell(p['pos'])) for p in f.players}, places)
            self.close(0, 1)
            self.run_for(1.2)  # a talk of its own each time: how often somebody is sent aside is counted per talk

    def test_without_the_photo_he_only_has_his_stamps(self):
        del self.f.flags[ms.HIS_PHOTO]
        self.go(0, ms.MASTER)
        self.assertIsNone(self.f.panel[0])
        self.assertTrue(self.f.town_flag('maple_card', 0))
        self.assertEqual('maple', self.f.goal(0)['id'])

    def test_a_friend_far_away_hears_it_later_and_says_nothing(self):
        f = self.f
        self.put(1, mt.WOOD, 32, 24)
        self.go(0, ms.MASTER)
        self.assertEqual(ms.LOST, f.panel[0][0])
        self.assertNotIn('乙', self.words(0))
        self.close(0)
        self.assertFalse(f.has_read(1, ms.LOST))
        self.assertEqual(ms.MASTER, f.goal(1)['id'])

    def test_goals_follow_the_story(self):
        f = self.f
        self.assertEqual(ms.MASTER, f.goal(0)['id'])
        self.heard(ms.LOST)
        self.assertEqual('maple', f.goal(0)['id'])
        for i in (0, 1):
            f.seen[i]['maple'] = '胜利'
        self.assertEqual('sprout_lift', f.goal(0)['id'])
        self.put(0, mt.LAB, 5, 8)
        self.assertEqual('sprout_lift_3', f.goal(0)['id'])
        self.put(0, ms.ROOF, *ROOF_AT)
        self.assertEqual(ms.VIEW, f.goal(0)['id'])
        self.heard(ms.RAILS)
        f.town_set('maple_tour', 0)
        self.put(0, mt.LOBBY, 5, 8)
        self.assertEqual(('interact', 0), f.goal_way(0), 'through the door, where the lady asks')

    def test_the_rails_are_seen_once_and_not_before_the_trail_was_lost(self):
        f = self.f
        for i in (0, 1):
            self.put(i, ms.ROOF, ROOF_AT[0]+i, ROOF_AT[1])
        self.run_for(1)
        self.assertEqual([None, None], f.panel)
        self.heard(ms.LOST)
        self.awake_both()
        self.run_for(1)
        self.assertEqual([ms.RAILS]*2, [p and p[0] for p in f.panel])
        self.run_for(3)
        self.assertEqual([(6, 3), (9, 3)], [tuple(cell(p['pos'])) for p in f.players], 'at the railing')
        self.assertEqual([4, 4], [p['face'] for p in f.players])
        self.close(0, 1)
        self.run_for(1)
        self.assertEqual([None, None], f.panel)

    def test_the_roof_comes_back_after_a_restart_in_the_middle(self):
        f = self.f
        self.heard(ms.LOST)
        for i in (0, 1):
            self.put(i, ms.ROOF, ROOF_AT[0]+i, ROOF_AT[1])
        self.awake_both()
        self.run_for(1)
        with tempfile.TemporaryDirectory() as folder:
            room, again = Room(), Room()
            room.game, room.path = self.game, Path(folder)/'room'
            again.path = room.path
            room.tokens = ['one', 'two']
            saves.checkpoint(room)
            self.assertTrue(saves.restore(again, 'one'))
        again = again.game
        again.field.offline = [False, False]
        again.field.pressed_at = [again.field.now]*2
        for _ in range(60):
            again.field.tick(1/30)
        self.assertEqual([ms.RAILS]*2, [p and p[0] for p in again.field.panel])

    def test_the_twins_point_to_the_tower_or_to_the_station(self):
        f = self.f
        for i in (0, 1):
            f.seen[i]['maple'] = '胜利'
            self.put(i, ms.GYM, 11+i*2, 7)
        self.awake_both()
        self.run_for(1)
        self.assertEqual([None, None], f.panel, 'the twins are not in the room yet')
        for state in ('lost', 'idle'):
            f.gym_rooms[ms.GYM].act_out(state, '')
            self.run_for(1)
            self.assertEqual([None, None], f.panel, 'the badge has its moment')
        self.run_for(1)
        self.close(0, 1)
        f.read = [{}, {}]
        for i in (0, 1):
            f.seen[i].pop('once:'+ms.ASKED, None)
        for i in (0, 1):
            self.put(i, ms.GYM, 11+i*2, 16)
        self.run_for(1)
        self.assertEqual([None, None], f.panel, 'too far away to see who speaks')
        for i in (0, 1):
            self.put(i, ms.GYM, 11+i*2, 7)
        self.run_for(1)
        self.assertIn('站长', self.words(0))
        self.close(0, 1)
        self.run_for(1)
        self.assertEqual([None, None], f.panel)
        self.heard(ms.LOST)
        self.run_for(1)
        self.assertIn('屋顶谁都能上', self.words(1))
        self.close(0, 1)
        self.run_for(1)
        self.assertEqual([None, None], f.panel)


class Wristband(Story):
    """Scene 26: each answers for themselves."""

    def setUp(self):
        super().setUp()
        for i in (0, 1):
            self.f.town_set('maple_tour', i)
            self.put(i, mt.LOBBY, 5+i, 11)
        self.awake_both()

    def leave(self, i):
        self.f.cross(i, GATES[mt.LOBBY][0])

    def answer(self, i, cmd):
        self.f.act(i, 'resolve', [self.f.actions(i)['ticket'], cmd])

    def bands(self):
        return [self.f.flags.get(mt.band_flag(i)) for i in (0, 1)]

    def zones(self):
        return [p['region'] for p in self.f.players]

    def test_different_answers_in_both_orders(self):
        for first, second in ((0, 1), (1, 0)):
            with self.subTest(first=first):
                self.setUp()
                f = self.f
                self.leave(first)
                self.assertEqual([ms.BAND]*2, [p and p[0] for p in f.panel])
                self.answer(first, 'yes')
                self.assertIsNone(self.bands()[second])
                self.assertEqual([mt.LOBBY]*2, self.zones())
                self.leave(first)
                self.assertEqual(mt.LOBBY, f.players[first]['region'], 'waits for the friend')
                self.answer(second, 'no')
                self.assertEqual({first: 'yes', second: 'no'}, dict(enumerate(self.bands())))
                self.assertEqual([mt.LOBBY]*2, self.zones(), 'first they hear what she says')
                self.run_for(ms.GOODBYE+.2)
                self.assertEqual([mt.TOWN]*2, self.zones())
                self.put(first, mt.LOBBY, 5, 11)
                self.leave(first)
                self.assertEqual(mt.TOWN, f.players[first]['region'], 'never asked twice')

    def test_the_wristband_is_given_once(self):
        f = self.f
        self.leave(0)
        pages = [f.actions(i)['ticket'] for i in (0, 1)]
        for _ in range(3):  # both at once, and again
            for i in (0, 1):
                f.act(i, 'resolve', [pages[i], 'yes'])
        self.assertEqual(['yes', 'yes'], self.bands())
        for i in (0, 1):  # a late other answer changes nothing
            f.act(i, 'resolve', [pages[i], 'no'])
        self.assertEqual(['yes', 'yes'], self.bands())
        flags = json.loads(json.dumps(f.flags))
        self.setUp()
        self.f.flags.update(flags)
        for i in (0, 1):
            self.assertFalse(self.f.band_due(i))
        self.leave(0)
        self.assertEqual(mt.TOWN, self.f.players[0]['region'])
        self.assertEqual([None, None], self.f.panel)

    def test_a_walk_to_the_goal_waits_for_what_the_lady_says(self):
        for answer in ('no', 'yes'):
            with self.subTest(answer):
                self.setUp()
                f = self.f
                f.players[1].update(region=mt.TOWN)
                f.town_set('maple_band', 1, 'no')
                f.act(0, 'goal', None)
                self.assertTrue(f.on_way[0])
                self.run_for(4)
                self.assertEqual(ms.BAND, f.panel[0][0], 'she asks before the door')
                self.answer(0, answer)
                self.assertTrue(str(f.town_bubbles['sprout_desk'][1]))
                there = list(f.players[0]['pos'])
                for _ in range(24):
                    self.run_for(.1)
                    self.assertEqual((mt.LOBBY, there), (f.players[0]['region'], f.players[0]['pos']), 'still listening')
                self.run_for(2)
                self.assertEqual(mt.TOWN, f.players[0]['region'])

    def test_both_stop_inside_on_either_side_of_the_lady(self):
        for places in (((5, 12), (6, 11)), ((6, 11), (5, 12)), ((4, 12), (5, 12))):
            with self.subTest(places):
                self.setUp()
                f = self.f
                for i, (x, y) in enumerate(places):
                    self.put(i, mt.LOBBY, x, y)
                self.leave(0)
                self.run_for(3)
                left, right = sorted((p['pos'] for p in f.players), key=lambda q: q[0])
                self.assertLess(left[0]+11, ms.INSIDE.beside[0]+4)
                self.assertGreater(right[0]-11, ms.INSIDE.beside[2]-4)
                self.assertTrue(all(q[1] < center(5, 12)[1]-6 for q in (left, right)), 'off the doormat')
                self.assertEqual([ms.BAND]*2, [p and p[0] for p in f.panel])

    def test_an_answer_never_changes_an_earlier_one(self):
        self.f.town_set('maple_band', 1, 'yes')
        self.leave(0)
        self.assertIsNone(self.f.panel[1])
        self.answer(0, 'no')
        self.assertEqual(['no', 'yes'], self.bands())

    def test_a_friend_asleep_offline_or_upstairs_is_not_answered_for(self):
        for away in ('asleep', 'offline', 'upstairs'):
            with self.subTest(away):
                self.setUp()
                f = self.f
                f.offline[1] = away == 'offline'
                if away == 'asleep':
                    f.pressed_at[1] = f.now-500
                if away == 'upstairs':
                    self.put(1, mt.CANTEEN, 5, 9)
                self.leave(0)
                self.answer(0, 'yes')
                self.assertEqual(['yes', None], self.bands())
                self.run_for(ms.GOODBYE+.2)
                self.assertEqual(mt.TOWN, f.players[0]['region'])
                self.assertIsNone(f.panel[1])

    def test_nobody_waits_longer_than_a_minute(self):
        f = self.f
        self.leave(0)
        self.answer(0, 'yes')
        for _ in range(62*30):
            f.pressed_at[1] = f.now
            f.tick(1/30)
        self.leave(0)
        self.run_for(1)
        self.assertEqual(mt.TOWN, f.players[0]['region'])
        self.assertIsNone(self.bands()[1])

    def test_her_last_words_are_seen_before_the_door(self):
        f = self.f
        f.solo = True
        self.put(1, mt.LOBBY, 7, 10)
        self.leave(0)
        self.answer(0, 'yes')
        self.assertIsNone(f.panel[0])
        self.run_for(ms.GOODBYE-.5)
        self.assertEqual(mt.LOBBY, f.players[0]['region'])
        self.assertIn('戴上真好看', str(f.town_bubbles[ms.DESK]))
        self.assertIsNone(f.town_offer[1], 'she stands with them until then')
        self.run_for(1)
        self.assertEqual(mt.TOWN, f.players[0]['region'])

    def test_whoever_walks_back_in_is_not_pulled_out(self):
        self.f.offline[1] = True
        self.leave(0)
        self.answer(0, 'yes')
        self.put(0, mt.LOBBY, 9, 8)
        self.run_for(ms.GOODBYE+1)
        self.assertEqual(mt.LOBBY, self.f.players[0]['region'])
        self.assertEqual([None, None], self.f.town_parting)

    def test_closing_asks_again_on_the_next_visit(self):
        f = self.f
        self.leave(0)
        f.act(0, 'dismiss', None)
        f.act(1, 'dismiss', None)
        self.assertEqual([mt.TOWN]*2, self.zones())
        self.assertEqual([None, None], self.bands())
        self.run_for(.1)
        self.put(0, mt.LOBBY, 5, 11)
        self.leave(0)
        self.assertEqual(ms.BAND, f.panel[0][0])


    def test_go_now_leads_to_her_and_then_out(self):
        for solo in (False, True):
            for start in ((8, 8), (5, 4), (11, 10), (10, 8)):
                with self.subTest(solo=solo, start=start):
                    self.setUp()
                    f = self.f
                    f.solo = solo
                    self.heard(ms.LOST, ms.RAILS)
                    for i in (0, 1):
                        f.seen[i]['maple'] = '胜利'
                        self.put(i, mt.LOBBY, start[0]+i, start[1])
                    f.act(0, 'goal', None)
                    self.until(lambda: f.panel[0], 12)
                    self.assertEqual(ms.BAND, f.panel[0][0])
                    self.run_for(3)
                    self.assertEqual(ms.BAND, f.panel[0][0], 'the page stays')
                    self.assertTrue(f.clear_view(mt.LOBBY), 'partners keep out of her way')
                    self.answer(0, 'yes')
                    if not solo:
                        self.answer(1, 'no')
                    self.run_for(ms.GOODBYE+.2)
                    self.assertEqual(mt.TOWN, f.players[0]['region'])


class Pages(Story):
    """Every page of the town stays readable while the world goes on without it."""

    def built(self, *label):
        for i in (0, 1):
            with self.subTest(label, seat=i):
                self.sent(i)

    def sent(self, i):
        room = Room()
        room.game = self.game
        for language in ('zh', 'en'):
            translate(room.game.view(i), language)

    def test_whatever_happens_while_a_page_is_open(self):
        f = self.f
        happens = {
            'nothing': lambda: None,
            'read already': lambda: self.heard(*ms.TALKS),
            'badge': lambda: [f.seen[i].update(maple='胜利') for i in (0, 1)],
            'twins away': lambda: f.gym_rooms.pop(ms.GYM, None),
            'band answered': lambda: [f.town_set('maple_band', i, 'no') for i in (0, 1)],
            'friend offline': lambda: f.offline.__setitem__(1, True),
            'friend elsewhere': lambda: self.put(1, mt.WOOD, 32, 24),
            'both elsewhere': lambda: [self.put(i, mt.WOOD, 32+i, 24) for i in (0, 1)],
            'photo unknown': lambda: f.flags.pop(ms.HIS_PHOTO, None)}
        pages = [(key, f_zone) for key, f_zone in ((ms.LOST, mt.TOWN), (ms.ASKED, ms.GYM), (ms.HINT, ms.GYM), (ms.RAILS, ms.ROOF), (ms.BAND, mt.LOBBY))]
        pages += [(key, SPOTS[key]['z']) for key in sorted(mt.TOWN_SPOTS) if key in SPOTS]
        for key, z in pages:
            for name, happen in happens.items():
                if key in mt.TOWN_SPOTS and key != ms.BAND and name not in ('both elsewhere', 'badge'):
                    continue
                self.setUp()
                f = self.f
                x, y = GATES[z][0]['x'], GATES[z][0]['y']
                spot = SPOTS.get(key)
                for i in (0, 1):
                    self.put(i, z, *((spot['x'], spot['y']+1) if spot else (x, y-2)))
                    f.ticket += 1
                    f.panel[i] = (key, f.ticket)
                self.built(key, name, 'open')
                happen()
                self.built(key, name, 'at once')
                for _ in range(6):
                    f.tick(.1)
                self.built(key, name, 'later')


class Ride(Story):
    def board(self, *seats):
        for i in seats:
            self.f.town_ride[i] = dict(car=2, since=self.f.now)

    def ride(self, seconds):
        said = [self.f.town_bubbles.get('grandpa')]
        for _ in range(round(seconds*30)):
            self.f.tick(1/30)
            q = self.f.town_bubbles.get('grandpa')
            if q not in said:
                said.append(q)
        return [text for _, text in said[1:]]

    def test_he_tells_and_names_the_tower_last(self):
        f = self.f
        self.board(0, 1)
        f.town_act(0, 'town', ['y'])
        f.town_act(1, 'town', ['y'])
        said = self.ride(12)
        self.assertEqual('两边有什么？', f.speech[1][0])
        said += self.ride(4)
        self.assertEqual([row[2] for row in ms.WAKING if row[1] == 'grandpa'], said)
        self.assertIn('maple_grandpa', f.flags)
        f.pressed_at = [f.now]*2
        said = self.ride(tt.LAP*2)
        self.assertEqual(4, len(said))
        self.assertIn('那栋楼', said[-1])
        self.assertIn(ms.LAPPED, f.flags)
        self.assertEqual([], self.ride(tt.LAP))

    def test_getting_off_keeps_what_was_seen(self):
        f = self.f
        f.flags.update({ms.HEARD: '1', 'maple_saw:wheel': '1'})
        self.board(0)
        said = self.ride(tt.LAP*2)
        self.assertEqual(3, len(said))

    def test_alone_nobody_else_speaks(self):
        f = self.f
        f.offline[1] = True
        self.board(0)
        f.town_act(0, 'town', ['y'])
        self.ride(13)
        self.assertEqual('两边有什么？', f.speech[0][0])


class Solo(Story):
    solo = True

    def test_the_whole_way(self):
        f = self.f
        self.go(0, ms.MASTER)
        self.assertIn('乙', self.words(0))
        self.close(0)
        f.seen[0]['maple'] = '胜利'
        f.town_set('maple_tour', 0)
        for i in (0, 1):
            self.put(i, ms.ROOF, ROOF_AT[0]+i, ROOF_AT[1])
        self.run_for(1)
        self.assertEqual(ms.RAILS, f.panel[0][0])
        self.close(0)
        for i in (0, 1):
            self.put(i, mt.LOBBY, 5+i, 11)
        f.cross(0, GATES[mt.LOBBY][0])
        f.act(0, 'resolve', [f.actions(0)['ticket'], 'no'])
        self.assertEqual(['no', 'no'], [f.flags.get(mt.band_flag(i)) for i in (0, 1)])
        self.run_for(ms.GOODBYE+.2)
        self.assertEqual([mt.TOWN]*2, [p['region'] for p in f.players])


del Town, Story  # only their children are run here


if __name__ == '__main__':
    unittest.main()
