"""The whole picture as the couch draws it (tests/picture.py): which half writes what."""
import unittest

from picture import draw, game

HINTS = """
  const prompts=['F 坐下\\n长椅','K 看看\\n木桩'], says=who=>who.map(q=>q.map(x=>x[0]).filter(x=>['长椅','木桩','甲在说','乙在说','远处的人在说'].includes(x)).sort())
"""


class Couch(unittest.TestCase):
    def talk(self):
        g = game()
        f = g.field
        f.speech[:] = [['甲在说', 1, f.now+30, None], ['乙在说', 2, f.now+30, None]]
        return g

    def test_one_picture_says_everything_in_both_layers_and_a_split_one_each_in_its_half(self):
        both = ['乙在说', '木桩', '甲在说', '长椅']
        got = draw(self.talk(), HINTS+"""
          const at=[600,400]
          out([[0,0],[.3,0],[0,-.7],[.6,.6],[1.5,0],[60,0],[0,60],[400,0],[0,300],[-300,200]].map(([u,v])=>says(couch([at,[at[0]+u,at[1]+v]],{prompts}))))""")
        self.assertEqual([[both, both]]*7+[[['甲在说', '长椅'], ['乙在说', '木桩']]]*3, got)

    def test_both_layers_of_one_picture_write_at_the_same_place(self):
        got = draw(self.talk(), HINTS+"""
          const bad=[]
          for(let n=0;n<200;n++){const a=[600+n*.37,400+n*.21], [p,q]=couch([a,[a[0]+Math.sin(n)*90,a[1]+Math.cos(n*.7)*50]],{prompts},1)
            if(JSON.stringify(p)!==JSON.stringify(q))bad.push(n)}
          out(bad)""")
        self.assertEqual([], got)

    def test_a_hint_leaves_room_for_what_its_trainer_says(self):
        # Large interface, on a bench, one above the other: the bench leaves no room above.
        got = draw(self.talk(), HINTS+"""
          document.documentElement.classList.contains=k=>k==='big-text'
          const controls=v=>[[0,0,70,110],[250,0,320,110]].map(([a,b,d,e])=>[v.x+a,v.y+b,v.x+d,v.y+e])
          const x=7*24+12, y=8*24+30, size=[320,180], focus=[{pick:{id:{play:'bench'},at:[7,8]}},null], over=[]
          for(const dx of [0,60,200]) for(const dy of [150,264,400]) {
            const at=[[x+240*(dx>0),y],[x+240*(dx>0)+dx,y+dy]]
            couch(at,{prompts,controls,focus,size},40)
            const own=couch(at,{prompts,controls,focus,size},1)[0], find=w=>own.find(q=>q[0]===w), hint=find('长椅'), say=find('甲在说')
            if(Math.abs(hint[2]-say[2])<20 && Math.abs(hint[1]-say[1])<60) over.push([dx,dy,hint,say])
          }
          out(over)""")
        self.assertEqual([], got)

    def test_after_a_walk_apart_both_layers_agree_again(self):
        got = draw(self.talk(), HINTS+"""
          const bad=[]; let whole=0
          for(let n=0;n<=360;n++){const d=20+Math.abs(180-n)*2, a=[600,400], b=[600+d,400+d*.3], [p,q]=couch([a,b],{prompts,focus:[null,null]},1)
            if(says([p])[0].length>3 && ++whole && JSON.stringify(p)!==JSON.stringify(q))bad.push(n)}
          out([bad,whole>50])""")
        self.assertEqual([[], True], got)

    def test_a_line_of_an_egg_scene_is_never_lost(self):
        def scene(data):
            for view in data['view']:
                view['scene']['trip']['eggs']['scene'] = dict(id=1, sounds=[], says=[[1, 'x', '远处的人在说', None]],
                                                              cast=dict(x=dict(at=[0, 0], look=3, face=0)))
        got = draw(game(), HINTS+"""
          const at=[[600,400],[1000,400]], egg=(x,y)=>{for(const v of D.view)v.scene.trip.eggs.scene.cast.x.at=[x,y];return says(couch(at)).map(q=>q.length)}
          out([egg(560,420),egg(1040,420),egg(600,800),egg(800,400),egg(100,400)])""", scene)
        # beside the first, beside the second, in neither half (three times)
        self.assertEqual([[1, 0], [0, 1], [1, 1], [1, 1], [1, 1]], got)
