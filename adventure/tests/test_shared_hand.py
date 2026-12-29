"""Keys of the cards in the page when two play on one screen. Same rule as the pad layout in
battle: A switches, B is the shield, other cards use X / Y.
"""
import json
import subprocess
import unittest
from pathlib import Path

MODULE = Path(__file__).parents[1]/'web/shared-hand.js'

SCRIPT = """
const {SharedHand,faceKeys}=await import(%s)
const node=()=>({dataset:{},style:{},classList:{add(){}},setAttribute(){},append(){},remove(){},appendChild(){},replaceChildren(){},getContext:()=>({drawImage(){}})})
globalThis.document={createElement:node,createElementNS:()=>node(),body:{toggleAttribute(){}}}
const card=(id,kind)=>({id,kind,title:id,cost:1,targets:[{ok:true,target:{unit_id:'u'},name:'u'}]})
const S=card('shield','shield'),S2=card('shield2','shield'),W=card('swap','swap'),P=card('partner','partner'),Q=card('partner2','partner'),E=card('evolve','evolve'),L=card('sig','signature')
const names=(cards,page)=>{const r=faceKeys(cards,page);return [Object.fromEntries(Object.entries(r.keys).map(([k,c])=>[k,c.id])),r.pages]}
const play=(cards,...presses)=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  hand.update({id:'f',controls:{active:'u',energy:9,maxEnergy:10,roster:[],cards}},true,{appendChild(){}})
  for(const [p,nav] of presses)hand.input(p,nav)
  return [sent,hand.selection]
}
const shrink=()=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  const deal=cards=>hand.update({id:'f',controls:{active:'u',energy:9,maxEnergy:10,roster:[],cards}},true,{appendChild(){}})
  deal([P,Q,E]);hand.input({},'right');deal([P,Q]);deal([P,Q,S2,S]);hand.input({x:true})
  return sent
}
console.log(JSON.stringify({
  shrink:shrink(),
  all:names([S,P,W,L],0), order:names([W,L,P,S],0), none:names([P,L],0), more:[names([S,P,W,Q,E,S2],0),names([S,P,W,Q,E,S2],1),names([S,P],5)],
  a:play([S,P,W,L],[{a:true}]), b:play([S,P,W,L],[{b:true}]), x:play([S,P,W,L],[{x:true}]), lb:play([S,P,W,L],[{lb:true}]),
  empty:play([P],[{a:true}],[{b:true}]), swap:play([S,P,W],[{a:true}],[{a:true}]), back:play([S,P,W],[{a:true}],[{b:true}]),
  turned:play([S,P,W,Q,E],[{},'right'],[{x:true}]), around:play([S,P,W,Q,E],[{},'right'],[{},'right'],[{x:true}]),
}))
"""


