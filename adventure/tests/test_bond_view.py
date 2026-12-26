"""The friend on the action button and the speech bubbles in the browser (web/field/mate.js,
web/world/bond.js)."""
import json
import shutil
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'web'


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class BondView(unittest.TestCase):
    def run_node(self, body):
        script = ("const m=await import(%s); const b=await import(%s);const out=x=>console.log(JSON.stringify(x));%s"
                  % (json.dumps((WEB / 'field/mate.js').as_uri()), json.dumps((WEB / 'world/bond.js').as_uri()), body))
        done = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual('', done.stderr)
        return json.loads(done.stdout)

    PICK = """
      const near={near:true}, go=(r,o,t)=>{const f=m.pickMate(r,{b:near,me:0,name:'阿南',moving:false,busy:false,...o},t); return [r.primary||'',r.chip||'',f&&f.label]}
    """

    def test_friend_is_only_offered_on_an_empty_button_after_standing(self):
        self.assertEqual([
            ['', '', None], ['', '', None], ['mate', '', '找阿南'], ['challenge', '', None], ['', '', None], ['', '', None],
        ], self.run_node(self.PICK + """
          out([go({},{moving:true},1000), go({},{},1700), go({},{},2000), go({primary:'challenge'},{},2100),
            go({},{busy:true},2200), go({},{b:{near:false}},9000)])"""))

    def test_whoever_stands_still_beside_the_friend_always_gets_the_button(self):
        """Looking elsewhere or with somebody else close by it takes a little longer; what is in reach comes first."""
        self.assertEqual(['', 'mate', '', 'mate', '', 'mate', 'interact', ''], self.run_node(self.PICK + """
          const at=(o,t,r={})=>go(r,o,t)[0], walk=t=>at({moving:true},t)
          out([[walk(1000),at({facing:false},2500)][1], at({facing:false},2700), [walk(5000),at({around:true},6500)][1], at({around:true},6700),
            [walk(9000),at({facing:false,around:true},10500)][1], at({facing:false,around:true},10700),
            at({facing:false},20000,{primary:'interact'}), at({busy:true},30000)])"""))

    def test_a_key_pressed_again_and_again_never_opens_the_friend(self):
        """What it was pressed for has just gone: a talk, Snorlax, somebody who walked on."""
        self.assertEqual([
            ['interact', '', None], ['', '', None], ['', '', None], ['mate', '', '找阿南'], ['', '', None], ['mate', '', '找阿南'],
        ], self.run_node(self.PICK + """
          out([go({primary:'interact'},{},5000), go({},{},5300), (m.missed(5600), go({},{},6400)), go({},{},6500),
            (m.missed(7000), go({},{},7100)), go({},{},7900)])"""))

    def test_a_scene_and_the_moment_after_it_stay_in_view(self):
        self.assertEqual([
            ['', '', None], ['', '', None], ['', '', None], ['mate', '', '找阿南'], ['mate', '', '击掌！'],
        ], self.run_node(self.PICK + """
          out([go({},{scene:true},20000), go({},{scene:true},25000), go({},{},26700), go({},{},26800),
            go({},{scene:true,b:{near:true,offer:{by:1,id:4,kind:'five'}}},27000)])"""))

    def test_the_scene_reaches_the_button(self):
        dock = (WEB / 'field/action_dock.js').read_text(encoding='utf-8')
        self.assertIn('scene:!!a.trip?.hush?.[me]', dock)

    def test_the_starter_was_the_first_partner(self):
        """The card of the second one in the book must not claim to be the first partner of all."""
        card = (WEB / 'field/reward.js').read_text(encoding='utf-8')
        self.assertIn('first=count===2', card)
        self.assertIn('第一个加入的新伙伴！', card)
        self.assertNotIn('你的第一只伙伴', card)

    def test_an_invitation_never_pushes_another_action_away(self):
        self.assertEqual([
            ['mate', '', '击掌！'], ['challenge', 'mate', '击掌！'], ['interact', 'throw', None], ['', '', None],
        ], self.run_node(self.PICK + """
          const asked={b:{near:true,offer:{id:4,by:1,kind:'five'}},moving:true}, own={b:{near:true,offer:{id:5,by:0,kind:'five'}}}
          out([go({},asked,1), go({primary:'challenge',chip:'ride'},asked,1), go({primary:'interact',chip:'throw'},asked,1), go({},own,9000)])"""))

    def test_steps_for_the_amount(self):
        self.assertEqual([[-1, 1], [-5, -1, 1, 5], [-10, -1, 1, 10]], self.run_node('out([3,12,400].map(m.steps))'))

    def test_bubbles_of_neighbours_do_not_overlap_and_stay_in_view(self):
        boxes = self.run_node("""
          const view={x:0,y:0,w:640,h:400}
          out([b.placeBubble(300,200,120,30,-1,view), b.placeBubble(330,200,120,30,1,view), b.placeBubble(10,12,120,30,-1,view), b.placeBubble(636,200,120,30,1,view)])""")
        self.assertLessEqual(boxes[0][0] + 120, boxes[1][0])
        for x, y in boxes:
            self.assertTrue(4 <= x <= 516 and y >= 4)

    def test_a_bubble_high_above_somebody_in_between_points_at_the_one_who_speaks(self):
        """The usual tail ends right under the box; from far up it would point at whoever stands in between."""
        near, below, far, right = self.run_node("""
          out([b.tailOf(200,120,196,260,204,false), b.tailOf(200,120,240,260,204,true),
               b.tailOf(200,120,150,310,204,false), b.tailOf(200,120,150,210,204,false)])""")
        self.assertIsNone(near)
        self.assertIsNone(below)
        for (start, _, end), x in ((far, 310), (right, 210)):
            self.assertTrue(200 < start[0] < 320 and start[1] < 150)  # it grows out of the box
            self.assertLess(abs(end[0]-x), 10)
            self.assertLess(abs(end[1]-204), 6)
        self.assertLess(far[1][0], 310)  # it bends to the side with more of the box
        self.assertGreater(right[1][0], 210)

    def test_the_count_of_a_race_keeps_off_the_upper_edge(self):
        got = self.run_node('''
          const c=new Proxy({},{get:(o,k)=>k==='measureText'?t=>({width:t.length*9}):o[k]??(()=>{}),set:(o,k,v)=>(o[k]=v,true)})
          const view={x:0,y:100,w:640,h:400}, ys=[]
          let y=0
          c.translate=(u,v)=>{y=v}
          c.strokeText=t=>{if(t==='2'||t==='跑！')ys.push([t,y])}
          const frame=(feet,wait)=>b.draw({},c,{scene:{trip:{bond:{race:[300,300,wait]}}}},{pos:[[200,feet],[224,feet]],me:0,names:[true,true],view,t:1,big:false,room:null})
          frame(300,1.5); frame(130,1.5); frame(130,-.1)
          out(ys)''')
        self.assertEqual([['2', 242], ['2', 134], ['跑！', 134]], got)

    def test_one_bubble_over_one_head(self):
        got = self.run_node('''
          const L=await import(%s)
          const c=new Proxy({},{get:(o,k)=>k==='measureText'?t=>({width:t.length*9}):o[k]??(()=>{}),set:(o,k,v)=>(o[k]=v,true)})
          const view={x:0,y:0,w:640,h:400}, says=[], s={scene:{trip:{bond:{say:[['这里的风好大！',1,'say'],['是啊！',2,'say']]}}}}
          c.fillText=t=>says.push(t)
          // the story speaks from the head of the trainer at (x, 200)
          const frame=(t,story)=>{ says.length=0; L.begin(0,0,view,t,[]); if(story) b.bubble(c,story[0],story[1],'它听见了！',0,view,9.5,1,'#fff',200)
            b.draw({},c,s,{pos:[[200,200],[212,200]],me:0,names:[true,true],lift:[0,0],view,t,big:false}); return says.join('') }
          out([frame(1),frame(2,[200,164]),frame(3,[400,164]),frame(4)])''' % json.dumps((WEB / 'world/labels.js').as_uri()))
        both = '这里的风好大！是啊！'  # two trainers close together never silence each other
        self.assertEqual([both, '它听见了！是啊！', '它听见了！'+both, both], got)
        world = (WEB / 'world.js').read_text(encoding='utf-8')
        self.assertLess(world.index('words?.()'), world.index('bond.draw('))
        self.assertLess(world.index('egg.draw('), world.index('bond.draw('))

    def test_long_lines_are_broken_without_losing_text(self):
        rows = self.run_node("""
          const c={measureText:t=>({width:[...t].reduce((n,x)=>n+(x>'\\u2fff'?10:5),0)})}
          out([b.rowsOf(c,'有朵云长得像呆呆兽，我多看了一会儿。',10,115).rows, b.rowsOf(c,'I saw a cloud shaped like a Slowpoke. I had to look twice.',10,160).rows])""")
        self.assertEqual('有朵云长得像呆呆兽，我多看了一会儿。', ''.join(rows[0]))
        self.assertEqual('I saw a cloud shaped like a Slowpoke. I had to look twice.', ' '.join(rows[1]))
        self.assertTrue(all(row[0] not in '，。' for row in rows[0]))
        self.assertGreaterEqual(len(rows[0]), 2)


if __name__ == '__main__':
    unittest.main()
