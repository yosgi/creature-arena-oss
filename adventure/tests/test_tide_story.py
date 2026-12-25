import unittest
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory

from reading import answer
from rooms import saves
from rooms.room import Room
from rooms.session import Adventure
from world.places import SPOTS
from world.regions import GATES, OUTDOORS, ROOMS, TOWN, Z, center, clear, counter_cell, route


class TideStoryTest(unittest.TestCase):
    def setup_game(self, solo=False):
        g = Adventure()
        g.players[0]['name'] = '甲'
        g.players[1]['name'] = '乙'
        g.solo = solo
        g.open_picker()
        g.choose(0, [0])
        if not solo:
            g.choose(1, [1])
        self.game = g
        self.f = g.field
        for i in ([0] if solo else [0, 1]):
            self.resolve(i, 'continue')
        return self.f

    def look(self, i, key):
        if key == 'tide_quest':
            f = self.f
            z, x, y = f.life.post(4)
            f.players[i].update(region=z, pos=center(x, y))
            f.life.speak(f, i, 4, False)
            return f.actions(i)
        s = SPOTS[key]
        self.f.players[i].update(region=s['z'], pos=center(s['x'], s['y']))
        self.f.act(i, 'site', key)
        return self.f.actions(i)

    def resolve(self, i, cmd):
        f = self.f
        panel = f.actions(i)
        self.assertIn(cmd, [k for k, _ in panel['buttons']])
        answer(f, i, cmd)

    def accept(self, i):
        self.look(i, 'tide_quest')
        self.resolve(i, 'accept')

    def buy(self, i):
        self.f.players[i].update(region=Z('room.bakery'), pos=center(*counter_cell(Z('room.bakery'))))
        self.f.life.speak(self.f, i, 3, True)
        for _ in range(3):
            panel = self.f.life.talk[i]
            row = next(n for n, r in enumerate(panel['offers']) if r[:3] == ['bread', 1, 9])
            self.f.act(i, 'buy', [panel['id'], row])
        self.f.act(i, 'bye', None)

    def meet_and_reveal(self, i=0):
        self.look(i, 'lamplight')
        self.resolve(i, 'meet_dragon')
        self.f.seen[i]['tide'] = '胜利'
        self.look(i, 'tide_rematch')
        self.resolve(i, 'ask_dragon')
        self.resolve(i, 'continue')

    def test_one_choice_for_both_and_actual_shop_consumption(self):
        f = self.setup_game()
        self.accept(0)
        self.assertTrue(f.tide_story['accepted'])
        for i in (0, 1):
            self.assertEqual(f.life.coins[i], 60)
            self.buy(i)
            self.assertEqual(f.life.coins[i], 33)
            self.assertEqual(f.life.bags[i]['bread'], 3)
        for i in (0, 1):
            self.look(i, 'tide_quest')
            self.assertNotIn('accept', [k for k, _ in f.actions(i)['buttons']])
        self.assertEqual(f.life.coins, [33, 33])
        self.meet_and_reveal()
        self.assertTrue(f.tide_story['heard'])
        self.look(1, 'lamplight')
        self.resolve(1, 'give_bread')
        self.assertEqual([bag['bread'] for bag in f.life.bags], [3, 0])
        self.assertEqual(f.tide_story['choice'], ['give', 'give'])
        # Neither is asked again, and both have the raincoat.
        for i in (0, 1):
            self.assertEqual(f.life.wardrobe[i].count('fisher'), 1)
            panel = self.look(i, 'lamplight')
            self.assertIn('已经肯吃东西', panel['text'])
            self.assertNotIn('give_bread', [k for k, _ in panel['buttons']])
            self.assertIsNone(f.tide_goal(i))

    def test_bread_from_two_bags_adds_up(self):
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True)
        f.life.bags[0]['bread'], f.life.bags[1]['bread'] = 1, 1
        self.assertNotIn('give_bread', [k for k, _ in self.look(0, 'lamplight')['buttons']])
        self.assertEqual('tide_bakery', f.tide_goal(1))
        f.life.bags[1]['bread'] = 2
        self.assertIn('3 / 3', self.look(0, 'lamplight')['text'])
        self.assertEqual(['lamplight', 'lamplight'], [f.tide_goal(i) for i in (0, 1)])
        # The friend stands beside it with the same talk open and sees Ampharos eat.
        f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
        f.tide_open(1, 'lamplight')
        self.resolve(0, 'give_bread')
        self.assertEqual([0, 0], [bag['bread'] for bag in f.life.bags])
        self.assertEqual(['tide_outcome']*2, [p[0] for p in f.panel])

    def test_old_save_with_one_sided_choice_is_joined(self):
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True, choice=['give', None])
        f.life.wardrobe[0].append('fisher')
        g = self.save_and_restore()
        self.assertEqual(['give', 'give'], g.tide_story['choice'])
        self.assertEqual([1, 1], [g.life.wardrobe[i].count('fisher') for i in (0, 1)])

    def test_solo_no_duplicate_and_insufficient_stock(self):
        f = self.setup_game(solo=True)
        self.accept(0)
        self.meet_and_reveal()
        self.look(0, 'lamplight')
        self.assertNotIn('give_bread', [k for k, _ in f.actions(0)['buttons']])
        f.life.bags[0]['bread'] = 3
        panel = self.look(0, 'lamplight')
        f.act(0, 'resolve', [panel['ticket'], 'give_bread'])
        f.act(0, 'resolve', [panel['ticket'], 'give_bread'])
        self.assertEqual(f.life.bags[0]['bread'], 0)
        self.assertEqual(f.life.wardrobe[0].count('fisher'), 1)
        self.assertEqual(f.life.coins[1], 30)
        saved = deepcopy(f.tide_state())
        f.load_tide_story(saved)
        self.assertEqual(f.tide_state(), saved)
        self.assertNotIn('give_bread', [k for k, _ in self.look(0, 'lamplight')['buttons']])

    def test_gym_victory_unlocks_shared_reveal_and_real_save_restore(self):
        f = self.setup_game()
        self.accept(0)
        self.buy(0)
        self.look(0, 'lamplight')
        self.resolve(0, 'meet_dragon')
        f.begin_trial(0, 'tide', False)
        f.finish_trial(f.fights[0], 'A')
        self.assertTrue(f.tide_story['heard'])
        self.assertTrue(f.results[0]['tideStory'])
        f.close_result(0)
        self.assertEqual(f.actions(0)['id'], 'tide_reveal')
        self.resolve(0, 'continue')
        self.look(0, 'lamplight')
        self.resolve(0, 'give_bread')
        with TemporaryDirectory() as folder:
            room = Room()
            room.game = self.game
            room.tokens = ['owner', 'guest']
            room.path = Path(folder)/'game.gz'
            saves.checkpoint(room)
            restored = Room()
            restored.path = room.path
            self.assertTrue(saves.restore(restored, 'owner'))
            saved = restored.game.field
            self.assertEqual(saved.tide_story['choice'], ['give', 'give'])
            self.assertTrue(saved.tide_story['heard'])
            self.assertEqual(saved.life.bags[0]['bread'], 0)
            self.assertEqual(saved.life.wardrobe[0].count('fisher'), 1)
            spot = next(s for s in saved.trip_view(0)['spots'] if s['id'] == 'lamplight')
            self.assertTrue(spot['fed'])

    def test_team_can_give_or_keep(self):
        for choice in ('give', 'keep'):
            with self.subTest(choice=choice):
                f = self.setup_game()
                self.accept(1)
                self.buy(0)
                self.meet_and_reveal()
                self.look(0, 'lamplight')
                self.resolve(0, choice+'_bread')
                self.assertEqual(f.life.bags[0]['bread'], 0 if choice == 'give' else 3)
                for i in (0, 1):
                    self.assertEqual('fisher' in f.life.wardrobe[i], choice == 'give')
                self.assertEqual(f.tide_story['choice'], [choice]*2)
                self.assertEqual(next(s for s in f.trip_view(1)['spots']
                                      if s['id'] == 'lamplight')['fed'], choice == 'give')

    # ---- the photo below the lighthouse (dragon_photo.py) ----
    def to_outcome(self, i=0, solo=False, give=True):
        f = self.setup_game(solo)
        f.tide_story.update(accepted=True, met=True, heard=True)
        f.life.bags[i]['bread'] = 3
        self.look(i, 'lamplight')
        self.resolve(i, 'give_bread' if give else 'keep_bread')
        return f

    def save_and_restore(self, edit=None):
        with TemporaryDirectory() as folder:
            room = Room()
            room.game = self.game
            room.tokens = ['owner', 'guest']
            room.path = Path(folder)/'game.gz'
            saves.checkpoint(room)
            if edit:
                import gzip, json
                v = json.loads(gzip.decompress(room.path.read_bytes()))
                edit(v)
                room.path.write_bytes(gzip.compress(json.dumps(v).encode()))
            back = Room()
            back.path = room.path
            self.assertTrue(saves.restore(back, 'owner'))
            return back.game.field

    def test_photo_follows_both_choices_and_freezes_the_looks(self):
        for give in (True, False):
            for solo in (True, False):
                with self.subTest(give=give, solo=solo):
                    f = self.to_outcome(give=give, solo=solo)
                    f.players[0]['outfit'] = 'fisher'
                    # the picture is taken and commented even without the other one
                    f.players[1]['region'] = Z('ranch')
                    self.resolve(0, 'continue')
                    lead = f.actions(0)
                    self.assertEqual('dragon_photo', lead['id'])
                    self.assertEqual(give, '它肯吃东西了' in lead['text'])
                    self.assertIn('乙', {r['speaker'] for r in lead['dialogue']})
                    self.assertIsNone(f.trip_view(0)['dragonPhoto'])
                    f.want_save = False
                    self.resolve(0, 'shoot')
                    self.assertTrue(f.want_save)
                    self.assertEqual(('dragon_print', 'new'),
                                     (f.actions(0)['id'], f.actions(0)['photo']))
                    self.assertIn('tide_photo', f.flags)
                    shot = deepcopy(f.dragon_photo())
                    self.assertEqual(('fisher', give), (shot['looks'][0]['outfit'], shot['fed']))
                    f.players[0].update(outfit='baker', accessories={'hat': 'x'})
                    self.assertEqual(shot, f.trip_view(1)['dragonPhoto'])
                    self.resolve(0, 'continue')
                    self.assertIsNone(f.panel[0])
                    self.assertEqual(int(give), f.life.wardrobe[0].count('fisher'))

    def test_photo_is_taken_once_and_shared_with_a_nearby_friend(self):
        f = self.to_outcome()
        f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
        self.resolve(0, 'continue')
        f.tide_open(1, 'dragon_photo')
        late = f.actions(1)
        self.resolve(0, 'shoot')
        self.assertEqual(['dragon_print']*2, [p[0] for p in f.panel])
        shot = f.dragon_photo()
        f.act(1, 'resolve', [late['ticket'], 'shoot'])  # the late press does not count
        self.assertIs(shot, f.dragon_photo())
        for i in (0, 1):
            self.assertEqual(1, sum('拍了一张合照' in line for line in f.log[i]))
        # No second picture, and no second round of bread.
        f.panel = [None, None]
        self.assertEqual(['pet'], [k for k, _ in self.look(1, 'lamplight')['buttons']])

    def test_photo_does_not_interrupt_a_busy_or_distant_friend(self):
        for setup in (lambda f: f.players[1].update(region=Z('ranch')),
                      lambda f: f.tide_open(1, 'tide_departure')):
            f = self.to_outcome()
            f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
            setup(f)
            before = f.panel[1]
            self.resolve(0, 'continue')
            self.resolve(0, 'shoot')
            self.assertEqual(before, f.panel[1])
            self.assertIn('合照', f.notices[1][1])

    def test_skipping_the_photo_blocks_nothing_and_it_waits_by_the_lighthouse(self):
        f = self.to_outcome(solo=True)
        f.act(0, 'dismiss', None)
        self.assertIsNone(f.panel[0])
        self.assertNotIn('tide_photo', f.flags)
        self.assertNotEqual('lamplight', (f.goal(0) or {}).get('id'))
        self.look(0, 'lamplight')
        self.resolve(0, 'photo')
        self.resolve(0, 'shoot')
        self.assertIn('tide_photo', f.flags)
        # Pressed after walking away: no picture.
        g = self.to_outcome(solo=True)
        self.resolve(0, 'continue')
        g.players[0]['region'] = Z('ranch')
        self.resolve(0, 'shoot')
        self.assertNotIn('tide_photo', g.flags)

    def test_old_and_damaged_saves_can_still_take_the_photo(self):
        f = self.to_outcome(solo=True)
        self.resolve(0, 'continue')
        self.resolve(0, 'shoot')
        shot = deepcopy(f.dragon_photo())
        back = self.save_and_restore()
        self.assertEqual(shot, back.dragon_photo())
        self.assertIn('tide_photo', back.flags)
        def old(v):
            v['tideStory'].pop('photo')
            v['data']['flags'].pop('tide_photo')
        def flag_only(v):
            v['tideStory']['photo'] = dict(looks=[{'look': 99}, None])
        def photo_only(v):
            v['data']['flags'].pop('tide_photo')
        for edit in (old, flag_only, photo_only):
            with self.subTest(edit=edit.__name__):
                self.f = f = self.save_and_restore(edit)
                self.assertIsNone(f.dragon_photo())
                self.assertNotIn('tide_photo', f.flags)
                self.look(0, 'lamplight')
                self.resolve(0, 'photo')
                self.resolve(0, 'shoot')
                self.assertIsNotNone(f.dragon_photo())

    def test_old_photo_gains_its_meaning_after_the_new_one(self):
        f = self.to_outcome(solo=True)
        f.panel[0] = None
        before = self.look(0, 'old_photo')
        self.assertEqual('old', before['photo'])
        self.assertNotIn('主人', before['text'])
        self.assertNotIn('它在等的人', before['text'])
        self.look(0, 'lamplight')
        self.resolve(0, 'photo')
        self.resolve(0, 'shoot')
        after = self.look(0, 'old_photo')
        self.assertIn('它在等的人', after['text'])
        self.assertNotIn('白川', before['text']+after['text'])
        self.resolve(0, 'continue')
        self.assertTrue(next(s for s in f.trip_view(0)['spots'] if s['id'] == 'old_photo')['done'])

    def test_dragon_greets_friends_differently_along_the_journey(self):
        f = self.to_outcome(solo=True)
        self.resolve(0, 'continue')
        self.resolve(0, 'shoot')
        said = [self.look(0, 'lamplight')['text']]
        for key in ('ranch_fraud', 'lake_net'):
            f.flags[key] = 'x'
            said.append(self.look(0, 'lamplight')['text'])
        f.seen[0]['maple'] = '胜利'
        said.append(self.look(0, 'lamplight')['text'])
        self.assertEqual(4, len(set(said)))
        self.assertTrue(all('尾巴' in line for line in said))
        self.assertTrue(next(s for s in f.trip_view(0)['spots'] if s['id'] == 'lamplight')['photo'])

    # ---- Ampharos's greeting and petting ----
    def walk(self, i, away=0, region=TOWN):
        from world.places import SPOTS
        s = SPOTS['lamplight']
        x, y = center(s['x'], s['y'])
        self.game.field.players[i].update(region=region, pos=[x+away, y])

    def moment(self, dt=.1):
        f = self.game.field
        f.now += dt
        f.tick_dragon()
        return (f.dragon_moment() or {}).get('kind')

    def test_dragon_ignores_everyone_until_they_have_kept_it_company(self):
        f = self.setup_game(solo=True)
        f.panel = [None, None]
        self.walk(0)
        self.assertIsNone(self.moment())
        self.assertNotIn('pet', [k for k, _ in self.look(0, 'lamplight')['buttons']])

    def test_dragon_greets_once_and_does_not_nag(self):
        f = self.to_outcome(solo=True)
        self.walk(0)
        self.assertIsNone(self.moment())  # watching a scene
        f.panel[0] = None
        self.assertEqual('greet', self.moment())
        self.assertEqual(
            'greet', f.trip_view(0)['spots'][
                [s['id'] for s in f.trip_view(0)['spots']].index('lamplight')]['act']['kind'])
        # it stops when done and does not repeat while you stand there
        self.assertIsNone(self.moment(3))
        self.assertIsNone(self.moment(90))
        self.walk(0, 400)
        self.moment()
        self.walk(0)
        self.assertEqual('greet', self.moment())
        self.walk(0, 400)
        self.moment(3)
        self.walk(0)
        self.assertIsNone(self.moment())  # just greeted, so no repetition on turning back at once
        self.walk(0, 400)
        self.moment(90)
        self.walk(0)
        self.moment()
        f.tide_open(0, 'lamplight')
        self.assertIsNone(self.moment())  # a talk stops the greeting

    def test_dragon_is_happier_when_friends_return_after_the_photo(self):
        f = self.to_outcome(solo=False)
        self.walk(0)
        self.walk(1, 30)
        self.resolve(0, 'continue')
        self.resolve(0, 'shoot')
        f.panel = [None, None]
        self.assertEqual('greet', self.moment())
        self.walk(0, region=Z('ranch'))
        self.moment(3)
        self.walk(0)
        self.assertEqual('welcome', self.moment())
        self.assertIsNone(self.moment(3))
        # coming back by loading counts as a long time too
        f.load_tide_story(deepcopy(f.tide_state()))
        self.assertEqual('welcome', self.moment())

    def test_petting(self):
        f = self.to_outcome(solo=True)
        f.panel[0] = None
        self.look(0, 'lamplight')
        saved = deepcopy(f.tide_state())
        self.resolve(0, 'pet')
        self.assertIsNone(f.panel[0])
        self.assertEqual('pet', f.dragon_moment()['kind'])
        self.assertIn('电龙', f.notices[0][1])
        self.assertEqual(saved, f.tide_state())  # only a gesture, not saved

    def test_shared_acceptance_rejects_stale_second_click(self):
        f = self.setup_game()
        p0 = self.look(0, 'tide_quest')
        p1 = self.look(1, 'tide_quest')
        f.act(0, 'resolve', [p0['ticket'], 'accept'])
        f.act(1, 'resolve', [p1['ticket'], 'accept'])
        self.assertTrue(f.tide_story['accepted'])
        self.assertEqual(f.life.coins, [60, 60])
        self.assertEqual(f.goal(0)['id'], 'tide_bakery')
        self.assertEqual(f.goal(1)['id'], 'tide_bakery')

    def test_the_first_goal_stays_on_uncle_qiao_indoors(self):
        """Uncle Qiao is indoors in the evening. After following the goal inside, it stays on him
        instead of jumping to the gym and back.
        """
        f = self.setup_game()
        self.assertEqual('tide_quest', f.goal(0)['id'])
        for z in range(OUTDOORS, OUTDOORS+len(ROOMS)):
            if ROOMS[z-OUTDOORS][0] == TOWN:
                f.players[0].update(region=z, pos=center(5, 6))
                self.assertEqual('tide_quest', f.goal(0)['id'], ROOMS[z-OUTDOORS][1])

    def test_declining_then_winning_the_gym_still_shows_the_way(self):
        """Refusing to help and winning the gym first: the goal points to Uncle Qiao again, and
        accepting then leads on to the meadow.
        """
        f = self.setup_game(solo=True)
        panel = self.look(0, 'tide_quest')
        f.act(0, 'resolve', [panel['ticket'], 'later'])
        self.assertEqual('tide', f.goal(0)['id'])
        f.seen[0]['tide'] = '胜利'
        self.assertEqual('tide_quest', f.travel_view(0)['goal']['id'])
        panel = self.look(0, 'tide_quest')
        f.act(0, 'resolve', [panel['ticket'], 'accept'])
        self.assertEqual('tide_bakery', f.travel_view(0)['goal']['id'])
        f.life.bags[0]['bread'] = 3
        for step in ('lamplight', 'tide_rematch', 'lamplight'):
            self.assertEqual(step, f.travel_view(0)['goal']['id'])
            panel = self.look(0, 'lamplight') if step == 'lamplight' else None
            if step == 'tide_rematch':
                f.tide_reveal(0)
                f.act(0, 'dismiss', None)
            else:
                cmds = [k for k, _ in panel['buttons']]
                f.act(0, 'resolve',
                      [panel['ticket'], 'meet_dragon' if 'meet_dragon' in cmds else 'give_bread'])
                f.act(0, 'dismiss', None)
        self.assertEqual('road', f.travel_view(0)['goal']['id'])

    def look_after_it(self, f):
        """The three speak a moment after Snorlax has gone past or lain down."""
        for _ in range(300):
            if f.panel[0]:
                break
            f.tick(.1)

    def test_snorlax_physically_blocks_gate_and_flute_opens_it(self):
        f = self.setup_game()
        meadow, ranch = Z('windmill_meadow'), Z('ranch')
        gate = next(g for g in GATES[meadow] if g['to'] == ranch)
        road = SPOTS['road']
        f.players[0].update(region=meadow, pos=center(road['x']-1, road['y']))
        # No way to the exit, neither through Snorlax nor around it.
        self.assertFalse(route(center(road['x']-1, road['y']), center(gate['x'], gate['y']), meadow,
                               travel=True, blocked=f.walls(0, meadow)))
        f.cross(0, gate)
        self.assertEqual(f.players[0]['region'], meadow)
        f.act(0, 'interact', GATES[meadow].index(gate))
        self.assertEqual(f.actions(0)['id'], 'road')
        self.assertIn('一只卡比兽', f.actions(0)['text'])
        self.look(0, 'flute')
        self.resolve(0, 'help')
        self.look(0, 'road')
        self.resolve(0, 'help')
        self.assertEqual(f.flags['road_method'], 'flute')
        from stories.meadow_data import NAPS
        self.assertFalse(f.open_track('road'))
        # The two do their part, or it goes on by itself; the lane stays closed until it has left.
        walking = False
        for _ in range(900):
            f.tick(.1)
            point = next(s for s in f.locations(meadow) if s['id'] == 'road')
            if f.road_ready():
                break
            self.assertTrue(point['roadMoving'])
            self.assertFalse(clear(center(road['x']+2, road['y']), meadow, f.walls(1, meadow)))
            self.assertFalse(f.open_track('road'))
            walking = walking or bool(f.mead_walk)
        self.assertTrue(walking)
        self.assertTrue(clear(center(gate['x'], gate['y']), meadow, f.walls(1, meadow)))
        f.mead_walk = None
        point = next(s for s in f.locations(meadow) if s['id'] == 'road')
        self.assertEqual((NAPS['flute'][0]-1, NAPS['flute'][1]), (point['x'], point['y']))
        self.assertNotIn('roadMoving', point)
        self.assertTrue(f.open_track('road'))
        self.look_after_it(f)
        self.assertEqual(f.actions(0)['id'], 'meadow_result')
        self.resolve(0, 'continue')
        f.cross(0, gate)
        self.assertEqual(f.players[0]['region'], ranch)

    def test_snorlax_bread_consumption_and_duplicate_rejection(self):
        f = self.setup_game()
        f.life.bags[0]['bread'] = 1
        f.life.bags[1]['bread'] = 1
        a = self.look(0, 'road')
        b = self.look(1, 'road')
        f.act(0, 'resolve', [a['ticket'], 'snack'])
        f.act(1, 'resolve', [b['ticket'], 'snack'])
        self.assertEqual(f.flags['road_method'], 'bread')
        self.assertEqual(f.life.bags[0]['bread'], 0)
        self.assertEqual(f.life.bags[1]['bread'], 1)

    def test_snorlax_battle_win_is_required_to_open_road(self):
        f = self.setup_game(solo=True)
        self.look(0, 'road')
        f.begin_trial(0, 'road', False)
        f.finish_trial(f.fights[0], 'B')
        self.assertNotIn('road', f.flags)
        f.close_result(0)
        f.begin_trial(0, 'road', False)
        f.finish_trial(f.fights[0], 'A')
        self.assertEqual(f.flags['road_method'], 'fight')
        self.assertFalse(f.open_track('road'))
        f.close_result(0)
        self.assertIsNone(f.panel[0])
        for _ in range(300):
            f.tick(.1)
            if f.road_ready():
                break
        self.look_after_it(f)
        self.assertEqual(f.actions(0)['id'], 'meadow_result')
        self.assertTrue(f.open_track('road'))

    def test_story_regions_and_gates_are_shared_and_progressively_revealed(self):
        from world.regions import GATES, Z, TOWN
        from stories.ranch import FRAUD
        game = Adventure()
        game.open_picker()
        game.choose(0, [0])
        game.choose(1, [1])
        f = game.field
        for i in (0, 1):
            f.act(i, 'dismiss', None)
        meadow, ranch, lake = (Z(k) for k in ('windmill_meadow', 'ranch', 'starfall_lake'))
        def gate(source, dest):
            return next(g for g in GATES[source] if g['to'] == dest)
        self.assertEqual({TOWN}, f.story_regions())
        self.assertEqual([TOWN], f.view(0)['revealedRegions'])
        f.cross(0, gate(TOWN, meadow))
        self.assertEqual(TOWN, f.players[0]['region'])
        f.life.found.add(0)
        self.assertFalse(f.gate_open(TOWN, lake))
        f.seen[1]['tide'] = '胜利'
        f.tide_story['choice'][1] = 'keep'
        self.assertEqual({TOWN, meadow}, f.story_regions())
        self.assertEqual(f.view(0)['revealedRegions'], f.view(1)['revealedRegions'])
        f.cross(0, gate(TOWN, meadow))
        self.assertEqual(meadow, f.players[0]['region'])
        self.assertFalse(f.gate_open(meadow, ranch))
        self.assertFalse(f.gate_open(meadow, lake))
        f.flags['road'] = 'road clear'
        self.assertTrue(f.gate_open(meadow, ranch))
        f.cross(0, gate(meadow, ranch))
        self.assertFalse(f.gate_open(ranch, lake))
        f.flags[FRAUD] = 'rescued'
        self.assertFalse(f.gate_open(ranch, lake), 'the ranch gym comes first')
        f.seen[1]['wind'] = '胜利'
        self.assertTrue(f.gate_open(ranch, lake))
        f.panel[:] = [None, None]
        f.cross(0, gate(ranch, lake))
        self.assertEqual(lake, f.players[0]['region'])
        self.assertEqual({TOWN, meadow, ranch, lake}, f.story_regions())
        self.assertFalse(f.gate_open(lake, Z('fog_woods')))
        f.flags['lake_net'] = 'rescued'
        self.assertTrue(f.gate_open(lake, Z('fog_woods')))
