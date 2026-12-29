"""Keys of the cards in the page when two play on one screen. Same rule as the pad layout in
battle: A switches, B is the shield, other cards use X / Y.
"""
import json
import re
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
const TEAM=[{id:'o',name:'o',hp:9,maxHp:9,active:true},{id:'u',name:'u',hp:9,maxHp:9}]
const names=(cards,page)=>{const r=faceKeys(cards,page);return [Object.fromEntries(Object.entries(r.keys).map(([k,c])=>[k,c.id])),r.pages]}
const play=(cards,...presses)=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  hand.update({id:'f',controls:{active:'o',energy:9,maxEnergy:10,roster:TEAM,cards}},true,{appendChild(){}})
  for(const [p,nav] of presses)hand.input(p,nav)
  return sent
}
const shrink=()=>{
  const sent=[],hand=new SharedHand((a,v)=>sent.push(v.card_id),1,{paint:()=>true,load:async()=>{}})
  const deal=cards=>hand.update({id:'f',controls:{active:'u',energy:9,maxEnergy:10,roster:[],cards}},true,{appendChild(){}})
  deal([P,Q,E]);hand.turn(1);deal([P,Q]);deal([P,Q,S2,S]);hand.input({x:true})
  return sent
}
console.log(JSON.stringify({
  shrink:shrink(),
  all:names([S,P,W,L],0), order:names([W,L,P,S],0), none:names([P,L],0), more:[names([S,P,W,Q,E,S2],0),names([S,P,W,Q,E,S2],1),names([S,P],5)],
  a:play([S,P,W,L],[{a:true}]), b:play([S,P,W,L],[{b:true}]), x:play([S,P,W,L],[{x:true}]), lb:play([S,P,W,L],[{lb:true}]),
  empty:play([P],[{a:true}],[{b:true}]), twice:play([S,P,W],[{a:true}],[{b:true}]),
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
        # One press each; the switch asks nothing any more (SharedHand.choose).
        self.assertEqual(['swap'], r['a'])
        self.assertEqual(['shield'], r['b'])
        self.assertEqual(['partner'], r['x'])
        self.assertEqual(['sig'], r['lb'])
        self.assertEqual([], r['empty'])
        self.assertEqual(['swap', 'shield'], r['twice'])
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


PRE = """
const {SharedHand,NextUp}=await import(%s)
let now=0, timers=[]; const sent=[]
globalThis.performance={now:()=>now}
globalThis.setTimeout=(f,ms)=>timers.push({f,at:now+ms}); globalThis.clearTimeout=n=>{ if(timers[n-1])timers[n-1].f=null }
const pass=ms=>{ now+=ms; for(const t of timers) if(t.f&&t.at<=now){ const f=t.f; t.f=null; f() } }
class Node { constructor(tag){ this.tag=tag; this.kids=[]; this.dataset={}; this.style={}; this.className=''; this.classList={add:c=>{this.className+=' '+c},remove(){}} }
  setAttribute(k,v){this[k]=v} append(...a){this.kids.push(...a)} appendChild(a){this.kids.push(a)} remove(){} replaceChildren(...a){this.kids=a} getContext(){return {drawImage(){}}}
  all(){return [this,...this.kids.flatMap(k=>k.all?.()||[])]} get text(){return this.all().map(n=>n.textContent||'').join(' ')} }
globalThis.document={createElement:t=>new Node(t),createElementNS:(_,t)=>new Node(t),body:{toggleAttribute(){}}}
const mon=(id,more={})=>({id,name:'N'+id,form:id,hp:9,maxHp:9,...more})
const open=()=>new SharedHand((a,v,k)=>sent.push(a==='next'?['next',v.fight,v.unit,v.n]:[k,v.target.unit_id]),0,{paint:()=>true,load:async()=>{}})
// team: ids, '-' in front of one that has fainted; the reserves are the rest without the active one and without `out`.
const state=(hand,team,active,{fight='f',next,reason='',playable=true,out=''}={})=>{
  const roster=team.map(t=>mon(t.replace('-',''),{hp:t[0]==='-'?0:9,active:t===active}))
  const targets=roster.filter(m=>m.hp&&!m.active&&m.id!==out).map(m=>({ok:!reason,reason,target:{unit_id:m.id},name:m.name}))
  hand.update({id:fight,controls:{active,energy:3,maxEnergy:5,roster,cards:[{id:'w',kind:'swap',title:'SWAP',cost:1,targets}],next}},playable,{appendChild(){}})
}
const card=hand=>hand.root.all().find(n=>n.dataset.kind==='swap')
const framed=hand=>hand.root.all().filter(n=>n.dataset.framed===true).map(n=>n.dataset.id)
const hand=open()
%s
"""


class WhatACardIsFor(unittest.TestCase):
    """Every card says what it does. With the names of two creatures alone nobody knew which one was the shield."""

    def cards(self, root):
        body = """document.documentElement={dataset:%s,hasAttribute(n){return n.replace('data-','') in this.dataset}}
          const it=(id,kind,title,name)=>({id,kind,title,cost:1,targets:[{ok:true,target:{unit_id:'b'},name}]})
          hand.update({id:'f',controls:{active:'a',energy:3,maxEnergy:5,roster:[mon('a',{active:true}),mon('b')],
            cards:[it('s','shield','护盾','电龙'),it('p','partner','伙伴','妙蛙花'),it('w','swap','换人','妙蛙花')]}},true,{appendChild(){}})
          const of=kind=>{ const el=hand.root.all().find(n=>n.dataset.kind===kind), has=c=>el.all().find(n=>n.className===c)
            return [el.all().filter(n=>n.tag==='strong').map(n=>n.textContent).join(), has('shared-for')?.textContent??'', !!has('shared-icon'), has('shared-key')?.textContent??''] }
          console.log(JSON.stringify([of('shield'),of('partner'),of('swap')]))"""
        return WhoComesNext.page(self, body % json.dumps(root))

    def test_shield_and_partner_say_so_with_a_picture_and_the_name_small(self):
        for root in ({}, {'touch': ''}, {'gamepad': ''}, {'couch': '1'}):
            shield, partner, swap = self.cards(root)
            self.assertEqual(['护盾', '电龙', True], shield[:3], root)
            self.assertEqual(['伙伴', '妙蛙花', True], partner[:3], root)
            self.assertEqual(['换上Nb', '', False], swap[:3], root)
            self.assertEqual('B' if 'gamepad' in root else {'1': 'G'}.get(root.get('couch'), 'Q'), shield[3], root)

    def test_the_letter_is_hidden_on_touch_only_and_the_words_never(self):
        css = Path(__file__).parents[1]/'web/css'
        hidden = [rule for file in css.glob('*.css') for rule in re.findall(r'[^{}]+\{[^{}]*display:none[^{}]*\}', file.read_text())]
        self.assertTrue(any('.shared-key' in rule and '[data-touch]:not([data-couch],[data-gamepad])' in rule for rule in hidden))
        self.assertEqual([], [rule for rule in hidden if '.shared-icon' in rule or '.shared-for' in rule or re.search(r'\.shared-card[^{]*strong', rule)])


class TooLate(unittest.TestCase):
    def test_only_the_refused_card_shakes_and_only_for_its_own_player(self):
        body = """Object.defineProperty(Node.prototype,'offsetWidth',{get(){return 1}}); const it=(id,kind)=>({id,kind,title:kind,cost:1,targets:[{ok:true,target:{unit_id:'b'},name:'x'}]})
          const show=events=>hand.update({id:'f',side:'a1',events,controls:{active:'a',energy:3,maxEnergy:5,roster:[mon('a',{active:true}),mon('b')],cards:[it('s','shield'),it('p','partner')]}},true,{appendChild(){}})
          const shaken=events=>{ show([]); hand.root.querySelector=q=>hand.root.all().find(n=>q.includes('"'+n.dataset.kind+'"'))
            show(events); const out=hand.root.all().filter(n=>/refused/.test(n.className)).map(n=>n.dataset.kind); hand.root.all().forEach(n=>{n.className=n.className.replace(/ refused/g,'')}); return out }
          const no={type:'card_rejected',card_id:'s',side:'a1',reason:'target_fainted'}
          console.log(JSON.stringify([shaken([no]),shaken([]),shaken([{...no,side:'a2'}]),shaken([{...no,reason:'cooldown'}]),shaken([{...no,card_id:'gone'}])]))"""
        self.assertEqual([['shield'], [], [], [], []], WhoComesNext.page(self, body))


class WhoComesNext(unittest.TestCase):
    """A reserve can be framed at any time; one press of the switch brings it in."""

    def page(self, body):
        out = subprocess.run(['node', '--input-type=module', '-e', PRE % (json.dumps(MODULE.resolve().as_uri()), body)],
                             capture_output=True, text=True, timeout=30)
        self.assertEqual(0, out.returncode, out.stderr)
        return json.loads(out.stdout)

    def test_it_opens_on_the_recommended_one_and_the_referee_hears_nothing(self):
        self.assertEqual([['b'], True, [['swap', 'b']]], self.page("""state(hand,['a','b','c'],'a')
          const first=framed(hand), named=card(hand).text.includes('Nb'); pass(5000); state(hand,['a','b','c'],'a'); hand.input({a:true}); pass(5000)
          console.log(JSON.stringify([first,named,sent]))"""))

    def test_left_and_right_go_round_and_one_press_brings_it_in(self):
        self.assertEqual([['c'], ['d'], ['b'], ['d'], True, [['swap', 'd'], ['next', 'f', 'd', 1]]], self.page("""const T=['a','b','c','d']; state(hand,T,'a'); const out=[]
          for(const nav of ['right','right','right','left']){ hand.input({},nav); out.push(framed(hand)) }
          out.push(card(hand).text.includes('Nd')); hand.input({a:true}); pass(300)
          console.log(JSON.stringify([...out,sent]))"""))

    def test_a_touched_portrait_is_framed_and_nothing_is_played(self):
        self.assertEqual([['c'], []], self.page("""state(hand,['a','b','c'],'a'); hand.root.all().find(n=>n.dataset.id==='c').onclick(); const it=framed(hand)
          hand.root.all().find(n=>n.dataset.id==='a').onclick?.(); console.log(JSON.stringify([it,sent]))"""))

    def test_who_went_out_can_be_touched_and_who_came_in_cannot(self):
        self.assertEqual([['a'], ['a']], self.page("""state(hand,['a','b','c'],'a'); hand.input({},'right'); state(hand,['a','b','c'],'b')
          const touch=id=>hand.root.all().find(n=>n.dataset.id===id).onclick?.(); touch('a'); const one=framed(hand); touch('b'); console.log(JSON.stringify([one,framed(hand)]))"""))

    def test_quick_choices_are_told_once_and_the_last_one_counts(self):
        self.assertEqual([['next', 'f', 'd', 1], ['next', 'f', 'b', 2]], self.page("""state(hand,['a','b','c','d'],'a'); hand.input({},'right'); pass(50); hand.input({},'right'); pass(250)
          hand.input({},'right'); pass(250); console.log(JSON.stringify(sent))"""))

    def test_only_the_player_moves_the_frame_unless_the_framed_one_cannot_come(self):
        self.assertEqual([['c'], ['c'], ['d'], ['b'], ['b'], []], self.page("""const T=['a','b','c','d'], out=[]; state(hand,T,'a'); hand.input({},'right')
          state(hand,T,'a'); out.push(framed(hand))
          state(hand,T,'b'); out.push(framed(hand))                    // another came in: the choice stays
          state(hand,['a','b','-c','d'],'b'); out.push(framed(hand))   // it fainted: the next in the team
          state(hand,['a','b','-c','d'],'d'); hand.input({},'right'); out.push(framed(hand))
          state(hand,['a','b','-c','d'],'d',{out:'a'}); out.push(framed(hand))
          state(hand,['-a','-b','-c','d'],'d'); out.push(framed(hand)); console.log(JSON.stringify(out))"""))

    def test_who_never_chose_follows_the_recommendation(self):
        self.assertEqual([['b'], ['c'], ['a'], []], self.page("""const T=['a','b','c'], out=[]
          for(const active of ['a','b','c']){ state(hand,T,active); out.push(framed(hand)) } pass(3000); out.push(sent); console.log(JSON.stringify(out))"""))

    def test_after_a_faint_the_page_follows_who_really_came(self):
        """The referee had not heard of c when a fainted, and sent b: c stays framed, b is out, and c is told."""
        self.assertEqual([['c'], [['next', 'f', 'c', 1]]], self.page("""state(hand,['a','b','c'],'a'); hand.input({},'right'); state(hand,['-a','b','c'],'b'); pass(250)
          console.log(JSON.stringify([framed(hand),sent]))"""))
        # It came in: the frame moves on to the only one left, and that is told as well.
        self.assertEqual([['b'], ['next', 'f', 'b', 2]], self.page("""state(hand,['a','b','c'],'a'); hand.input({},'right'); pass(250); state(hand,['-a','b','c'],'c',{next:{unit:'c',n:1}}); pass(250)
          console.log(JSON.stringify([framed(hand),sent.at(-1)]))"""))

    def test_a_new_battle_begins_without_the_old_choice(self):
        self.assertEqual([['b'], []], self.page("""state(hand,['a','b','c'],'a'); hand.input({},'right'); state(hand,['a','b','c'],'a',{fight:'g'}); pass(5000); state(hand,['a','b','c'],'a',{fight:'g'})
          console.log(JSON.stringify([framed(hand),sent]))"""))

    def test_a_page_that_comes_back_shows_what_the_referee_knows(self):
        self.assertEqual([['c'], [['next', 'f', 'b', 5]]], self.page("""state(hand,['a','b','c'],'a',{next:{unit:'c',n:4}}); const first=framed(hand); hand.input({},'right'); pass(250)
          console.log(JSON.stringify([first,sent]))"""))

    def test_a_word_lost_with_the_connection_is_said_again(self):
        self.assertEqual([1, 1, 2, 2], self.page("""const T=['a','b','c'], out=[]; state(hand,T,'a'); hand.input({},'right'); pass(250); out.push(sent.length)
          state(hand,T,'a',{next:{unit:'',n:0}}); out.push(sent.length); pass(1600); state(hand,T,'a',{next:{unit:'',n:0}}); out.push(sent.length)
          pass(1600); state(hand,T,'a',{next:{unit:'c',n:2}}); out.push(sent.length); console.log(JSON.stringify(out))"""))

    def test_what_is_in_the_way_is_on_the_card_and_framing_still_works(self):
        self.assertEqual([True, ['c'], [], True, []], self.page("""state(hand,['a','b','c'],'a',{reason:'swap_cooldown'}); const why=card(hand).text.includes('换人冷却')
          hand.input({a:true}); hand.input({},'right'); const it=framed(hand), none=[...sent]
          state(hand,['a','-b','-c'],'a'); hand.input({},'right'); hand.input({a:true}); console.log(JSON.stringify([why,it,none,card(hand).text.includes('没有后备'),sent]))"""))

    def test_framing_works_before_the_battle_begins(self):
        self.assertEqual([['c'], []], self.page("""state(hand,['a','b','c'],'a',{playable:false}); hand.input({a:true},'right'); console.log(JSON.stringify([framed(hand),sent]))"""))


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
