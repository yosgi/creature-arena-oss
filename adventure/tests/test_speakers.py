"""Who is speaking (web/speakers.js): every colour is readable, people of one scene can be told
apart, names are recognised, and no portrait is missing.
"""
import itertools
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

from transport.resources import FILES

WEB = Path(__file__).parents[1] / 'web'
BOX = '#20383f'  # background of the dialogue box (#storyDialogue in style.css)
# People who talk in the same scene. Add the cast of a new story here to have it checked as well.
SCENES = ('乔叔 海音 电龙 小穗', '阿牧 阿响 小芒 海音', '棉婆婆 老杜 团嫂 小豆', '铃野 小穗', '阿穗 阿麦 阿枫',
          '水君 拉普拉斯 黑衣人', '栖婆婆 双弹瓦斯 槐叔 雾见 海音', '海生婶 老船工 阿满 黑衣人头目 黑衣人',
          '小穗 豆包 阿影', '木伯 铁叔 小棠 秋嫂 暖婆婆 岚', '绯婆婆 阿禄 阿谷 孩子 旅人 九尾',
          '石花 阿夯 老汀 弥生', '滴滴 哒哒 蓝姨', '绒爷爷 阿笺 老帆', '禾伯 小枣', '梭婆婆 老汀 弥生',
          '刨子叔 阿夯 摊主',  # Tide Town
          '林知夏 糖饼婆婆 小画家 坐过站的爷爷')
# What the three kinds of colour blindness see (Machado 2009, complete loss).
SIGHT = {
    'normal': ((1, 0, 0), (0, 1, 0), (0, 0, 1)),
    'deutan': ((.367322, .860646, -.227968), (.280085, .672501, .047413), (-.011820, .042940, .968881)),
    'protan': ((.152286, 1.052583, -.204868), (.114503, .786281, .099216), (-.003882, -.048116, 1.051998)),
    'tritan': ((1.255528, -.076749, -.178779), (-.078411, .930809, .147602), (.004733, .691367, .303900)),
}


def js(body):
    code = "import * as t from '" + (WEB/'speakers.js').as_uri() + "'\nconsole.log(JSON.stringify((()=>{" + body + "})()))"
    run = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True, timeout=30)
    if run.returncode:
        raise AssertionError(run.stderr)
    return json.loads(run.stdout)


def linear(color):
    return [v/255/12.92 if v/255 <= .04045 else ((v/255+.055)/1.055)**2.4 for v in bytes.fromhex(color[1:])]


def contrast(a, b):
    lo, hi = sorted(.2126*r+.7152*g+.0722*b for r, g, b in (linear(a), linear(b)))
    return (hi+.05)/(lo+.05)


def lab(color, sight):
    r, g, b = (min(1, max(0, sum(k*v for k, v in zip(row, linear(color))))) for row in SIGHT[sight])
    x, y, z = (.4124*r+.3576*g+.1805*b)/.95047, .2126*r+.7152*g+.0722*b, (.0193*r+.1192*g+.9505*b)/1.08883
    x, y, z = (v**(1/3) if v > .008856 else 7.787*v+16/116 for v in (x, y, z))
    return 116*y-16, 500*(x-y), 200*(y-z)


def apart(a, b, sight='normal'):
    return sum((x-y)**2 for x, y in zip(lab(a, sight), lab(b, sight)))**.5


