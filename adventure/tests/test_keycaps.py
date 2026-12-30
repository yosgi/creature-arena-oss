"""Fingers press no keys: on touch no key is named, with a controller it is the controller's."""
import json
import re
import subprocess
import unittest
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'
SHEETS = sorted(WEB.glob('**/*.css'))
OFF = 'html[data-touch]:not([data-couch],[data-gamepad])'


def rules(text):
    """(selector, body) of every rule, those inside @media too."""
    text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
    return [(s.strip(), b) for s, b in re.findall(r'([^{}]+)\{([^{}]*)\}', text)]


def node(*attributes, body):
    script = """
      const at=new Set(%s), root={hasAttribute:n=>at.has(n),dataset:{couch:at.has('data-couch')?'2':undefined},lang:'zh',classList:{contains:()=>false}}
      globalThis.document={documentElement:root,getElementById:()=>null}
      const P=await import(%s); console.log(JSON.stringify(%s))
    """ % (json.dumps(attributes), json.dumps((WEB/'pad.js').as_uri()), body)
    run = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True)
    if run.returncode:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


class KeyCaps(unittest.TestCase):
    def test_a_controller_and_the_couch_win_over_a_touch(self):
        body = "[P.fingers(),P.choiceKey('a'),P.keyName('B')]"
        self.assertEqual([False, 'E', 'B'], node(body=body))
        self.assertEqual(True, node('data-touch', body=body)[0])
        self.assertEqual([False, 'A', 'B'], node('data-touch', 'data-gamepad', body=body))
        self.assertEqual([False, 'K', 'L'], node('data-touch', 'data-couch', body=body))

    def test_a_phone_starts_with_fingers_and_a_computer_goes_back_to_its_keys(self):
        got = {}
        for phone in ('true', 'false'):
            got[phone] = node(body="""(()=>{
              const on={}, el=document.documentElement; el.dataset={}
              globalThis.matchMedia=()=>({matches:%s}); globalThis.addEventListener=(n,f)=>{on[n]=f}
              const said=[], now=()=>said.push('touch' in el.dataset)
              P.watchTouch(); now(); on.pointerdown({pointerType:'mouse'}); now(); on.pointerdown({pointerType:'touch'}); now()
              on.keydown?.({isTrusted:false}); now(); on.keydown?.({isTrusted:true}); now(); return said})()""" % phone)
        self.assertEqual([True]*5, got['true'])
        self.assertEqual([False, False, True, True, False], got['false'])

    def test_the_key_beside_the_balls_says_that_it_changes_them(self):
        """"Ball R" beside the coins read as the key that throws, which is E."""
        css = (WEB/'css/field_hud.css').read_text('utf-8')
        self.assertIn('#quickBall::after { content:"R" attr(data-swap) }', css)
        self.assertIn('#quickBall[data-swap=""]::after { content:none }', css)
        source = (WEB/'field/bag.js').read_text('utf-8')
        code = source[source.index('export function updateFieldWallet'):source.index('export function cycleBall')].replace('export ', '')
        nxt = (WEB/'shop.js').read_text('utf-8')
        nxt = nxt[nxt.index('export function nextBall'):].split('\n}\n')[0].replace('export ', '')+'\n}\n'
        got = node(body="""(()=>{
          const button={dataset:{},setAttribute(){}}, BALLS=['balls','great'], seat=0, index={}, tr=s=>s, $=()=>button, walletPop=()=>{}
          %s
          const shopUi={nextBall,itemIcon:()=>'',ballInfo:a=>({kind:a.ball,count:a.bag[a.ball]||0,name:''})}
          %s
          return [{balls:3},{balls:3,great:1},{balls:0},{balls:0,great:2}].map(bag=>{updateFieldWallet({bag,ball:'balls',lines:[]});return button.dataset.swap})})()""" % (nxt, code))
        self.assertEqual(['', ' 换球', '', ' 换球'], got)

    def test_the_line_of_keys_leaves_a_battle_with_the_first_finger(self):
        """Solo battle: "E / Q / F / R" stood over the cards for whoever plays by touch."""
        source = (WEB/'game/arena.js').read_text(encoding='utf-8')
        code = source[source.index('let keyHintFor'):source.index('// Shows the hint again')]
        got = node(body="""(()=>{
          const said=[], root=document.documentElement, pad=P, tr=s=>s, couchSeat=0, couchHost=()=>false, state={fight:{id:7}}
          const engine={frame:{classList:{contains:()=>true}},pad:o=>said.push(o.hint)}
          %s
          at.add('data-touch'); battleKeyHint(); const phone=said.length
          at.delete('data-touch'); battleKeyHint(); battleKeyHint()
          at.add('data-touch'); battleKeyHint(); battleKeyHint()
          return [phone,said.map(s=>!!s)]})()""" % code)
        self.assertEqual([0, [True, False]], got)

    def test_the_empty_album_names_no_key_on_touch(self):
        source = (WEB/'game/album.js').read_text(encoding='utf-8')
        self.assertIn("pad.fingers() ? tr('冒险时点左边的相机，就能拍一张。') : tr('冒险时点左边的相机，或按", source)

    def test_every_cap_drawn_by_a_style_sheet_is_off_on_touch(self):
        key = re.compile(r'content:\s*(?:["\'](?:[A-Z]|Esc|LB|RB)["\']|var\(--key-\w\)|attr\(data-(?:pad|shoulder)\))')
        found = 0
        for sheet in SHEETS:
            for selector, body in rules(sheet.read_text(encoding='utf-8')):
                if not key.search(body):
                    continue
                found += 1
                only_keys = re.search(r'html:is\((?:\[data-(?:couch|gamepad)\],?)+\)', selector)
                by_attribute = '[data-shoulder]' in selector or '[data-pad]' in selector
                self.assertTrue(only_keys or by_attribute or ':not([data-couch],[data-gamepad],[data-touch])' in selector,
                                '%s: %s' % (sheet.name, selector))
        self.assertGreater(found, 8)

    def test_one_sheet_hides_all_caps_of_the_panels(self):
        page = (WEB/'index.html').read_text(encoding='utf-8')
        self.assertIn('./css/keycaps.css', page)
        hidden = ' '.join(s for s, b in rules((WEB/'css/keycaps.css').read_text(encoding='utf-8')) if '!important' in b)
        self.assertTrue(all(s.startswith(OFF) for s in re.split(r',\s*(?=html)', hidden)), hidden)
        for cap in ('kbd', '.pickKeys', '.shared-key', '[data-shoulder]', '[data-pad]'):
            self.assertIn(cap, hidden)
        # Nobody else decides about caps, by another rule than fingers().
        for sheet in SHEETS:
            if sheet.name != 'keycaps.css':
                for selector, body in rules(sheet.read_text(encoding='utf-8')):
                    if re.search(r'\bkbd\b|shared-key', selector):
                        self.assertNotRegex(body, r'display:\s*none', '%s: %s' % (sheet.name, selector))

    def test_the_rules_of_a_town_game_name_buttons_for_fingers(self):
        rule = "(await import(%s)).keyed('方向移动，A 下网。X 换成木勺。')" % json.dumps((WEB/'town_games.js').as_uri())
        self.assertEqual('方向移动，第一个按钮下网。第二个按钮换成木勺。', node('data-touch', body=rule))
        self.assertEqual('方向移动，A 下网。X 换成木勺。', node('data-touch', 'data-gamepad', body=rule))
        self.assertEqual('方向移动，E 下网。F 换成木勺。', node(body=rule))

    def reel(self, *attributes, then=''):
        """The words and buttons while reeling in, on this device; then: what happens meanwhile."""
        body = """await (async()=>{
          const F=await import(%s), look=()=>[prompt.textContent,...buttons.map(b=>b.textContent)]
          const el=()=>({dataset:{},style:{},textContent:'',classList:{add(){},remove(){},toggle(){},contains:()=>false}})
          const prompt=el(), others={}, buttons=['a','b','x','y'].map(k=>Object.assign(el(),{dataset:{fishKey:k}}))
          const box=Object.assign(el(),{setAttribute(){},querySelectorAll:()=>buttons,querySelector:s=>s==='.rg-prompt'?prompt:others[s]||=el()})
          let made=null
          document.createElement=()=>box; document.body={appendChild(){made=box}}
          document.getElementById=id=>id==='reelGame'?made:null
          globalThis.requestAnimationFrame=()=>1; Object.defineProperty(globalThis,'navigator',{value:{},configurable:true})
          const sent=[]; F.mount((...a)=>sent.push(a),()=>{},{})
          let clock=5000; Object.defineProperty(globalThis,'performance',{value:{now:()=>clock},configurable:true})
          const beat=(key,turn=0)=>F.update({id:7,bite:3,nib:[],t:4,phase:'fight',game:{key,turn,done:turn,total:4,left:2,window:2}},null)
          beat('x')
          const out=[look()]; %s
          return out})()""" % (json.dumps((WEB/'fishing.js').as_uri()), then)
        return node(*attributes, body=body)

    def test_reeling_names_the_keys_of_the_device_in_hand(self):
        self.assertEqual([['按 F', 'E', 'Q', 'F', 'R']], self.reel())
        self.assertEqual([['按 X', 'A', 'B', 'X', 'Y']], self.reel('data-gamepad'))
        # Each couch seat has a page of its own, so the friend's controller changes nothing here.
        self.assertEqual([['按 I', 'K', 'L', 'I', 'O']], self.reel('data-couch'))
        self.assertEqual([['按 X', 'A', 'B', 'X', 'Y']], self.reel('data-couch', 'data-gamepad'))
        self.assertEqual('●', self.reel('data-touch')[0][1])

    def test_a_hasty_second_press_of_the_rod_key_costs_nothing(self):
        """E or A pulls the rod up, and whoever is excited presses it twice."""
        tapped = "out[0]=sent.filter(a=>a[0]==='fish').map(a=>a[1][2]).join('')"
        for device in ((), ('data-gamepad',), ('data-couch',), ('data-touch',)):
            with self.subTest(device):
                self.assertEqual([''], self.reel(*device, then="clock+=140; F.tap('a'); clock+=140; F.tap('a'); " + tapped))
                # Afterwards, and with any other key, a mistake is one.
                self.assertEqual(['a'], self.reel(*device, then="clock+=520; F.tap('a'); " + tapped))
                self.assertEqual(['b'], self.reel(*device, then="clock+=100; F.tap('b'); " + tapped))
                # The right answer always counts, however quick, and a third press after it does not.
                self.assertEqual(['x'], self.reel(*device, then="clock+=60; F.tap('x'); " + tapped))
        quick = "F.update(null,null); beat('a'); clock+=100; F.tap('a'); beat('b',1); clock+=140; F.tap('a'); clock+=300; F.tap('a'); "
        self.assertEqual(['aa'], self.reel(then=quick + tapped))
        # X pulls the rod up too on a controller.
        self.assertEqual(['x'], self.reel('data-gamepad', then="F.update(null,null); beat('b'); clock+=100; F.tap('x'); " + tapped))
        self.assertEqual([''], self.reel('data-gamepad', then="F.pulled('x'); F.update(null,null); beat('b'); clock+=100; F.tap('x'); " + tapped))

    def test_a_second_tap_on_a_phone_does_not_cut_the_line(self):
        self.assertEqual([True, False], self.reel('data-touch', then="out[0]=F.hasty(); clock+=600; out.push(F.hasty())"))
        self.assertIn("if(!fishing.hasty()) send('reel','cut')", (WEB/'field.js').read_text(encoding='utf-8'))

    def test_another_device_in_the_middle_of_a_beat(self):
        out = self.reel('data-gamepad', then="at.delete('data-gamepad'); F.keysChanged(); out.push(look()); at.add('data-gamepad'); F.keysChanged(); out.push(look())")
        self.assertEqual(['按 X', '按 F', '按 X'], [row[0] for row in out])
        self.assertIn('fishing.keysChanged()', (WEB/'field/menu.js').read_text(encoding='utf-8'))

    def test_the_press_that_changes_the_device_counts(self):
        out = self.reel('data-gamepad', then="""at.delete('data-gamepad'); F.keysChanged()
          out[0]=[F.lateKey('x'),F.lateKey('a'),F.lateKey('f')]; clock+=60; out.push(F.lateKey('x'))""")
        self.assertEqual([['x', '', ''], ''], out)
        self.assertEqual([''], self.reel(then="F.keysChanged(); out[0]=F.lateKey('f')"))  # nothing changed
        self.assertIn('field.reelLate(k) || pad.BATTLE_KEYS[k]', (WEB/'game/keyboard.js').read_text(encoding='utf-8'))

    def test_the_keys_it_names_are_the_ones_that_count(self):
        keys = node(body="Object.fromEntries(['A','B','X','Y'].map(k=>[k.toLowerCase(),P.BATTLE_KEYS[P.battleKey(k).toLowerCase()]]))")
        self.assertEqual({k: k for k in 'abxy'}, keys)
        keyboard = (WEB/'game/keyboard.js').read_text(encoding='utf-8')
        reeling = keyboard[keyboard.index('if (field.reelActive())'):][:500]
        self.assertIn('pad.BATTLE_KEYS[k]', reeling)
        self.assertIn('field.reelTap(key)', reeling)

    def test_every_key_a_script_writes_is_a_cap_or_asks_for_fingers(self):
        # Modules that write key names into text. A new one belongs here once it asks fingers() or
        # puts the name into a <kbd>, data-pad or data-shoulder.
        known = {'pad.js', 'choices.js', 'popup.js', 'shared-hand.js', 'fishing.js', 'town_games.js', 'town_shared.js',
                 'camera.js', 'reward.js', 'menu.js', 'battle_bar.js', 'dialogue.js', 'controller.js', 'timing.js', 'arena.js'}
        names = re.compile(r'\b(?:keyName|battleKey|choiceKey|actionKey|buttonFace|sayKeys|keycap)\(')
        using = {p.name for p in WEB.glob('**/*.js') if names.search(p.read_text(encoding='utf-8'))}
        self.assertEqual(set(), using-known)
        for name in ('shared-hand.js', 'fishing.js', 'town_games.js', 'game/timing.js'):
            self.assertIn('fingers()', (WEB/name).read_text(encoding='utf-8'), name)


if __name__ == '__main__':
    unittest.main()
