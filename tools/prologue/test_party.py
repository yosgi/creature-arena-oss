"""队伍 / 电脑箱整理：服务端 manage() 的换位、换下、随行同步和防重放。"""
import unittest
from wild import Field
from encounter import member
from trials import active_slots


def field(extra=0,seat=0):
    f=Field([dict(partner=0),dict(partner=1)],False,seed=1)
    for n in range(1,extra+1):f.add_mon(seat,member('pichu',n,9))
    return f


class Party(unittest.TestCase):
    def assertSound(self,f,i=0):
        team=f.party[i]
        self.assertTrue(1<=len(team)<=6,team)
        self.assertEqual(len(set(team)),len(team),team)
        self.assertTrue(all(type(n) is int and 0<=n<len(f.books[i]) for n in team),team)
        p=f.players[i]
        self.assertEqual(p['slot'],team[0])
        self.assertEqual(p['lead'],f.books[i][team[0]]['form'])
        self.assertEqual(active_slots(f,i),team[:3])

    def test_swap_two_party_members(self):
        f=field(5)
        f.act(0,'team',['swap',4,1])
        self.assertEqual(f.party[0],[0,4,2,3,1,5])
        f.act(0,'team',['swap',0,5])
        self.assertEqual(f.party[0],[5,4,2,3,1,0])
        self.assertSound(f)

    def test_swap_rejects_bad_input(self):
        f=field(5)
        f.party[0].remove(5)
        before=f.party[0].copy()
        for v in (['swap',1,1],['swap',1,5],['swap',5,1],['swap',1],['swap',1,2,3,4],['swap',1,'2'],
                  ['swap',True,2],['swap',1,99],['swap',-1,2],['swap',None,None]):
            f.act(0,'team',v)
            self.assertEqual(f.party[0],before,v)
        self.assertSound(f)

    def test_follower_tracks_slot_zero(self):
        f=field(3)
        f.books[0][2]=member('pikachu',8,9)
        f.act(0,'team',['swap',2,0])
        self.assertEqual(f.players[0]['slot'],2)
        self.assertEqual(f.players[0]['lead'],'pikachu')
        f.act(0,'team',['box',2])
        self.assertEqual(f.players[0]['slot'],f.party[0][0])
        self.assertSound(f)

    def test_replace_moves_box_and_party_in_one_step(self):
        f=field(7)
        self.assertEqual(f.party[0],[0,1,2,3,4,5])
        f.act(0,'team',['in',6])
        self.assertEqual(f.party[0],[0,1,2,3,4,5])
        f.act(0,'team',['replace',6,2])
        self.assertEqual(f.party[0],[0,1,6,3,4,5])
        f.act(0,'team',['replace',2,0])
        self.assertEqual(f.party[0],[2,1,6,3,4,5])
        self.assertSound(f)

    def test_replace_rejects_bad_input(self):
        f=field(7)
        before=f.party[0].copy()
        for v in (['replace',1,2],['replace',6,7],['replace',6,6],['replace',6],['replace',6,99],
                  ['replace',6,'1'],['replace',7,False],['replace',6,2,3,4]):
            f.act(0,'team',v)
            self.assertEqual(f.party[0],before,v)
        self.assertSound(f)

    def test_replace_works_with_a_party_that_is_not_full(self):
        f=field(3)
        f.act(0,'team',['box',3])
        f.act(0,'team',['replace',3,1])
        self.assertEqual(f.party[0],[0,3,2])
        self.assertSound(f)

    def test_last_member_cannot_leave(self):
        f=field(1)
        f.act(0,'team',['box',1])
        f.act(0,'team',['box',0])
        self.assertEqual(f.party[0],[0])
        self.assertSound(f)

    def test_expected_party_blocks_replays(self):
        """客户端带上发出时看到的队伍：连点两下或旧面板发来的操作只执行一次。"""
        f=field(5)
        seen=f.party[0].copy()
        for _ in range(2):f.act(0,'team',['down',1,seen])
        self.assertEqual(f.party[0],[0,2,1,3,4,5])
        seen=f.party[0].copy()
        for _ in range(2):f.act(0,'team',['swap',0,5,seen])
        self.assertEqual(f.party[0],[5,2,1,3,4,0])
        seen=f.party[0].copy()
        f.act(0,'team',['box',4,seen])
        f.act(0,'team',['box',3,seen])
        self.assertEqual(f.party[0],[5,2,1,3,0])
        for bad in ('x',[5,2],None,{'a':1},[5,2,1,3,0,True]):
            f.act(0,'team',['box',3,bad])
        self.assertEqual(f.party[0],[5,2,1,3,0])
        f.act(0,'team',['box',3,[5,2,1,3,0]])
        self.assertEqual(f.party[0],[5,2,1,0])
        f.act(0,'team',['auto',[0]])
        self.assertEqual(f.party[0],[5,2,1,0])
        f.act(0,'team',['auto',[5,2,1,0]])
        self.assertEqual(sorted(f.party[0]),[0,1,2,3,4,5])
        auto=f.party[0].copy()
        f.act(0,'team',['auto',5])
        self.assertEqual(f.party[0],auto)
        self.assertSound(f)

    def test_seats_are_separate(self):
        f=field(3,seat=1)
        f.act(1,'team',['swap',0,3])
        self.assertEqual(f.party[1],[3,1,2,0])
        self.assertEqual(f.party[0],[0])
        self.assertSound(f,1)
        self.assertSound(f,0)

    def test_random_operations_keep_the_party_sound(self):
        import random
        f=field(9)
        rng=random.Random(4)
        ops=['up','down','box','in','lead','swap','replace','auto']
        for _ in range(3000):
            op=rng.choice(ops)
            if op=='auto':v=['auto']
            elif op in ('swap','replace'):v=[op,rng.randrange(-1,11),rng.randrange(-1,11)]
            else:v=[op,rng.randrange(-1,11)]
            if rng.random()<.3:v.append(f.party[0].copy() if rng.random()<.7 else [0])
            f.act(0,'team',v)
            self.assertSound(f)

    def test_load_repair_also_fixes_the_follower(self):
        f=field(3)
        f.party[0]=[9,2,2,1]
        f.players[0].update(slot=9,lead='nothing')
        f.clean_party()
        self.assertEqual(f.party[0],[2,1])
        self.assertSound(f)


if __name__=='__main__':
    unittest.main()
