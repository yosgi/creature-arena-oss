"""Names, signs over people and call marks are painted after everything that stands in the picture
(web/world/on_top.js), so no furniture, lamp or passer-by covers them."""
import json
import re
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).parents[1]/'web'
SETUP = """
const url=%s, T=await import(url+'world/on_top.js')
const said=[]
const canvas=()=>{ const kept=[]; let at='home'; return {globalAlpha:1,getTransform:()=>at,setTransform(m){at=m},
  save(){kept.push([at,this.globalAlpha])},restore(){[at,this.globalAlpha]=kept.pop()},say(s){said.push([s,at,this.globalAlpha])}} }
const c=canvas(), out=v=>console.log(JSON.stringify(v))
"""


def node(body):
    done = subprocess.run(['node', '--input-type=module', '-e', SETUP % json.dumps(WEB.as_uri()+'/')+body],
                          capture_output=True, text=True, timeout=30)
    if done.returncode:
        raise AssertionError(done.stderr[-1500:])
    return json.loads(done.stdout)


class OnTop(unittest.TestCase):
    def test_texts_come_after_everything_sorted_and_keep_transform_and_alpha(self):
        got = node("""
          T.begin(c)
          const objects=[[10,()=>{ c.say('person'); c.save(); c.setTransform('hop'); c.globalAlpha=.5; T.onTop(c,()=>c.say('name')); c.restore() }],
            [20,()=>c.say('wardrobe')],[126,()=>c.say('lamp')]]
          objects.forEach(o=>o[1]()); c.say('night'); T.paint(c); c.say('after')
          out(said)""")
        self.assertEqual([['person', 'home', 1], ['wardrobe', 'home', 1], ['lamp', 'home', 1], ['night', 'home', 1],
                          ['name', 'hop', .5], ['after', 'home', 1]], got)

    def test_the_name_of_a_trainer_lies_over_the_sign_of_a_resident(self):
        got = node("""
          T.begin(c); T.onTop(c,()=>c.say('1P'),true); T.onTop(c,()=>c.say('sign')); T.onTop(c,()=>c.say('2P'),true); T.paint(c)
          out(said.map(q=>q[0]))""")
        self.assertEqual(['sign', '1P', '2P'], got)

    def test_what_somebody_says_lies_over_the_names(self):
        got = node("""
          T.begin(c); T.onTop(c,()=>c.say('words'),T.SAYS); T.onTop(c,()=>c.say('1P'),T.NAMES); T.onTop(c,()=>c.say('sign')); T.paint(c)
          out(said.map(q=>q[0]))""")
        self.assertEqual(['sign', '1P', 'words'], got)
        for name in ('town.js', 'maps/north_wind_people.js'):
            text = (WEB/name).read_text(encoding='utf-8')
            self.assertRegex(text[text.index('function bubble('):], r'(?s)^.{0,1800}?SAYS\)', name)

    def test_what_cannot_wait_is_painted_at_once(self):
        got = node("""
          const other=canvas()
          T.onTop(c,()=>c.say('no view')); T.onTop(null,()=>c.say('no canvas'))
          T.begin(c); T.onTop(other,()=>other.say('other canvas'))
          T.onTop(c,()=>{ c.say('outer'); T.onTop(c,()=>c.say('inner')); c.say('outer end') })
          T.paint(c); T.paint(c); T.onTop(c,()=>c.say('view is over'))
          out(said.map(q=>q[0]))""")
        self.assertEqual(['no view', 'no canvas', 'other canvas', 'outer', 'inner', 'outer end', 'view is over'], got)

    def test_a_frame_that_broke_off_leaves_nothing_behind(self):
        got = node("""
          T.begin(c); T.onTop(c,()=>c.say('old')); T.begin(c); T.onTop(c,()=>{ throw Error('torn') })
          try { T.paint(c) } catch {}
          T.begin(c); T.onTop(c,()=>c.say('new')); T.paint(c)
          out(said)""")
        self.assertEqual([['new', 'home', 1]], got)

    def test_the_sign_of_a_resident_waits_for_the_furniture(self):
        got = node("""
          const L=await import(url+'life.js'), order=[]
          const art={hero:()=>order.push('person'),oval:()=>order.push('sign'),rect:()=>order.push('sign')}
          T.begin(c); const objects=[]
          L.residents(art,objects,[[1,'x',8,3,3,false,0,false]],0,0,()=>0,c)
          objects.push([999,()=>order.push('lamp')]); objects.forEach(o=>o[1]()); T.paint(c)
          out(order.filter((q,n)=>q!==order[n-1]))""")
        self.assertEqual(['person', 'lamp', 'sign'], got)

    def test_nobody_chats_where_a_scene_goes_on(self):
        got = node("""
          const L=await import(url+'life.js'), signs=[]
          let who=''
          const art={hero:(look)=>{ who=look },oval:()=>signs.push(who),rect:()=>{}}
          const objects=[]
          L.residents(art,objects,[[1,'x',8,3,3,false,0,false],[2,'y',9,30,3,true,0,false]],0,0,()=>0,c,()=>0,(u)=>u<200)
          objects.forEach(o=>o[1]())
          out(new Set(signs).size)""")
        self.assertEqual(1, got)
        view = (WEB/'world.js').read_text(encoding='utf-8')
        self.assertIn('(u,v)=>reading.some(', view)

    def test_the_view_paints_them_after_the_light_and_before_the_speech(self):
        view = (WEB/'world.js').read_text(encoding='utf-8')
        view = view[view.index('export function drawView('):]
        steps = ['beginTop(c)', 'objects.sort(', 'fx.lighting(', 'drawFocus(c,s,me,pos,t,R,co,target)\n', 'paintTop(c)',
                 'speakerMarks(', 'bond.draw(', 'actions.drawOverhead(']
        self.assertEqual(sorted(steps, key=view.index), steps)
        for step in ('beginTop(c)', 'paintTop(c)'):
            self.assertEqual(1, view.count(step), step)
        # Every name in the picture is handed over.
        for name in ("p.battling?tag + ' · '", "'{name} · 对战中'", "tr('挑战！')"):
            before = view[:view.index(name)]
            self.assertGreater(before.rindex('onTop(c,()=>{'), before.rindex('objects.push('), name)
        for path in WEB.glob('*.js'):
            for line in path.read_text(encoding='utf-8').splitlines():
                if re.search(r'art\.talking\) ?(callMark|calling)\(|calls\.has\(.*?\)\) call\(', line):
                    self.fail(f'{path.name}: a call mark is painted among the furniture: {line.strip()[:90]}')


if __name__ == '__main__':
    unittest.main()