class SharedHandKeys(unittest.TestCase):
    def test_keys_follow_the_kind_of_card(self):
        out = subprocess.run(['node', '--input-type=module', '-e', SCRIPT % json.dumps(MODULE.resolve().as_uri())],
                             capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        r = json.loads(out.stdout)
        self.assertEqual([{'a': 'swap', 'b': 'shield', 'x': 'partner'}, 1], r['all'])
        self.assertEqual(r['all'], r['order'])
        self.assertEqual([{'x': 'partner'}, 1], r['none'])
        self.assertEqual([[{'a': 'swap', 'b': 'shield', 'x': 'partner', 'y': 'partner2'}, 2],
                          [{'a': 'swap', 'b': 'shield', 'x': 'evolve', 'y': 'shield2'}, 2],
                          [{'b': 'shield', 'x': 'partner'}, 1]], r['more'])
        self.assertEqual([[], 'swap'], r['a'])
        self.assertEqual([['shield'], None], r['b'])
        self.assertEqual([['partner'], None], r['x'])
        self.assertEqual([['sig'], None], r['lb'])
        self.assertEqual([[], None], r['empty'])
        self.assertEqual([['swap'], None], r['swap'])
        self.assertEqual([[], None], r['back'])
        self.assertEqual([['evolve'], None], r['turned'])
        self.assertEqual([['partner'], None], r['around'])
        self.assertEqual(['partner'], r['shrink'])

    def test_a_picture_that_comes_late_fills_every_square(self):
        """A creature that came in second had an empty square for the whole battle, and one failed load was final."""
        script = """
          const {SharedHand}=await import(%s)
          const node=tag=>({tag,drawn:0,kids:[],dataset:{},style:{},classList:{add(){}},setAttribute(){},append(...a){this.kids.push(...a)},remove(){},appendChild(){},
            replaceChildren(...a){this.kids=a},getContext(){return {drawImage:()=>{this.drawn++}}}})
          globalThis.document={createElement:node,createElementNS:()=>node(),body:{toggleAttribute(){}}}
          const here=new Set(), jobs=[]
          const hand=new SharedHand(()=>{},0,{paint:(c,k)=>here.has(k),load:k=>new Promise((ok,no)=>jobs.push([k,ok,no]))})
          const unit=form=>({form,hp:5,max_hp:9})
          const frame=(form,elapsed)=>({id:'f',side:'player',state:{elapsed,active:{player:'p',opponent:'o'},side_teams:{},teams:{player:['p'],opponent:['o']},units:{p:unit('x'),o:unit(form)}}})
          const square=()=>hand.infoRows[0].row.kids.find(k=>k.tag==='canvas').drawn
          const settle=()=>new Promise(r=>setTimeout(r)), out=[]
          hand.renderInfo(frame('late',1)); out.push(square())
          here.add('late'); jobs.shift()[1](); await settle(); hand.renderInfo(frame('late',2)); out.push(square())
          hand.renderInfo(frame('lost',3)); jobs.shift()[2](Error('no net')); await settle(); out.push(square())
          here.add('lost'); hand.renderInfo(frame('late',4)); hand.renderInfo(frame('lost',5)); out.push(square())
          console.log(JSON.stringify([out,jobs.length]))
        """ % json.dumps(MODULE.resolve().as_uri())
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        self.assertEqual([[0, 1, 0, 1], 0], json.loads(out.stdout))


class BigBattlefield(unittest.TestCase):
    """The enlarged battlefield: which layout each screen shape gets, whose hand is in the left
    column, and cropping that agrees in all three places.
    """
    def run_node(self, body):
        script = 'const m=await import(%s);console.log(JSON.stringify(%s))' % (json.dumps(MODULE.resolve().as_uri()), body)
        out = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        return json.loads(out.stdout)

    def test_shape_follows_the_screen(self):
        sizes = [(1280, 720), (1024, 768), (844, 390), (640, 720), (960, 1080), (390, 844), (768, 1100)]
        self.assertEqual(['side', 'side', 'side', 'stack', 'stack', '', ''],
                         self.run_node('%s.map(s=>m.battleShape(...s))' % json.dumps(sizes)))

    def test_sides_put_foes_first_and_leave_me_out(self):
        unit = lambda form, hp: dict(form=form, hp=hp, max_hp=10)
        frame = dict(side='player', state=dict(
            elapsed=61.2, active=dict(player='p0', a2='a1', opponent='o1'),
            side_teams=dict(player='A', a2='A', opponent='B'),
            teams=dict(player=['p0'], a2=['a0', 'a1'], opponent=['o0', 'o1']),
            units=dict(p0=unit('x', 5), a0=unit('y', 0), a1=unit('z', 7), o0=unit('q', 0), o1=unit('w', 3))))
        sides, clock = self.run_node('[m.battleSides(%s),m.clock({elapsed:61.2})]' % json.dumps(frame))
        self.assertEqual([('w', False, 1, 2), ('z', True, 1, 2)],
                         [(s['mon']['form'], s['ally'], s['alive'], s['total']) for s in sides])
        self.assertEqual('6:59', clock)

    def test_clock_matches_the_battle_rules(self):
        config = json.loads((MODULE.parents[2]/'data/battle_config.json').read_text())
        self.assertIn('"match_time_limit": %.1f' % self.run_node('m.MATCH_SECONDS'), json.dumps(config))

    def test_the_visible_band_is_the_same_everywhere(self):
        web = MODULE.parent
        self.assertIn('FIELD_TOP = 90, FIELD_END = 968', (web/'couch.js').read_text())
        self.assertIn('inset(%.2f%% 0 %.3f%% round 8px)' % (90/12.8, (1280-968)/12.8), (web/'css/battle.css').read_text())
        self.assertIn('aspect-ratio:720/878', (web/'couch.html').read_text())


if __name__ == '__main__':
    unittest.main()
