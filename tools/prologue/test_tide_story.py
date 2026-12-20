import unittest
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
import saves
from rooms import Room

from regions import TOWN, Z, center, GATES, clear
from journey import SPOTS
from session import Adventure


class TideStoryTest(unittest.TestCase):
    def setup_game(self, solo=False):
        g = Adventure()
        g.players[0]['name'] = '甲'
        g.players[1]['name'] = '乙'
        g.solo = solo
        g.open_picker()
        g.choose(0,[0])
        if not solo:
            g.choose(1,[1])
        self.game = g
        self.f = g.field
        for i in ([0] if solo else [0,1]):
            self.resolve(i,'continue')
        return self.f

    def look(self, i, key):
        if key=='tide_quest':
            f=self.f
            z,x,y=f.life.post(4)
            f.players[i].update(region=z,pos=center(x,y))
            f.life.speak(f,i,4,False)
            return f.actions(i)
        s = SPOTS[key]
        self.f.players[i].update(region=s['z'], pos=center(s['x'],s['y']))
        self.f.act(i,'site',key)
        return self.f.actions(i)

    def resolve(self, i, cmd):
        f=self.f
        panel=f.actions(i)
        self.assertIn(cmd,[k for k,_ in panel['buttons']])
        f.act(i,'resolve',[panel['ticket'],cmd])

    def accept(self, i):
        self.look(i,'tide_quest')
        self.resolve(i,'accept')

    def buy(self, i):
        self.f.players[i].update(region=Z('room.bakery'),pos=center(5,3))
        self.f.life.speak(self.f,i,3,True)
        for _ in range(3):
            panel=self.f.life.talk[i]
            row=next(n for n,r in enumerate(panel['offers']) if r[:3]==['bread',1,9])
            self.f.act(i,'buy',[panel['id'],row])
        self.f.act(i,'bye',None)

    def meet_and_reveal(self, i=0):
        self.look(i,'lamplight')
        self.resolve(i,'meet_dragon')
        self.f.seen[i]['tide']='胜利'
        self.look(i,'tide_rematch')
        self.resolve(i,'ask_dragon')
        self.resolve(i,'continue')

    def test_personal_choice_and_actual_shop_consumption(self):
        f=self.setup_game()
        self.accept(0)
        self.assertTrue(f.tide_story['accepted'])
        for i in (0,1):
            self.assertEqual(f.life.coins[i],60)
            self.buy(i)
            self.assertEqual(f.life.coins[i],33)
            self.assertEqual(f.life.bags[i]['bread'],3)
        self.look(0,'tide_quest')
        self.assertNotIn('accept',[k for k,_ in f.actions(0)['buttons']])
        self.look(1,'tide_quest')
        self.assertNotIn('accept',[k for k,_ in f.actions(1)['buttons']])
        self.assertEqual(f.life.coins,[33,33])
        self.meet_and_reveal()
        self.assertTrue(f.tide_story['heard'])
        self.look(0,'lamplight')
        self.resolve(0,'keep_bread')
        self.assertEqual(f.life.bags[0]['bread'],3)
        self.assertNotIn('fisher',f.life.wardrobe[0])
        self.look(1,'lamplight')
        self.resolve(1,'give_bread')
        self.assertEqual(f.life.bags[1]['bread'],0)
        self.assertEqual(f.life.wardrobe[1].count('fisher'),1)
        self.assertEqual(f.tide_story['choice'],['keep','give'])
        self.assertIn('已经肯吃东西',self.look(0,'lamplight')['text'])
        self.assertNotIn('give_bread',[k for k,_ in self.look(1,'lamplight')['buttons']])

    def test_solo_no_duplicate_and_insufficient_stock(self):
        f=self.setup_game(solo=True)
        self.accept(0)
        self.meet_and_reveal()
        self.look(0,'lamplight')
        self.assertNotIn('give_bread',[k for k,_ in f.actions(0)['buttons']])
        f.life.bags[0]['bread']=3
        panel=self.look(0,'lamplight')
        f.act(0,'resolve',[panel['ticket'],'give_bread'])
        f.act(0,'resolve',[panel['ticket'],'give_bread'])
        self.assertEqual(f.life.bags[0]['bread'],0)
        self.assertEqual(f.life.wardrobe[0].count('fisher'),1)
        self.assertEqual(f.life.coins[1],30)
        saved=deepcopy(f.tide_state())
        f.load_tide_story(saved)
        self.assertEqual(f.tide_state(),saved)
        self.assertNotIn('give_bread',[k for k,_ in self.look(0,'lamplight')['buttons']])

    def test_gym_victory_unlocks_shared_reveal_and_real_save_restore(self):
        f=self.setup_game()
        self.accept(0)
        self.buy(0)
        self.look(0,'lamplight')
        self.resolve(0,'meet_dragon')
        f.begin_trial(0,'tide',False)
        f.finish_trial(f.fights[0],'A')
        self.assertTrue(f.tide_story['heard'])
        self.assertTrue(f.results[0]['tideStory'])
        f.close_result(0)
        self.assertEqual(f.actions(0)['id'],'tide_reveal')
        self.resolve(0,'continue')
        self.look(0,'lamplight')
        self.resolve(0,'give_bread')
        with TemporaryDirectory() as folder:
            room=Room()
            room.game=self.game
            room.tokens=['owner','guest']
            room.path=Path(folder)/'game.gz'
            saves.checkpoint(room)
            restored=Room()
            restored.path=room.path
            self.assertTrue(saves.restore(restored,'owner'))
            saved=restored.game.field
            self.assertEqual(saved.tide_story['choice'],['give',None])
            self.assertTrue(saved.tide_story['heard'])
            self.assertEqual(saved.life.bags[0]['bread'],0)
            self.assertEqual(saved.life.wardrobe[0].count('fisher'),1)
            spot=next(s for s in saved.trip_view(0)['spots'] if s['id']=='lamplight')
            self.assertTrue(spot['fed'])

    def test_both_choices_can_give_or_keep(self):
        for choices in (('give','give'),('keep','keep'),('give','keep')):
            with self.subTest(choices=choices):
                f=self.setup_game()
                self.accept(1)
                for i in (0,1):
                    self.buy(i)
                self.meet_and_reveal()
                for i, choice in enumerate(choices):
                    self.look(i,'lamplight')
                    self.resolve(i,'give_bread' if choice=='give' else 'keep_bread')
                    self.assertEqual(f.life.bags[i]['bread'],0 if choice=='give' else 3)
                    self.assertEqual('fisher' in f.life.wardrobe[i],choice=='give')
                self.assertEqual(f.tide_story['choice'],list(choices))
                self.assertEqual(next(s for s in f.trip_view(1)['spots'] if s['id']=='lamplight')['fed'],'give' in choices)

    def test_shared_acceptance_rejects_stale_second_click(self):
        f=self.setup_game()
        p0=self.look(0,'tide_quest')
        p1=self.look(1,'tide_quest')
        f.act(0,'resolve',[p0['ticket'],'accept'])
        f.act(1,'resolve',[p1['ticket'],'accept'])
        self.assertTrue(f.tide_story['accepted'])
        self.assertEqual(f.life.coins,[60,60])
        self.assertEqual(f.goal(0)['id'],'tide_bakery')
        self.assertEqual(f.goal(1)['id'],'tide_bakery')

    def test_snorlax_physically_blocks_gate_and_flute_opens_it(self):
        f=self.setup_game()
        meadow,ranch=Z('windmill_meadow'),Z('ranch')
        gate=next(g for g in GATES[meadow] if g['to']==ranch)
        road=SPOTS['road']
        self.assertEqual((road['x'],road['y']),(gate['x'],gate['y']))
        f.players[0].update(region=meadow,pos=center(gate['x']-1,gate['y']))
        self.assertFalse(clear(center(gate['x'],gate['y']),meadow,f.walls(0,meadow)))
        f.cross(0,gate)
        self.assertEqual(f.players[0]['region'],meadow)
        f.act(0,'interact',GATES[meadow].index(gate))
        self.assertEqual(f.actions(0)['id'],'road')
        self.assertIn('一只卡比兽',f.actions(0)['text'])
        self.look(0,'flute')
        self.resolve(0,'help')
        self.look(0,'road')
        self.resolve(0,'help')
        self.assertEqual(f.flags['road_method'],'flute')
        self.assertTrue(clear(center(gate['x'],gate['y']),meadow,f.walls(1,meadow)))
        self.assertTrue(f.open_track('road'))
        self.assertEqual(f.actions(0)['id'],'meadow_result')
        self.resolve(0,'continue')
        f.cross(0,gate)
        self.assertEqual(f.players[0]['region'],ranch)

    def test_snorlax_bread_consumption_and_duplicate_rejection(self):
        f=self.setup_game()
        f.life.bags[0]['bread']=1
        f.life.bags[1]['bread']=1
        a=self.look(0,'road')
        b=self.look(1,'road')
        f.act(0,'resolve',[a['ticket'],'snack'])
        f.act(1,'resolve',[b['ticket'],'snack'])
        self.assertEqual(f.flags['road_method'],'bread')
        self.assertEqual(f.life.bags[0]['bread'],0)
        self.assertEqual(f.life.bags[1]['bread'],1)

    def test_snorlax_battle_win_is_required_to_open_road(self):
        f=self.setup_game(solo=True)
        self.look(0,'road')
        f.begin_trial(0,'road',False)
        f.finish_trial(f.fights[0],'B')
        self.assertNotIn('road',f.flags)
        f.close_result(0)
        f.begin_trial(0,'road',False)
        f.finish_trial(f.fights[0],'A')
        self.assertEqual(f.flags['road_method'],'fight')
        f.close_result(0)
        self.assertEqual(f.actions(0)['id'],'meadow_result')
        self.assertTrue(f.open_track('road'))
