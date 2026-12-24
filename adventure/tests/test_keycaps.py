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