@unittest.skipUnless(shutil.which('node'), 'needs node')
class Colors(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        got = js('return [t.INK,t.PLAYER_COLORS,Object.fromEntries(Object.entries(t.SPEAKERS).map(([k,v])=>[k,v.color])),t.PALETTE]')
        cls.ink, cls.players, cls.people, cls.palette = got

    def test_every_colour_reads_on_the_tag_and_against_the_box(self):
        for color in [*self.players, *self.people.values(), *self.palette]:
            self.assertGreaterEqual(contrast(color, self.ink), 5.5, color)
            self.assertGreaterEqual(contrast(color, BOX), 4, color)

    def test_people_in_one_scene_look_different_also_with_colour_blindness(self):
        for scene in SCENES:
            group = {**{n: self.people[n] for n in scene.split()}, '1P': self.players[0], '2P': self.players[1]}
            for (a, x), (b, y) in itertools.combinations(group.items(), 2):
                self.assertGreaterEqual(apart(x, y), 20, (a, b))
                for sight in ('deutan', 'protan', 'tritan'):
                    self.assertGreaterEqual(apart(x, y, sight), 9, (a, b, sight))

    def test_new_names_never_look_like_a_player(self):
        for color in self.palette:
            for mine in self.players:
                self.assertGreaterEqual(apart(color, mine), 20, (color, mine))

    def test_new_names_get_a_steady_colour(self):
        a, b = js("return ['新来的人','新来的人'].map(t.speakerColor)")
        self.assertEqual(a, b)
        self.assertIn(a, self.palette)


@unittest.skipUnless(shutil.which('node'), 'needs node')
class WhoIsTalking(unittest.TestCase):
    CTX = "const ctx={players:[{name:'小林',look:0},{name:'海音',look:3}],scene:{people:[[0,'阿澄',2]],gymStaff:[{name:'学徒',look:4}],trip:{spots:[{name:'馆主宿岩',trainer:13},{name:'旧木牌'}]}},cards:{x:{name:'守桥人',look:'machamp'}},forms:{pidgey:'波波'}};"

    def who(self, *args):
        return js(self.CTX + 'return t.describe(' + ','.join(json.dumps(a) for a in args) + ',ctx)')

    def test_kinds(self):
        self.assertEqual(self.who('旁白', '灯塔')['kind'], 'narrator')
        self.assertEqual(self.who('', '灯塔')['kind'], 'narrator')
        me = self.who('小林', '灯塔')
        self.assertEqual((me['kind'], me['seat'], me['color']), ('player', 0, '#ffe58a'))
        self.assertEqual(self.who('旧木牌', '旧木牌')['kind'], 'scene')

    def test_a_player_named_like_a_character_is_still_the_player(self):
        self.assertEqual(self.who('海音', '灯塔')['kind'], 'player')

    def test_the_companion_is_a_player_in_every_language(self):
        # An English seat gets the translated name and, as `who`, the one written in the story.
        got = js("return t.describe('小岚','灯塔',{shown:'Skye',players:[{name:'Miles',look:0},"
                 "{name:'Skye',who:'小岚',look:3}]})")
        self.assertEqual((got['kind'], got['seat'], got['name'], got['look']['look']), ('player', 1, 'Skye', 3))

    def test_a_thing_named_after_a_person_is_not_the_person(self):
        self.assertEqual(self.who('乔叔的来信', '乔叔的来信')['kind'], 'scene')

    def test_faces_come_from_the_scene_the_journal_and_the_dex(self):
        self.assertEqual([self.who(n, '')['look'] for n in ('阿澄', '学徒', '宿岩', '守桥人', '波波', '乔叔', '谁')],
                         [2, 4, 13, 'machamp', 'pidgey', 10, None])

    def test_the_hop_ends_and_never_goes_down(self):
        got = js('return [-5,0,100,150,300,450,619,620,9999].map(ms=>t.hop(1000,1000+ms))')
        self.assertEqual((got[0], got[1], got[-1], got[-2]), (0, 0, 0, 0))
        self.assertTrue(max(got) >= 4 and min(got) == 0, got)


class Wiring(unittest.TestCase):
    def test_both_pages_load_the_shared_styles(self):
        self.assertIn('/speakers.js', FILES)
        self.assertIn('/speakers.css', FILES)
        for page in ('index.html', 'couch.html'):
            self.assertIn('./speakers.css', (WEB/page).read_text())

    def test_only_one_table(self):
        # The table from names to looks exists only in speakers.js; a second copy would get out of
        # step.
        self.assertIsNone(re.search(r'residentLook', ''.join(p.read_text() for p in [WEB/'field.js', *(WEB/'field').glob('*.js')])))


if __name__ == '__main__':
    unittest.main()
