import unittest
from copy import deepcopy
from math import dist
from pathlib import Path
from random import Random
from tempfile import TemporaryDirectory
from unittest import mock

from activities import shop
from activities.life import HOUR
from battle.encounter import member
from creatures.field_data import FORMS
from reading import answer
from rooms import saves
from rooms.room import Room
from rooms.session import Adventure
from stories import gym_practice, scenes
from field.together import AWAY
from stories.tide import PRACTISED, WON, WON_ASK, WON_CALLED, WON_GYM
from stories.registry import hooks
from world.places import SPOTS
from world.regions import GATES, OUTDOORS, ROOMS, TOWN, Z, cell, center, clear, counter_cell, route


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
        self.watch()

    def watch(self):
        """Let the scene on the map (tide_scenes.py) play to its end."""
        f = self.game.field
        while f.tide_scene:
            f.now += .5
            f.tide_tick(.5)
        # What follows waits until the friend has read their own word (field/both.py).
        for j in f.tide_seats():
            if any(f.unread) and f.panel[j] and f.panel[j][0] == 'word':
                f.act(j, 'dismiss', f.panel[j][1])
        if any(f.unread):
            f.tick_dialogue()

    def test_nobody_stands_in_ampharos_or_hidden_behind_it(self):
        f = self.setup_game(True)
        x, y = f.dragon_cell()
        for spot in ((x, y), (x, y-1)):
            self.assertIn(spot, f.people_cells(TOWN))
            for p in f.players:
                p.update(region=TOWN, pos=center(*spot))
            for _ in range(80):
                f.tick(.075)
            for p in f.players:
                self.assertNotIn(cell(p['pos']), ((x, y), (x, y-1)), 'an old save is let out')
        f.players[0]['pos'], f.players[1]['pos'] = center(x-1, y), center(x+1, y)
        f.step_closer(0)  # a high five over its head
        self.assertEqual([[], []], [way or [] for way in f.paths])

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
            for j in (0, 1):  # what is said about it first
                f.act(j, 'dismiss', None)
            panel = self.look(i, 'lamplight')
            self.assertIn('已经肯吃东西', panel['text'])
            self.assertNotIn('give_bread', [k for k, _ in panel['buttons']])
            self.assertIsNone(f.tide_goal(i))

    def test_the_bakery_helps_out_whoever_lacks_the_coins(self):
        def said(i=0):
            f.players[i].update(region=Z('room.bakery'), pos=center(*counter_cell(Z('room.bakery'))))
            f.life.speak(f, i, 3, True)
            return f.life.talk[i]['text']
        hint = lambda i=0: f.travel_view(i)['goal']['hint']
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.setup_game(solo)
                f.flags[PRACTISED] = 'x'
                f.tide_story.update(accepted=True, met=True, heard=True)
                f.life.deals = [{'room.bakery': shop.day(f.life, f.now)} for _ in range(2)]  # today's cheap ones are gone
                f.life.coins = [27, 0]
                self.assertIn('挑大的', said())
                self.assertNotIn('还差', hint())
                # The money goes on something else at this very counter: she says so at once.
                f.life.coins[0] = 17+9
                panel = f.life.talk[0]
                f.act(0, 'buy', [panel['id'], next(n for n, r in enumerate(panel['offers']) if r[0] == 'bread')])
                self.assertIn('练练手', f.life.talk[0]['text'])
                self.assertIn('1 / 3。还差 1 金币', hint())
                # One wild battle pays at least three.
                f.players[0].update(region=TOWN, pos=center(24, 31))
                wild = next(m for m in f.local[TOWN].values() if m['rank'] == 0)
                f.start(0, wild)
                f.finish(0, 'victory')
                f.results = [None, None]
                self.assertEqual(17+3, f.life.coins[0])
                self.assertNotIn('还差', hint())
                self.assertIn('挑大的', said())
        # A friend who is here pays for what they can; one who is away does not.
        f.life.bags[0]['bread'], f.life.coins = 0, [5, 27]
        self.assertNotIn('还差', hint())
        self.assertIn('挑大的', said())
        f.life.coins = [5, 9]
        self.assertEqual([13, 18], [f.bread_short(i) for i in (0, 1)])
        self.assertIn('练练手', said(1))
        f.offline = [False, True]
        self.assertIn('还差 22 金币', hint())
        # Today's cheap pair counts as well.
        f.offline, f.life.deals = [False, True], [{}, {}]
        f.now += next(d for d in range(60) if shop.special('room.bakery', d)[0] == 'bread')*24*HOUR
        f.life.coins[0] = 23
        self.assertEqual(0, f.bread_short(0))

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
        self.watch()
        f.act(0, 'dismiss', None)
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
        self.watch()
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
                    self.assertEqual(give, '都别动' in lead['text'])
                    # In another town the friend says nothing here.
                    self.assertEqual(solo, '乙' in {r['speaker'] for r in lead['dialogue']})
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
                    # Uncle Qiao takes out the paper only when both are there to write.
                    self.assertEqual('tide_letter' if solo else None, f.panel[0] and f.panel[0][0])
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

    def test_nobody_stands_before_the_camera(self):
        """One left the talk about the photo and went to Uncle Qiao: right in front of Ampharos."""
        for seat in (0, 1):
            for reading in (False, True):
                f = self.to_outcome()
                x, y = center(*f.dragon_cell())
                f.players[1-seat].update(region=TOWN, pos=[x+24*(2*(1-seat)-1), y])
                f.players[seat].update(region=TOWN, pos=[x, y+30])
                f.panel = [None, None]
                f.tide_open(1-seat, 'dragon_photo')
                if reading:
                    f.tide_open(seat, 'dragon_photo')
                for _ in range(60):
                    f.tick(.05)
                u, v = f.players[seat]['pos']
                self.assertTrue(abs(u-x) > 16 or v <= y, (u-x, v-y))
                self.assertGreater(dist((u, v), f.players[1-seat]['pos']), 20)
                self.assertEqual('dragon_photo', f.panel[1-seat][0])
                if reading:
                    self.assertEqual('dragon_photo', f.panel[seat][0])

    def test_whoever_left_the_photo_talk_can_ask_uncle_joe_again(self):
        """They walk up to him, right in front of Ampharos, and are heard before they step aside."""
        for seat in (0, 1):
            f = self.to_outcome()
            x, y = center(*f.dragon_cell())
            f.tide_story['choice'] = ['give', 'give']
            for i, p in enumerate(f.players):
                p.update(region=TOWN, pos=[x-39+78*i, y])
            f.panel, f.words = [None, None], [[], []]
            f.offer_photo(1-seat)  # this one listens
            for _ in range(160):  # Uncle Joe comes back with the camera
                f.tick(.075)
            f.act(seat, 'dismiss', f.panel[seat][1])
            for _ in range(12):
                f.tick(.075)
            self.assertIsNone(f.panel[seat])
            self.assertEqual('dragon_photo', f.panel[1-seat][0])
            f.act(seat, 'interact', dict(talk=4))
            self.assertTrue(f.walk_to[seat])
            to = f.walk_to[seat][0]
            self.assertTrue(abs(to[0]-x) <= 16 and 0 < to[1]-y < 66, to)
            for _ in range(80):
                f.tick(.075)
            self.assertEqual('dragon_photo', f.panel[seat] and f.panel[seat][0])
            u, v = f.players[seat]['pos'][0]-x, f.players[seat]['pos'][1]-y
            self.assertTrue(abs(u) > 16 or v <= 0, (seat, u, v))

    def test_the_companion_does_not_end_up_before_it_either(self):
        for start in ((24, 0), (0, 40), (-30, 30)):
            f = self.to_outcome(solo=True)
            x, y = center(*f.dragon_cell())
            f.players[0].update(region=TOWN, pos=[x-24, y])
            f.players[1].update(region=TOWN, pos=[x+start[0], y+start[1]])
            f.panel = [None, None]
            f.tide_open(0, 'dragon_photo')
            answer(f, 0, 'shoot')
            for _ in range(240):
                f.tick(.05)
            self.assertEqual('dragon_print', f.panel[0][0])
            for p in f.players:
                u, v = p['pos'][0]-x, p['pos'][1]-y
                self.assertTrue(abs(u) > 12 or not 0 < v < 60, (start, u, v))

    def test_bread_from_the_friends_bag_is_told_warmly(self):
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True)
        f.life.bags[0]['bread'], f.life.bags[1]['bread'] = 0, 3
        self.look(1, 'lamplight')
        self.look(0, 'lamplight')
        with mock.patch.object(f, 'notice') as notice, mock.patch.object(f, 'big') as big:
            self.resolve(0, 'give_bread')
        self.assertEqual(0, f.life.bags[1]['bread'])
        told = [str(c.args[1]) for c in (*notice.mock_calls, *big.mock_calls) if c.args[0] == 1]
        self.assertTrue(any('电龙，它吃得很香' in line for line in told), told)
        self.assertFalse(any('好友用了' in line for line in told), told)

    def test_before_the_gym_both_partners_are_weighed(self):
        f = self.setup_game()
        s = SPOTS['tide']
        for i in (0, 1):
            f.players[i].update(region=s['z'], pos=[center(s['x'], s['y'])[0]+26*i, center(s['x'], s['y'])[1]])
        f.act(0, 'site', 'tide')
        text = str(f.actions(0)['text'])
        for p in f.players:
            self.assertIn(str(FORMS[p['lead']]), text)
        f.act(1, 'site', 'tide')
        self.assertEqual(text, str(f.actions(1)['text']))
        f.players[1]['region'] = TOWN
        self.assertEqual(text, str(f.actions(0)['text']))  # the page stays as it was opened
        f.panel = [None, None]
        f.act(0, 'site', 'tide')
        self.assertNotIn(str(FORMS[f.players[1]['lead']]), str(f.actions(0)['text']))
        text = str(f.actions(0)['text'])
        f.players[1]['region'] = s['z']
        self.assertEqual(text, str(f.actions(0)['text']))

    def test_photo_does_not_interrupt_a_busy_or_distant_friend(self):
        for setup in (lambda f: f.players[1].update(region=Z('ranch')),
                      lambda f: f.open_talk(1, 'tide_departure')):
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
        f.act(0, 'dismiss', None)  # told once: only reading it closes it
        after = self.look(0, 'old_photo')
        self.assertIn('它在等的人', after['text'])
        self.assertNotIn('白川', before['text']+after['text'])
        self.resolve(0, 'continue')
        self.assertTrue(next(s for s in f.trip_view(0)['spots'] if s['id'] == 'old_photo')['done'])

    def test_dragon_greets_friends_differently_along_the_journey(self):
        f = self.to_outcome(solo=True)
        self.resolve(0, 'continue')
        self.resolve(0, 'shoot')
        f.act(0, 'dismiss', None)  # told once: only reading it closes it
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
        self.assertTrue(f.tide_eating())
        self.assertIsNone(self.moment())  # its mouth is full
        while f.tide_eating():
            f.now += .5
            f.tide_tick(.5)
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

    # ---- the scenes on the map (tide_scenes.py) ----
    def test_a_scene_holds_both_seats_them_beside_ampharos_and_then_speaks(self):
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True)
        f.life.bags[0]['bread'] = 3
        self.look(0, 'lamplight')
        f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
        before = [list(p['pos']) for p in f.players]
        answer(f, 0, 'give_bread')
        self.assertEqual('feed', f.tide_scene['kind'])
        self.assertEqual([0, 1], f.trip_view(1)['tide']['scene']['seats'])
        self.assertEqual([None, None], f.panel)
        # Everything is decided before the first picture: a restart loses only the scene.
        self.assertEqual(['give', 'give'], f.tide_state()['choice'])
        self.assertTrue(all(f.held(i) for i in (0, 1)))
        self.assertTrue(any(playing(f) for playing in hooks('playing')))
        self.assertEqual({TOWN}, scenes.playing(f))
        self.assertTrue(scenes.hushed(f, 0) and scenes.hushed(f, 1))
        # A friend who takes no part goes on, unless they stand close by.
        f.tide_scene['seats'], mate, spot = [0], f.players[1], SPOTS['lamplight']
        for pos, region, near in ((center(spot['x'], spot['y']-1), TOWN, True), (center(46, 24), TOWN, False),
                                  (center(spot['x'], spot['y']-1), Z('ranch'), False)):
            kept = mate['pos'], mate['region']
            mate['pos'], mate['region'] = pos, region
            self.assertEqual(near, bool(scenes.hushed(f, 1)), (pos, region))
            mate['pos'], mate['region'] = kept
        f.tide_scene['seats'] = [0, 1]
        f.act(0, 'axis', [1, 0])
        f.tick(.05)
        self.assertIsNone(f.axis[0])
        self.watch()
        self.assertEqual(['tide_outcome']*2, [p[0] for p in f.panel])
        # An open page is no scene of the map: only who reads it is left alone.
        self.assertFalse(scenes.playing(f))
        self.assertTrue(scenes.hushed(f, 0))
        page, f.panel[1] = f.panel[1], None
        self.assertEqual([True, False], [bool(scenes.hushed(f, i)) for i in (0, 1)])
        f.panel[1] = page
        self.assertFalse(f.held(0))
        self.assertNotEqual(before, [p['pos'] for p in f.players])
        dragon = center(SPOTS['lamplight']['x'], SPOTS['lamplight']['y'])
        for p in f.players:
            self.assertTrue(clear(p['pos'], TOWN))
            self.assertLess(24, .1+sum(abs(a-b) for a, b in zip(p['pos'], dragon)))
        self.assertNotEqual(f.players[0]['pos'], f.players[1]['pos'])

    def test_uncle_qiao_runs_for_the_camera_and_goes_back_to_his_day(self):
        for hour in (9, 20):
            with self.subTest(hour=hour):
                f = self.to_outcome(solo=True)
                f.life.offset += (hour-f.life.hour(f.now)) % 24*HOUR
                self.resolve(0, 'continue')
                qiao, zones, held = f.life.residents[4], set(), None
                for _ in range(400):
                    f.tick(.05)
                    zones.add(qiao.z)
                    held = f.trip_view(0)['tide']['acts'].get('乔叔') or held
                self.assertEqual({TOWN, Z('room.lighthouse')}, zones)
                self.assertEqual('camera', held[0])
                self.assertEqual(TOWN, qiao.z)
                f.panel = [None, None]
                for _ in range(100):
                    f.tick(.05)
                self.assertIsNone(f.tide_errand)
                for _ in range(1500):
                    f.tick(.05)
                self.assertEqual(TOWN if hour == 9 else Z('room.lighthouse'), qiao.z)

    # ---- the two sheets of letter paper ----
    def to_letter(self, solo=False):
        f = self.to_outcome(solo=solo)
        if not solo:
            f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
        self.resolve(0, 'continue')
        f.act(1, 'dismiss', None)  # the friend has read it as well
        self.resolve(0, 'shoot')
        for i in f.tide_seats():
            if f.panel[i] and f.panel[i][0] == 'dragon_print':
                self.resolve(i, 'continue')
        return f

    def test_both_write_and_the_page_never_shows_the_words(self):
        for solo in (True, False):
            with self.subTest(solo=solo):
                f = self.to_letter(solo)
                self.assertEqual('tide_letter', f.actions(0)['id'])
                answer(f, 0, 'write')
                self.assertEqual(('write', [0, 1]), (f.tide_scene['kind'], f.tide_scene['seats']))
                self.assertIn('letters', f.tide_state())
                self.assertIn('tide_letters', f.flags)
                self.watch()
                told = f.actions(0)
                self.assertEqual('tide_letter_same', told['id'])
                self.assertIn('一个字都不差', told['text'])
                for secret in ('约好了', '顶峰'):  # kept for the very end (story_homecoming.md)
                    self.assertNotIn(secret, str(told)+str(f.flags)+str(f.log)+str(f.tide_state()))
                self.resolve(0, 'continue')
                self.assertIsNone(f.tide_errand and f.panel[0])
                self.assertFalse(f.letters_open())

    def test_letters_wait_for_both_and_can_be_written_later(self):
        f = self.to_letter()
        self.resolve(0, 'later')
        self.assertIsNone(f.tide_story['letters'])
        f.words, f.panel = [[], []], [None, None]
        self.assertNotIn('信纸', self.look(0, 'tide_quest')['text'])  # "tomorrow"
        f.life.offset += 24*HOUR
        f.players[1]['region'] = Z('ranch')
        self.assertIn('两张', self.look(0, 'tide_quest')['text'])
        self.assertEqual('tide_quest', f.panel[0][0])
        f.panel = [None, None]
        f.players[1].update(region=TOWN, pos=list(f.players[0]['pos']))
        self.look(0, 'tide_quest')
        self.assertEqual('tide_letter', f.panel[0][0])
        self.resolve(0, 'write')
        self.assertTrue(f.tide_story['letters'])

    def test_letters_survive_a_save_and_old_saves_may_still_write(self):
        f = self.to_letter(solo=True)
        self.resolve(0, 'write')
        back = self.save_and_restore()
        self.assertEqual(f.tide_story['letters'], back.tide_story['letters'])
        self.assertFalse(back.letters_open())

        def old(v):
            v['tideStory'].pop('letters')
            v['data']['flags'].pop('tide_letters')

        def broken(v):
            v['tideStory']['letters'] = 'x'
        self.assertTrue(self.save_and_restore(old).letters_open())
        self.assertFalse(self.save_and_restore(broken).letters_open())

    # ---- the people of the town (tide_people.py) ----
    def test_townspeople_answer_to_what_happened_and_do_not_repeat_themselves(self):
        from stories import tide_people
        f = self.setup_game(solo=True)
        f.sky = '晴'
        self.assertIsNone(tide_people.words(f, 0, 1))  # the common line of life.PEOPLE
        self.assertNotIn('缆绳', str([tide_people.words(f, 0, 2) for _ in range(6)]))
        f.tide_story.update(met=True, heard=True, choice=['give', 'give'], since=f.life.day(f.now))
        f.tide_said = {}
        said = [tide_people.words(f, 0, 3) for _ in range(3)]
        self.assertIn('三份都吃完了', said[0])
        self.assertEqual(3, len(set(said)))

    def at(self, hour, sky='晴', solo=True, **story):
        """A town at this hour with everybody where they belong."""
        f = self.setup_game(solo)
        f.panel = [None, None]
        f.life.offset += (hour-.4-f.life.hour(f.now)) % 24*HOUR
        f.tide_story.update(**story)
        while not hour <= f.life.hour(f.now) < hour+1:
            f.sky = sky
            f.tick(.05)
        f.sky = sky
        return f

    def test_everybody_has_something_to_say_at_every_hour_and_never_twice_in_a_row(self):
        from activities.life import PEOPLE
        from stories import tide_people
        for sky in ('晴', '小雨', '雷雨'):
            for hour in (7, 10, 13, 17, 20, 23):
                f = self.at(hour, sky, met=True, heard=True, accepted=True, choice=['give', 'give'], since=0)
                f.life.day = lambda now: 1
                for n in range(5):
                    lines = [tide_people.words(f, 0, n) or PEOPLE[n][4+f.life.night(f.now)] for _ in range(12)]
                    with self.subTest(sky=sky, hour=hour, n=n):
                        self.assertTrue(all(isinstance(line, str) and line for line in lines))
                        self.assertGreaterEqual(len(set(lines)), 2)
                        self.assertFalse([a for a, b in zip(lines, lines[1:]) if a == b])

    def test_what_they_say_fits_what_they_are_doing(self):
        """Checked every few seconds from noon to the evening, in each kind of weather."""
        from stories import tide_people
        for sky in ('晴', '小雨', '雷雨'):
            f = self.at(11, sky, met=True, heard=True, accepted=True, choice=['give', 'give'], since=0)
            seen = set()
            while 11 <= f.life.hour(f.now) < 18:
                for _ in range(20):
                    f.tick(.15)
                    f.sky = sky
                acts = tide_people.acts(f, TOWN)
                for n, key in ((2, '悔棋'), (4, '替我看着老汀'), (0, '面包钱')):
                    f.tide_said, f.tide_last = {(0, tide_people.RIBBON): 0}, {}
                    if key in (tide_people.words(f, 0, n) or ''):
                        seen.add(key)
                        self.assertEqual('bun' if n == 0 else 'chess', acts[tide_people.NAMES[n]][0], (sky, key))
            self.assertEqual(sky != '雷雨', '悔棋' in seen, sky)
            self.assertEqual(sky != '雷雨', '面包钱' in seen, sky)

    def test_uncle_qiao_speaks_of_last_night_only_after_a_night(self):
        from stories import tide_people
        f = self.at(9)
        f.tide_story.update(met=True, heard=True, choice=['give', 'give'], since=f.life.day(f.now))
        self.assertNotIn('昨晚', str([tide_people.words(f, 0, 4) for _ in range(6)]))
        f.life.offset += 24*HOUR
        self.assertIn('昨晚', tide_people.words(f, 0, 4))
        f.life.offset += 48*HOUR  # days later it is no longer the news of the day
        self.assertNotIn('昨晚', tide_people.words(f, 0, 4))
        self.assertIn('昨晚', str([tide_people.words(f, 0, 4) for _ in range(4)]))
        self.assertNotIn('三份', str(tide_people.words(f, 0, 3)))

    def test_acheng_has_more_to_say_than_where_his_ribbon_is(self):
        f = self.at(9, met=True, heard=True, accepted=True, choice=['give', 'give'], since=0)
        self.assertNotIn(Z('starfall_lake'), f.story_regions())
        said = []
        for _ in range(7):
            f.life.talk[0] = None
            f.life.speak(f, 0, 0, False)
            said.append(f.life.talk[0]['text'])
        self.assertIn('丝带', said[0])
        self.assertIn('掐过表', str(said))
        self.assertNotIn('穿过去就到', str(said))  # not open yet
        self.assertGreaterEqual(len(set(said)), 4)

    def test_maizi_really_gives_her_last_buns_away(self):
        f = self.at(17, solo=False, met=True, heard=True, choice=['give', 'give'], since=0)
        for i in (0, 1):
            f.life.speak(f, i, 3, False)
            self.assertIn('拿着吃', f.life.talk[i]['text'])
            self.assertIsNone(f.life.talk[i]['offers'])
            self.assertEqual(1, f.life.bags[i]['bread'])
            f.life.talk[:] = [None, None]
        f.life.speak(f, 0, 3, False)  # one a day; now she sells again
        self.assertNotIn('拿着吃', f.life.talk[0]['text'])
        self.assertTrue(f.life.talk[0]['offers'])
        self.assertEqual(1, f.life.bags[0]['bread'])
        f.load_tide_story(f.tide_state())
        f.life.speak(f, 0, 3, False)
        self.assertEqual(1, f.life.bags[0]['bread'])
        # No room in the bag: nothing is promised.
        f.life.offset += 24*HOUR
        f.life.bags[0]['bread'] = 3
        f.life.speak(f, 0, 3, False)
        self.assertNotIn('拿着吃', f.life.talk[0]['text'])

    def test_maizi_sees_that_the_bread_is_already_in_the_bag(self):
        f = self.at(9, accepted=True)
        f.life.speak(f, 0, 3, False)
        self.assertIn('给电龙买的', f.life.talk[0]['text'])
        f.life.bags[0]['bread'] = 3
        f.life.speak(f, 0, 3, False)
        self.assertNotIn('给电龙买的', f.life.talk[0]['text'])

    def test_the_first_look_at_ampharos_at_night_does_not_show_uncle_qiao(self):
        for hour, beside in ((10, True), (21, False)):
            f = self.at(hour)
            self.assertEqual(beside, '旁边的乔叔' in self.look(0, 'lamplight')['text'], hour)

    def test_both_read_the_accepted_errand_once_each(self):
        """Whoever closes it first, and at whatever pace: each gets every page of it one time."""
        for first in (0, 1):
            with self.subTest(first=first):
                f = self.setup_game(False)
                self.look(0, 'tide_quest')
                p = f.players[0]
                f.players[1].update(region=p['region'], pos=[p['pos'][0]+40, p['pos'][1]])
                f.tick(.05)
                self.assertEqual([None, 0], f.listen)
                answer(f, 0, 'accept')
                read, open_page = [[], []], [None, None]
                for step in range(400):
                    f.tick(.05)
                    for i in (0, 1):
                        page = f.point_of(i) if f.panel[i] else None  # the browser shows it
                        text = page and page['text']
                        if text and text != open_page[i]:
                            read[i].append(text)
                        open_page[i] = text
                        if text and step % 20 == (5 if i == first else 15):
                            f.act(i, 'dismiss', f.panel[i][1])
                            open_page[i] = None
                for i in (0, 1):
                    errand = [t for t in read[i] if '30 金币' in t]
                    self.assertEqual(1, len(errand), (i, read[i]))
                    self.assertEqual(len(set(read[i])), len(read[i]), (i, read[i]))

    def test_coins_change_hands_inside_the_lighthouse_too(self):
        f = self.at(21)
        self.accept(0)
        self.assertEqual('coins', f.trip_view(0)['tide']['moment']['kind'])

    def test_the_two_old_men_meet_over_their_board_from_noon(self):
        """Whatever the weather brings, as long as it does not thunder."""
        for sky in ('晴', '小雨', '雷雨'):
            with self.subTest(sky=sky):
                f = self.at(11, sky)
                seen, ticks = {}, 0
                while 11 <= f.life.hour(f.now) < 18:
                    f.tick(.15)
                    f.sky = sky
                    playing = {k: v for k, v in f.trip_view(0)['tide']['acts'].items() if v[0] == 'chess'}
                    if playing:  # on their stools, not somewhere near
                        self.assertEqual([(20, 35), (18, 35)], [cell(f.life.residents[n].pos) for n in (2, 4)])
                    seen.update(playing)
                    ticks += len(playing) == 2
                self.assertEqual(set() if sky == '雷雨' else {'老汀', '乔叔'}, set(seen))
                if sky != '雷雨':
                    self.assertGreater(ticks*.15, 90)  # long enough to be met by chance

    def test_a_friend_far_away_says_nothing(self):
        from stories import dragon_photo, tide
        for key, state in (('lamplight', {}), ('lamplight', dict(met=True, heard=True)),
                           ('tide_reveal', dict(met=True, heard=True)), ('tide_departure', {}),
                           ('tide_outcome', dict(choice=['give', 'give'])), ('tide_outcome', dict(choice=['keep', 'keep'])),
                           ('dragon_photo', dict(choice=['give', 'give'])), ('dragon_photo', dict(choice=['keep', 'keep'])),
                           ('dragon_print', dict(choice=['give', 'give'])), ('old_photo', {})):
            for reader, name, other in ((0, '甲', '乙'), (1, '乙', '甲')):
                for bread in (0, 3):
                    with self.subTest((key, state, reader, bread)):
                        f = self.setup_game()
                        f.panel = [None, None]
                        f.tide_story.update(dict(active=True, accepted=True, met=False, heard=False, choice=[None, None]), **state)
                        f.life.bags[reader]['bread'] = bread
                        f.flags[dragon_photo.PHOTO_FLAG] = '1'
                        f.tide_story['photo'] = dict(looks=[], fed=True)
                        here, far = (center(22, 38), center(50, 24))
                        f.players[reader].update(region=TOWN, pos=here)
                        f.players[1-reader].update(region=TOWN, pos=far)
                        f.tide_open(reader, key)
                        ticket = f.panel[reader][1]
                        said = {d['speaker'] for d in f.tide_point(reader, key, ticket)['dialogue']}
                        self.assertIn(name, said)
                        self.assertNotIn(other, said)
                        # The friend comes along: the page being read stays, the next one is for both.
                        f.players[1-reader]['pos'] = center(23, 38)
                        self.assertEqual(said, {d['speaker'] for d in f.tide_point(reader, key, ticket)['dialogue']})
                        f.tide_open(reader, key)
                        said = {d['speaker'] for d in f.tide_point(reader, key, f.panel[reader][1])['dialogue']}
                        kept_lead = key == 'dragon_photo' and state['choice'][0] == 'keep'  # one line, 2P's
                        self.assertLessEqual({'乙'} if kept_lead else {name, other}, said)
        for both, alone in ((tide.RETURN, tide.RETURN_ALONE), (dragon_photo.LEAD_FED, dragon_photo.LEAD_FED_ALONE),
                            (dragon_photo.LEAD_KEPT, dragon_photo.LEAD_KEPT_ALONE)):
            self.assertEqual(len(both), len(alone), 'web/tide.js turns its head at one of these lines')

    def words(self, i, key):
        self.f.tide_open(i, key)
        return str(self.f.tide_point(i, key, self.f.panel[i][1])['text'])

    def apart(self, **state):
        """Both at Ampharos in turn: 2P is at the other end of the town."""
        f = self.setup_game()
        f.now += 5
        f.panel = [None, None]
        f.tide_story.update(state)
        f.players[0].update(region=TOWN, pos=center(21, 38), moving=False)
        f.players[1].update(region=TOWN, pos=center(50, 24), moving=False)
        return f

    def hear(self, i):
        """Trainer i turns to the last page of the open talk, as the browser reports it."""
        self.f.act(i, 'heard', self.f.panel[i][1])

    def alone(self, i, key):
        """The words while the friend is on another map: on this one they would read along."""
        self.f.players[1-i]['region'] = Z('white_sand')
        said = self.words(i, key)
        self.f.players[1-i]['region'] = TOWN
        return said

    def test_what_matters_is_told_to_whoever_has_not_heard_it(self):
        from stories.tide import CLUE
        f = self.apart()
        self.alone(0, 'tide_quest')
        self.hear(0)
        f.players[1]['region'] = Z('white_sand')
        f.resolve(0, [f.panel[0][1], 'accept'])
        f.players[1]['region'] = TOWN
        f.panel = [None, None]
        self.assertNotIn('好几天没正经吃东西', self.alone(0, 'tide_quest'))
        self.assertIn('好几天没正经吃东西', self.alone(1, 'tide_quest'))
        self.assertIn('面包房在镇子东边', self.alone(1, 'tide_quest'))
        f.tide_story['met'] = True
        f.seen[0]['told:tide_meet'] = '1'
        self.assertNotIn('馆主海音', self.alone(0, 'lamplight'))
        self.assertIn('馆主海音', self.alone(1, 'lamplight'))
        for state in ({}, dict(choice=['give', 'give'])):
            f.panel = [None, None]
            f.at_end = [None, None]
            f.seen[0].pop('told:tide_clue', None)
            f.tide_story.update(state)
            f.tide_hear()
            # Only opened, the clue is not heard by anybody yet; at the last page it is, by the reader.
            f.tide_reveal(0)
            f.tide_point(0, *f.panel[0])
            f.panel[0] = None
            self.assertIn(CLUE[1], self.alone(0, 'lamplight'))
            f.panel[0] = None
            f.tide_reveal(0)
            f.tide_point(0, *f.panel[0])
            self.hear(0)
            f.resolve(0, [f.panel[0][1], 'continue'])
            self.assertNotIn(CLUE[1], self.alone(0, 'lamplight'))
            self.assertIn(CLUE[1], self.alone(1, 'lamplight'))
            # Far away in the town they do not read along, and are told at Ampharos themselves (above).
            f.panel = [None, None]
            self.assertNotIn(CLUE[1], self.words(0, 'lamplight'))
            # With the friend there it is said again, for the one who has missed it.
            f.panel, away = [None, None], f.players[1]['pos']
            f.players[1]['pos'] = center(23, 38)
            self.assertIn(CLUE[1], self.words(0, 'lamplight'))
            f.players[1]['pos'] = away

    def test_two_who_read_along_are_counted_one_by_one(self):
        for reads in (False, True):
            f = self.apart(accepted=True)
            f.players[1]['pos'] = center(23, 38)
            f.act(0, 'site', 'lamplight')
            f.tick_dialogue()
            self.assertEqual(0, f.listen[1])
            f.actions(0), f.actions(1)
            self.hear(0)
            if reads:
                self.hear(1)
            f.resolve(0, [f.panel[0][1], 'meet_dragon'])
            self.assertEqual([True, reads], [f.heard_long(n, 'tide_meet') for n in (0, 1)])
            # Both take part in what follows although the friend's page was still open.
            self.assertEqual([0, 1], f.tide_scene['seats'])

    def test_the_paper_is_explained_until_both_know_it(self):
        f = self.apart(accepted=True, met=True, heard=True, choice=['give', 'give'], asked=0)
        f.players[1]['pos'] = center(23, 38)
        self.assertIn('出远门的人', self.words(1, 'tide_letter'))
        f.seen[0]['told:tide_letter'] = '1'
        self.assertIn('出远门的人', self.words(1, 'tide_letter'))
        f.seen[1]['told:tide_letter'] = '1'
        self.assertNotIn('出远门的人', self.words(1, 'tide_letter'))

    def test_old_saves_hear_nothing_twice_but_the_clue_before_the_bread(self):
        for choice, clue in ([None, None], False), (['give', 'give'], True):
            f = self.apart(accepted=True, met=True, heard=True, choice=choice)
            f.load_long(None)
            heard = {k: [f.heard_long(n, k) for n in (0, 1)] for k in ('tide_quest', 'tide_meet', 'tide_clue', 'tide_letter')}
            self.assertEqual(dict(tide_quest=[True]*2, tide_meet=[True]*2, tide_clue=[clue]*2, tide_letter=[False]*2), heard)

    def test_the_words_after_a_scene_wait_for_whoever_lost_the_connection(self):
        for kind, key in (('feed', 'tide_outcome'), ('shoot', 'dragon_print'), ('write', 'tide_letter_same')):
            f = self.apart(choice=['give', 'give'])
            f.offline[1] = True
            f.tide_after(kind, [0, 1])
            self.assertEqual(key, f.panel[0][0])
            self.assertIsNone(f.panel[1])
            self.assertTrue(f.reads(1, key))

    def test_uncle_qiao_offers_a_seat_only_at_home(self):
        from stories import tide_people
        f = self.setup_game()
        f.seen[0]['maple'] = '胜利'
        qiao = f.life.residents[4]
        for z in (TOWN, tide_people.Z('room.lighthouse')):
            qiao.z = z
            f.tide_said.clear()
            self.assertEqual(z != TOWN, '快坐' in tide_people.words(f, 0, 4))

    def test_uncle_qiao_stops_the_friend_beside_once_in_a_part_of_the_day(self):
        f = self.setup_game()
        f.tide_story.update(accepted=True, met=True, heard=True, choice=['give', 'give'])
        f.flags['tide_photo'], f.flags['tide_letters'] = 'x', 'x'
        f.tide_story.update(photo=dict(looks=[dict(look=0, outfit='', accessories={})]*2, fed=True),
                            letters=dict(day=0, shown=True, told=True))
        z, x, y = f.life.post(4)
        for i in (0, 1):
            f.players[i].update(region=z, pos=center(x+i, y+1))
        said, friend = [], []
        f.life.offset += (9-f.life.hour(f.now)) % 24*HOUR+1
        for hours in (0, 0, 0, 10):
            f.life.offset += hours*HOUR
            f.panel[:] = [None, None]
            f.life.speak(f, 0, 4, False)
            f.tick_dialogue()
            said.append(f.actions(0)['text'])
            friend.append(f.panel[1] is not None)
        self.assertEqual([True, False, False, True], friend)
        self.assertEqual(3, len(set(said[:3])))

    def test_petting(self):
        f = self.to_outcome(solo=True)
        f.panel[0] = None
        self.look(0, 'lamplight')
        saved = deepcopy(f.tide_state())
        self.resolve(0, 'pet')
        self.assertIsNone(f.panel[0])
        for _ in range(30):
            f.tick(.05)
        self.assertEqual('pet', f.dragon_moment()['kind'])
        self.assertIn('电龙', f.notices[0][1])
        self.assertEqual(saved, f.tide_state())  # only a gesture, not saved

    def pats(self, *cells, solo=False):
        """Hands on Ampharos from these cells beside it. Yields the field at every tick."""
        f = self.setup_game(solo=solo)
        f.tide_story.update(accepted=True, met=True, heard=True, choice=['give', 'give'])
        f.panel, f.dragon_armed = [None, None], [False, False]
        x, y = f.dragon_cell()
        for i in (0, 1):
            a, b = cells[i] if i < len(cells) else (4, 0)
            f.players[i].update(region=TOWN, pos=list(center(x+a, y+b)))
        for i in range(len(cells)):
            f.pet_dragon(i)
        for _ in range(160):
            f.tick(.05)
            yield f

    def test_a_hand_that_pets_is_beside_ampharos_and_never_inside_it(self):
        x, y = center(*self.setup_game().dragon_cell())
        for solo in (False, True):
            for cell in ((-1, 0), (1, 0), (0, -1), (0, 1), (-2, 0), (2, 1), (0, 0)):
                with self.subTest(cell=cell, solo=solo):
                    touched, last = 0, None
                    for f in self.pats(cell, solo=solo):
                        pos, act = f.players[0]['pos'], f.dragon_moment()
                        self.assertLess(dist(last or pos, pos), 12, 'walks there')
                        last = list(pos)
                        if act and act['kind'] == 'pet' and act['pats']:
                            touched += 1
                            self.assertTrue(f.held(0))
                            self.assertEqual((33, -15), (round(abs(pos[0]-x)), round(pos[1]-y)))
                            self.assertEqual(6 if pos[0] < x else 2, f.players[0]['face'], 'looks at it')
                    self.assertGreater(touched, 60)
                    self.assertFalse(f.held(0))
                    self.assertIsNone(f.dragon_moment())

    def test_the_tail_touches_nobody_while_it_eats(self):
        """It turns to the bread on its right: the light of the tail is 25 pixels to its left."""
        x, y = center(*self.setup_game().dragon_cell())
        for kind, near in (('feed', 36), ('sit', 36), ('shoot', 24)):
            with self.subTest(kind):
                f = self.setup_game()
                f.tide_story.update(accepted=True, met=True, heard=True)
                for i, dx in ((0, -3), (1, 3)):
                    f.players[i].update(region=TOWN, pos=[x+dx*24, y])
                f.tide_play(kind, [0, 1])
                for _ in range(60):
                    f.tick(.05)
                a, b = (p['pos'] for p in f.players)
                self.assertGreaterEqual(x-a[0], near)
                self.assertLess(x-a[0], 42)
                self.assertTrue(24 <= b[0]-x <= 32)
                self.assertEqual([y, y], [a[1], b[1]])

    def test_two_pet_it_from_both_sides_and_let_go_together(self):
        x, y = center(*self.setup_game().dragon_cell())
        for cells in (((-1, 0), (2, 2)), ((0, 1), (0, -1)), ((-2, 0), (-1, 0)), ((1, 0), (2, 0))):
            with self.subTest(cells):
                together = 0
                for f in self.pats(*cells):
                    act = f.dragon_moment()
                    if act and len(act.get('pats', ())) == 2:
                        together += 1
                        self.assertEqual({-1, 1}, {row[2] for row in act['pats']})
                        self.assertTrue(f.held(0) and f.held(1))
                self.assertGreater(together, 50)
                a, b = (p['pos'] for p in f.players)
                self.assertEqual({-22, 22}, {round(a[0]-x), round(b[0]-x)})
                self.assertFalse(f.held(0) or f.held(1))

    def test_whoever_leaves_or_is_cut_off_ends_the_petting(self):
        for f in self.pats((-1, 0), (3, 1)):
            if f.now > 2:
                f.offline[1] = True
        self.assertIsNone(f.dragon_moment())
        self.assertFalse(f.dragon_pats)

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

    # What can be done before its turn: the practice battle, the errand, the bread, a look at Ampharos,
    # the gym, and asking Coraline. Whatever comes first, the goal, the journal and the people agree.
    EARLY = ('practise', 'accept', 'later', 'buy', 'look', 'win', 'ask')

    def do(self, step):
        f = self.f
        for seat in (0, 1):
            f.panel[seat] = None
        f.words, f.notices = [[], []], [None, None]
        if step == 'practise':
            f.books[0][0]['xp'] = max(5, f.books[0][0]['xp'])
        elif step in ('accept', 'later'):
            if step in [k for k, _ in self.look(0, 'tide_quest')['buttons']]:
                self.resolve(0, step)
        elif step == 'buy':
            f.life.bags[0]['bread'] = 3
        elif step == 'look':
            panel = self.look(0, 'lamplight')
            for cmd in ('meet_dragon', 'give_bread'):
                if cmd in [k for k, _ in panel['buttons']]:
                    return self.resolve(0, cmd)
        elif step == 'win':
            f.seen[0]['tide'] = f.seen[1]['tide'] = '胜利'
            if f.tide_story['met']:
                f.tide_reveal(0)
        elif step == 'ask' and f.tide_story['met'] and f.tide_seen_gym() and not f.tide_story['heard']:
            f.tide_reveal(0)
        self.watch()

    def test_every_order_leads_on_and_all_say_the_same(self):
        NEXT = {'tide_practice': ('practise',), 'tide_quest': ('accept',), 'tide_bakery': ('buy',),
                'lamplight': ('look',), 'tide': ('win',), 'tide_rematch': ('ask',)}
        SAYS = {'tide_bakery': '面包', 'lamplight': '给它', 'tide': '海音', 'tide_rematch': '海音'}
        rng = Random(4)
        for n in range(120):
            order = [rng.choice(self.EARLY) for _ in range(rng.randrange(7))]
            with self.subTest(order=order, solo=bool(n % 2)):
                f = self.setup_game(solo=bool(n % 2))
                for step in order:
                    self.do(step)
                for _ in range(9):
                    if f.tide_story['choice'][0]:
                        break
                    f.players[0].update(region=TOWN, pos=center(24, 31))
                    goal = f.travel_view(0)['goal']
                    self.assertIn(goal['id'], NEXT)
                    if f.tide_story['accepted'] or goal['id'] in ('tide_practice', 'tide_quest'):
                        self.assertTrue(goal.get('hint'), goal)
                    if f.tide_story['accepted'] and goal['id'] in SAYS:
                        f.panel = [None, None]
                        self.assertIn(SAYS[goal['id']], self.look(0, 'tide_quest')['text'], goal['id'])
                        if goal['id'] in ('tide', 'tide_rematch'):
                            f.panel = [None, None]
                            self.assertIn('海音', self.look(0, 'lamplight')['text'])
                    self.do(NEXT[goal['id']][0])
                self.assertEqual('give', f.tide_story['choice'][0])

    def test_coraline_knows_before_the_battle_and_sends_newcomers_to_practise(self):
        f = self.setup_game(solo=True)
        self.assertIn('先练一场', self.look(0, 'tide')['text'])
        f.books[0][0]['xp'] = 5
        self.assertNotIn('先练一场', self.look(0, 'tide')['text'])
        f.tide_story.update(accepted=True, met=True)
        self.assertIn('我知道它在等谁', self.look(0, 'tide')['text'])

    def test_a_talk_left_to_change_the_team_goes_on(self):
        f = self.setup_game(solo=True)
        for form in ('pidgey', 'sentret'):
            f.add_mon(0, member(form, 9, f.players[0]['region']))

        def again(key='tide'):
            f.panel[0] = None
            return bool(self.look(0, key).get('on'))
        f.party[0][:] = [0]
        self.assertFalse(again())
        self.assertFalse(again())  # nothing changed: she tells it again
        f.party[0][:] = [0, 1]
        self.assertTrue(again())
        self.assertTrue(f.actions(0)['on'])  # the same page, read again
        self.assertFalse(again())
        f.party[0][:] = [1, 0]
        self.assertFalse(again('lamplight'))  # another talk came between
        self.assertFalse(again())
        f.party[0][:] = [0, 2]
        f.now += 601
        self.assertFalse(again())
        # The button in her talk leads straight on.
        self.assertIn('recommend', [k for k, _ in f.actions(0)['buttons']])
        self.resolve(0, 'recommend')
        self.assertEqual('tide', f.panel[0][0])
        self.assertTrue(f.actions(0)['on'])
        # A battle ends the talk.
        self.resolve(0, 'fight')
        self.assertTrue(f.fights[0])
        self.assertIsNone(f.page_team[0])

    def test_who_read_together_goes_on_together(self):
        """Whoever of the two takes the recommended team, both pages go on; the friend who comes later
        has a page of their own that has nothing to go on with (web/field/dialogue.js)."""
        for seat in (0, 1):
            f = self.setup_game()
            s = SPOTS['tide']
            for i in (0, 1):
                for form in ('pidgey', 'sentret'):
                    f.add_mon(i, member(form, 9, s['z']))
                f.party[i][:] = [0]
                f.players[i].update(region=s['z'], pos=[center(s['x'], s['y'])[0]+26*i, center(s['x'], s['y'])[1]])
            f.act(0, 'site', 'tide')
            f.tick(.05)
            self.assertFalse(any(f.view(i)['trip']['point'].get('on') for i in (0, 1)))
            before = f.panel[0][1]
            f.act(seat, 'resolve', [before, 'recommend'])
            for _ in range(3):  # also in the moment before the friend listens again
                for i in (0, 1):
                    point = f.view(i)['trip']['point']
                    self.assertTrue(point['ticket'] == before or point.get('on'), (seat, i))
                f.tick(.05)
            self.assertEqual(['tide', 'tide'], [panel[0] for panel in f.panel])

    def test_the_bread_stays_in_view_while_they_ask_coraline(self):
        f = self.setup_game(solo=True)
        f.tide_story.update(accepted=True, met=True)
        f.books[0][0]['xp'] = 5
        for bread in range(4):
            f.life.bags[0]['bread'] = bread
            hint = f.travel_view(0)['goal']['hint']
            self.assertIn('潮汐道馆', hint)
            self.assertEqual(bread < 3, '蜂蜜面包：%d / 3' % bread in hint, hint)

    def test_nobody_stands_half_behind_ampharos(self):
        f = self.setup_game()
        x, y = center(*f.dragon_cell())
        for dx, dy, hidden in ((24, 0, True), (-24, 0, True), (24, 24, False), (-24, 24, False), (0, 48, False),
                               (48, 0, False), (22, -15, False), (33, -15, False)):
            self.assertEqual(hidden, f.hides([x+dx, y+dy], TOWN), (dx, dy))

    def test_a_defeat_in_the_first_gym_sends_them_to_the_grass(self):
        f = self.setup_game(solo=True)
        first = self.look(0, 'tide')
        self.assertIn('码头替船家看潮', first['text'])
        self.assertEqual(['fight', 'coop'], [k for k, _ in first['buttons']][:2])
        self.resolve(0, 'fight')
        coins = f.life.coins[0]
        f.finish_trial(f.fights[0], 'B')
        self.assertEqual(coins//2, coins-f.life.coins[0])
        f.results[0] = None
        again = self.look(0, 'tide')
        self.assertNotIn('码头替船家看潮', again['text'])
        self.assertIn('又来啦', again['text'])
        # Coraline, her bubble after the battle and the journal say the same.
        advice = '上场能带三只呢，凑齐了，都练到 5 级再来'
        self.assertIn(advice, again['text'])
        self.assertIn(advice, str(gym_practice.leader_line(f, 'tide', [0])))
        self.assertIn('还差一点', f.actions(0)['text'], 'an open page keeps its words')
        self.assertNotIn('还差一点', self.look(0, 'tide')['text'], 'she says it once')
        f.load_tide_story(deepcopy(f.tide_state()))
        self.assertNotIn('还差一点', self.look(0, 'tide')['text'])
        # The journal knows it too, once the gym is next: here Uncle Qiao was told "not now".
        f.flags[PRACTISED] = 'x'
        f.tide_story['deferred'][0] = True
        self.assertEqual('tide', self.beaten_goal(0)['id'])
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])

    def beaten(self, mine, theirs):
        """Both lost in the gym, with teams of these levels, and the gym is the next step."""
        f = self.setup_game()
        f.flags[PRACTISED] = 'x'
        f.tide_story.update(accepted=True, met=True)
        f.life.bags[0]['bread'] = 3
        for seat, levels in enumerate((mine, theirs)):
            f.books[seat][0] = member('charmander', levels[0], TOWN)
            for level in levels[1:]:
                f.add_mon(seat, member('pichu', level, TOWN))
        f.begin_trial(0, 'tide', True)
        f.finish_trial(f.fights[0], 'B')
        f.results = [None, None]
        return f

    def beaten_goal(self, i):
        self.f.panel = [None, None]
        self.f.players[i].update(region=TOWN, pos=center(24, 31))
        return self.f.travel_view(i)['goal']

    def test_after_a_defeat_each_is_reminded_by_their_own_team(self):
        for away in (False, True):
            f = self.beaten((6, 5, 5), (2,))
            f.offline = [False, away]
            with self.subTest(away=away):
                self.assertNotIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])
                self.assertNotIn('还差一点', self.look(0, 'tide')['text'])
        f = self.beaten((6, 5, 5), (2,))
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(1)['hint'])
        self.assertIn('还差一点', self.look(1, 'tide')['text'])

    def test_the_reminder_ends_with_enough_levels_and_is_saved(self):
        def reminded(f):
            return [f.tide_untrained(i) for i in (0, 1)]
        f = self.beaten((2,), (5, 5, 4))
        self.assertEqual([True, True], reminded(f))
        back = self.save_and_restore()
        self.assertEqual([True, True], reminded(back))
        self.assertNotIn('lost', f.tide_state())
        f.add_mon(0, member('pichu', 2, TOWN))  # the label at the gym would still say strong
        f.books[1][2]['level'] = 5
        self.assertEqual([True, False], reminded(f))

    def test_with_a_badge_among_them_both_go_and_ask_coraline(self):
        """She tells it at once, so nobody is sent to the grass first; the reminder comes afterwards."""
        f = self.beaten((2,), (2,))
        f.seen[1]['tide'] = '胜利'
        for i in (0, 1):
            goal = self.beaten_goal(i)
            self.assertEqual('问问馆主海音', goal['name'])
            self.assertEqual([SPOTS['tide'][k] for k in 'zxy'], [goal[k] for k in 'zxy'])
            self.assertIn('去潮汐道馆问她', goal['hint'])
            self.assertNotIn('打一场', goal['hint'])
        self.assertIn('ask_dragon', [cmd for cmd, _ in self.look(0, 'tide')['buttons']])
        self.resolve(0, 'ask_dragon')
        self.assertTrue(f.tide_story['heard'])
        f.tide_story['choice'] = ['give', 'give']
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])

    def test_the_badge_of_the_friend_does_not_end_the_reminder(self):
        f = self.beaten((2,), (2,))
        f.tide_story.update(heard=True, choice=['give', 'give'])
        f.seen[1]['tide'] = '胜利'
        self.assertEqual([True, False], [f.tide_untrained(i) for i in (0, 1)])
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])  # Coraline and the journal agree
        self.assertIn('还差一点', self.look(0, 'tide')['text'])
        self.assertNotEqual('tide', self.beaten_goal(1)['id'])

    def test_an_older_save_keeps_the_reminder(self):
        for lost, wanted in (([1, None], [True, False]), ([None, 3], [False, True]), ([1, 3], [True, True]), ([True, 'x'], [False, False]), ('x', [False, False])):
            with self.subTest(lost=lost):
                f = self.beaten((2,), (5, 5, 4))

                def older(v):
                    del v['gymPractice']
                    v['tideStory']['lost'] = lost
                back = self.save_and_restore(older)
                self.assertEqual(wanted, [back.tide_untrained(i) for i in (0, 1)])
                self.game.field = back
                again = self.save_and_restore()
                self.assertEqual(wanted, [again.tide_untrained(i) for i in (0, 1)])

    def test_the_reminder_leads_to_the_grass_and_her_words_agree(self):
        for heard in (False, True):  # with the bread story open the same page asks about Ampharos
            f = self.beaten((2,), (6, 5, 5))
            f.tide_story.update(met=not heard, deferred=[heard, heard], accepted=not heard)
            goal = self.beaten_goal(0)
            near = gym_practice.around(TOWN, 44, 9)
            self.assertEqual(TOWN, goal['z'])
            self.assertIn((goal['x'], goal['y']), near)
            self.assertNotIn((self.beaten_goal(1)['x'], self.beaten_goal(1)['y']), near)
            for _ in range(2):  # also when she has given her advice already
                text = self.look(0, 'tide')['text']
                self.assertIn('又来啦', text)
                self.assertNotIn('正好', text)
            f.panel = [None, None]
            self.assertIn('正好', self.look(1, 'tide')['text'])

    def test_whoever_comes_back_does_not_walk_into_the_friend(self):
        """While a page is away its trainer follows; that walk ended in the very place of the friend."""
        p = SPOTS['lamplight']
        for orders in (((True, False), (False, True)), ((False, True), (False, False), (True, False)), ((True, True), (True, False))):
            for wait in range(1, 40, 3):
                f = self.setup_game()
                f.tide_story['accepted'] = True
                for i, dx in ((0, -1), (1, 1)):
                    f.players[i].update(region=TOWN, pos=center(p['x']+dx, p['y']))
                f.act(0, 'site', 'lamplight')
                for off in (*orders, (False, False)):
                    f.set_presence(list(off))
                    for _ in range(wait):
                        f.tick(.075)
                for _ in range(20):
                    f.tick(.075)
                self.assertGreater(dist(f.players[0]['pos'], f.players[1]['pos']), 14, (orders, wait))

    def test_a_crowded_leader_still_gets_the_companion_beside_them(self):
        f = self.setup_game()
        origin = center(24, 31)
        full = {(24+dx, 31+dy) for dx in range(-2, 3) for dy in range(-2, 3)}
        f.hides = lambda pos, z, walking=False: cell(pos) in full
        spot = f.companion_landing(origin, TOWN, 1)
        self.assertNotIn(cell(spot), full)
        self.assertLess(dist(spot, origin), 5*24)
        self.assertTrue(clear(spot, TOWN, f.walls(1, TOWN)))

    def test_the_companion_is_never_set_down_on_an_exit(self):
        f = self.setup_game()
        for z in range(len(GATES)):
            walls, exits = f.walls(1, z), {(g['x'], g['y']) for g in GATES[z]}
            for x, y in exits:
                for dx, dy in ((dx, dy) for dx in range(-3, 4) for dy in range(-3, 4)):
                    origin = center(x+dx, y+dy)
                    if (x+dx, y+dy) in exits or not clear(origin, z, walls):
                        continue
                    self.assertNotIn(cell(f.companion_landing(origin, z, 1)), exits, (z, x+dx, y+dy))

    def test_after_a_defeat_the_three_who_fight_count(self):
        """The label at the gym looks at them too; whoever has better ones on the bench only changes them."""
        f = self.beaten((3, 3, 5, 6, 6), (2,))
        goal = self.beaten_goal(0)
        self.assertRegex(goal['hint'], '换.*上场，就可以去道馆了')
        self.assertEqual([SPOTS['tide'][k] for k in 'zxy'], [goal[k] for k in 'zxy'])
        self.assertRegex(self.look(0, 'tide')['text'], '还差一点。换.*上场，再来一次')
        f.party[0] = [2, 3, 4, 0, 1]
        f.players[0]['slot'] = 2
        self.assertNotIn('上场，就', self.beaten_goal(0)['hint'])
        self.assertFalse(f.tide_untrained(0))

    def test_the_reminder_never_hides_the_story_and_ends_with_the_levels(self):
        f = self.beaten((2,), (2,))
        self.assertEqual('tide', self.beaten_goal(0)['id'])
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])
        for story, bread, goal in ((dict(accepted=False, met=False), 0, 'tide_quest'),
                                   (dict(accepted=True), 0, 'tide_bakery'),
                                   (dict(met=True, heard=True), 0, 'tide_bakery'),
                                   (dict(met=True, heard=True), 3, 'lamplight')):
            f.tide_story.update(story)
            f.life.bags[0]['bread'] = bread
            with self.subTest(goal=goal, story=story):
                self.assertEqual(goal, self.beaten_goal(0)['id'])
                self.assertNotIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])
        f.tide_story.update(heard=False)
        f.add_mon(0, member('pichu', 5, TOWN))
        f.add_mon(0, member('pichu', 5, TOWN))
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])
        f.books[0][0]['level'] = 5
        self.assertNotIn('都到 5 级再去道馆', self.beaten_goal(0)['hint'])
        self.assertIn('都到 5 级再去道馆', self.beaten_goal(1)['hint'])

    def test_the_winner_is_not_asked_again_on_the_spot(self):
        f = self.setup_game(solo=True)
        self.look(0, 'tide')
        self.resolve(0, 'fight')
        f.finish_trial(f.fights[0], 'A')
        f.results[0] = None
        z = f.players[0]['region']
        mine = lambda: next(s for s in f.spots_for(0, z) if s['id'] == 'tide_rematch')
        self.assertTrue(mine().get('wonNow'))
        f.players[0]['pos'][1] += 40
        self.assertFalse(mine().get('wonNow'))
        f.players[0]['pos'][1] -= 40
        self.assertFalse(mine().get('wonNow'), 'coming back they can ask at once')

    def test_the_first_goal_stays_on_uncle_qiao_indoors(self):
        """Uncle Qiao is indoors in the evening. After following the goal inside, it stays on him
        instead of jumping to the gym and back.
        """
        f = self.setup_game()
        f.books[1][0]['xp'] = 5  # one of them has won a battle
        self.assertEqual('tide_quest', f.goal(0)['id'])
        for z in range(OUTDOORS, OUTDOORS+len(ROOMS)):
            if ROOMS[z-OUTDOORS][0] == TOWN:
                f.players[0].update(region=z, pos=center(5, 6))
                self.assertEqual('tide_quest', f.goal(0)['id'], ROOMS[z-OUTDOORS][1])

    def test_nobody_cheers_in_their_sleep(self):
        """With the friend's controller on the table the line stood in a bubble over the one who slept."""
        f = self.setup_game(False)
        f.panel = [None, None]
        f.pressed_at = [f.now, f.now-AWAY-1]
        f.books[0][0]['xp'] = 5
        f.tick(.05)
        self.assertIn(PRACTISED, f.flags)
        self.assertIsNone(f.speech[1])
        self.assertEqual(WON_CALLED, f.speech[0][0])

    def test_the_first_victory_is_cheered_with_what_comes_next(self):
        """Uncle Qiao only calls while nobody has spoken to him."""
        for story, words in (({}, WON_CALLED), (dict(accepted=True), WON),
                             (dict(accepted=True, met=True), WON_ASK), (dict(met=True), WON_ASK),
                             (dict(accepted=True, met=True, heard=True), WON),
                             (dict(deferred=[True, True]), WON_GYM)):
            with self.subTest(story=story):
                f = self.setup_game(False)
                f.panel = [None, None]
                f.tide_story.update(story)
                f.tick(.05)
                self.assertNotIn(PRACTISED, f.flags)
                f.books[0][0]['xp'] = 5
                f.tick(.05)
                self.assertIn(PRACTISED, f.flags)
                self.assertEqual(words, f.speech[1][0])
        f = self.setup_game(False)
        f.life.offset += (21-f.life.hour(f.now)) % 24*HOUR
        for _ in range(900):
            f.tick(.05)
            if f.life.post(4)[0] != TOWN:
                break
        self.assertEqual(WON, f.tide_won_line(), 'he is at home')

    def test_an_old_save_is_not_cheered_for_a_victory_of_long_ago(self):
        f = self.setup_game(False)
        f.panel = [None, None]
        f.books[0][0]['xp'] = 5
        f.flags.pop(PRACTISED, None)
        f.speech = [None, None]
        back = self.save_and_restore()
        for _ in range(20):
            back.tick(.05)
        self.assertIn(PRACTISED, back.flags)
        self.assertNotIn(WON, str((back.speech[1] or [''])[0]))
        # Without a victory the mark stays away.
        f = self.setup_game(False)
        back = self.save_and_restore()
        back.panel = [None, None]
        back.tick(.05)
        self.assertNotIn(PRACTISED, back.flags)
        back.books[0][0]['xp'] = 5
        back.tick(.05)
        self.assertEqual(WON_CALLED, back.speech[1][0], 'the first one after loading is cheered')

    def test_declining_then_winning_the_gym_still_shows_the_way(self):
        """Refusing to help and winning the gym first: the goal points to Uncle Qiao again, and
        accepting then leads on to the meadow.
        """
        f = self.setup_game(solo=True)
        panel = self.look(0, 'tide_quest')
        f.act(0, 'resolve', [panel['ticket'], 'later'])
        self.assertIn('不急', f.actions(0)['text'], 'he answers')
        f.act(0, 'dismiss', None)
        self.assertEqual('tide_practice', f.goal(0)['id'])
        f.books[0][0]['xp'] = 5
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
                self.watch()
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
