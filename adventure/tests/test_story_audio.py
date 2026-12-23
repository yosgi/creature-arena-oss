"""剧情配乐与新音效（web/story_music.js、web/audio.js）：触发表里的 ID 都真实存在、情绪曲确定性、滞回不闪烁、
新音效都有配方且限频 / 优先级 / 闪避合理、提示文字映射到正确的音效。

模块顶层只用标准库；需要 node（没装就跳过）。服务端数据（journey / regions / 章节模块）在 setUpClass 里才导入。
声音本身的离线渲染（非静音、无 NaN、峰值 ≤ 1）在 audio_render_check.cjs 里用 Chromium 跑。
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[1] / 'server'
WEB = HERE.parent / 'web'

# node 里没有 Web Audio：一个只记账的假 AudioContext，足够让 createAudio 建图、排音符、放音效。
FAKE_CONTEXT = r"""
class Param { constructor(v){this.value=v} setValueAtTime(v){this.value=v;return this} linearRampToValueAtTime(v){return this}
  exponentialRampToValueAtTime(v){if(!(v>0))throw new Error('exp ramp to '+v);return this} setTargetAtTime(){return this} cancelScheduledValues(){return this} }
let created=0
class Node { constructor(){created++;this.gain=new Param(1);this.frequency=new Param(440);this.Q=new Param(1);this.detune=new Param(0);
  this.pan=new Param(0);this.playbackRate=new Param(1);this.threshold=new Param(0);this.knee=new Param(0);this.ratio=new Param(1);
  this.attack=new Param(0);this.release=new Param(0)} connect(n){return n} disconnect(){} start(){} stop(){} }
class Ctx { constructor(){this.currentTime=0;this.sampleRate=8000;this.state='running';this.destination=new Node()}
  createGain(){return new Node()} createOscillator(){return new Node()} createBufferSource(){return new Node()}
  createBiquadFilter(){return new Node()} createConvolver(){return new Node()} createDynamicsCompressor(){return new Node()}
  createStereoPanner(){return new Node()} createAnalyser(){return new Node()}
  createBuffer(ch,len){const d=Array.from({length:ch},()=>new Float32Array(len));return {length:len,numberOfChannels:ch,getChannelData:i=>d[i]}}
  resume(){return Promise.resolve()} suspend(){return Promise.resolve()} close(){return Promise.resolve()} }
"""


@unittest.skipUnless(shutil.which('node'), 'node not installed')
class StoryAudio(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from field import journey
        from world import regions
        from stories import tide as tide_story
        from stories import lake as lake_story
        from stories import bay as bay_story
        from stories import north as north_story
        from stories import ranch as ranch_story
        from stories import valley as valley_story
        from stories import fog as fog_story
        from stories import school as school_story
        cls.SPOTS = journey.SPOTS
        cls.points = set(journey.SPOTS) | tide_story.STORY_SPOTS | lake_story.STORY | bay_story.STORY | set(north_story.STORY) | ranch_story.STORY | valley_story.STORY | fog_story.STORY \
            | {school_story.STOLEN_TALK, school_story.EARS_TALK, school_story.HOME_TALK} | {'lamplight'}
        cls.kinds = {s['kind'] for s in journey.SPOTS.values()}
        cls.region_ids = set(regions.REGION_IDS)
        cls.coast = sorted(z['id'] for z in regions.ZONES if z.get('coast'))
        cls.data = cls.node("""
          const s=await import(SM), a=await import(AU)
          out({triggers:s.STORY_TRIGGERS, stings:s.BOSS_STINGS, legends:s.LEGEND_STINGS, coast:s.COAST_ZONES,
               moods:a.MOODS, cues:a.CUES, fresh:a.NEW_CUES, variants:Object.keys(a.VARIANTS), families:a.FAMILIES, tables:a._tables})
        """)

    @staticmethod
    def node(body):
        script = ('const SM=%s, AU=%s; const out=x=>console.log(JSON.stringify(x));' % (
            json.dumps((WEB / 'story_music.js').as_uri()), json.dumps((WEB / 'audio.js').as_uri()))) + FAKE_CONTEXT + body
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        if res.returncode or res.stderr:
            raise AssertionError(res.stderr or res.stdout)
        return json.loads(res.stdout)

    # ---- 触发表 ----
    def test_trigger_ids_exist(self):
        seen = set()
        for row in self.data['triggers']:
            when = row['when']
            self.assertNotIn(row['id'], seen, '重复的触发 id')
            seen.add(row['id'])
            self.assertTrue(('mood' in row) != ('music' in row), row['id'])
            if 'mood' in row:
                self.assertIn(row['mood'], self.data['moods'] + [''], row['id'])   # 空串：明确保持区域音乐
            else:
                self.assertIn(row['music']['family'], self.data['families'], row['id'])
                self.assertIn(row['music']['variant'], self.data['variants'], row['id'])
            for p in when.get('point', []):
                self.assertIn(p, self.points, '%s：剧情点 %s 在服务端不存在' % (row['id'], p))
            for k in when.get('kind', []):
                self.assertIn(k, self.kinds, row['id'])
            for r in when.get('region', []):
                self.assertIn(r, self.region_ids, row['id'])
            self.assertIn(when.get('scene', 'field'), ('field', 'pick', 'wildResult'), row['id'])
            if 'sky' in when:
                self.assertIn(when['sky'], ''.join(p.read_text() for p in (HERE / 'field').glob('*.py')))
            self.assertIn(row['chapter'], range(6), row['id'])
            # 剧情梗概只写在注释里，不随客户端下发（评审 A4）
            self.assertNotIn('note', row, row['id'])
            self.assertTrue(set(row) <= {'id', 'chapter', 'when', 'mood', 'music', 'zone'}, row['id'])
            self.assertTrue(set(when) <= {'scene', 'point', 'kind', 'region', 'sky', 'night', 'flag', 'badge', 'button', 'mine'}, row['id'])
            if 'button' in when:
                self.assertIn("'%s'" % when['button'], ''.join(self.server_sources()), row['id'])

    def test_flags_match_server_views(self):
        flags = {tuple(r['when']['flag']) for r in self.data['triggers'] if 'flag' in r['when']}
        self.assertEqual({('chapter4.hold', 'chasing'), ('chapter5.incident', True), ('fog', 2),
                          ('school.mood', 'eerie'), ('school.mood', 'play'), ('school.mood', 'warm'),
                          ('bay.phase', 'burn'), ('bay.phase', 'ready'), ('bay.phase', 'rain'), ('bay.rained', True),
                          ('north.step', 'walk'), ('north.play', True), ('valley.mirror', True)}, flags)
        north = (HERE / 'stories/north.py').read_text()
        self.assertIn("out = dict(step=at", north)       # trip.north.step
        self.assertIn("self.north_go('walk')", north)
        self.assertIn("out['mirror'] = 1", (HERE / 'stories/valley.py').read_text())
        ch4, ch5 = (HERE / 'stories/chapter4.py').read_text(), (HERE / 'stories/chapter5.py').read_text()
        self.assertIn("state='chasing'", ch4)
        self.assertIn('chapter4=dict(hold=', ch4)
        self.assertIn('incident=ch', ch5)
        fog = (HERE / 'stories/fog.py').read_text()
        self.assertIn('fog=self.fog_level(z)', fog)
        self.assertIn('return 1 if THIN in self.flags else 2', fog)   # 2 = 走散
        self.assertIn("mood='eerie' if", (HERE / 'stories/school.py').read_text())

    def test_coverage_per_chapter(self):
        moods = [r for r in self.data['triggers'] if 'mood' in r]
        for ch in (0, 2, 3, 4, 5):      # 旧第一章撤掉了；枫桥镇用区域音乐，没有剧情情绪曲
            self.assertGreaterEqual(len([r for r in moods if r['chapter'] == ch]), 2, ch)
        ids = {r['id'] for r in moods}
        for need in ('starter', 'opening', 'kind_legend', 'kind_gym', 'kind_boss', 'badge'):
            self.assertIn(need, ids)
        # 每种情绪至少被一个真实时刻用到
        self.assertEqual(set(self.data['moods']), {r['mood'] for r in moods} - {''})

    def test_red_rock_village_goes_quiet_layer_by_layer(self):
        warm, odd, slow, fade, dawn, ruin, away, off = self.node("""
          const s=await import(SM), a=await import(AU)
          const V=v=>{const q=s.villageSound({near:1,...v}); return q && {...q, key:a.normalize({mode:'field',region:3,...q}).beds}}
          out([V({phase:'live',sound:'warm'}),V({phase:'odd',sound:'warm'}),V({phase:'choice',sound:'slow'}),V({phase:'fading',sound:'fade',fade:8}),
               V({phase:'fading',sound:'fade',fade:22}),V({phase:'ruin',sound:''}),V({near:0,sound:'warm'}),s.villageSound(undefined)])""")
        self.assertEqual((['chatter', 'kitchen'], ['kitchen', 'wind'], ['wind'], ['wind'], ['wind', 'birds'], ['wind', 'birds']),
                         tuple(v['key'] for v in (warm, odd, slow, fade, dawn, ruin)))
        self.assertEqual(['hearth', 'hearth', 'hearthSlow', 'hush'], [v['music']['variant'] for v in (warm, odd, slow, fade)])
        self.assertEqual([None, None], [away, off])
        # 放慢的那首和原来的是同一条旋律；散去时一个音都没有。
        same, silent = self.node("""
          const a=await import(AU)
          const song=v=>a.makeSong(a.normalize({mode:'field',region:3,music:{family:'town',variant:v}}))
          const x=song('hearth'), y=song('hearthSlow'), z=song('hush')
          out([JSON.stringify(x.bars.map(b=>b.notes))===JSON.stringify(y.bars.map(b=>b.notes)) && x.bars.length>8 && x.st.bpm>y.st.bpm+15, a.barEvents(z,0).every(q=>!q.length) && a.barEvents(z,17).every(q=>!q.length)])""")
        self.assertTrue(same)
        self.assertTrue(silent)

    def test_stings_and_coast(self):
        for key, ch in self.data['stings'].items():
            self.assertIn(key, self.SPOTS)
            self.assertIn(self.SPOTS[key]['kind'], ('gym', 'boss', 'gym_staff'), key)
            self.assertIn(ch, range(6))
        for ch in range(1, 6):
            self.assertIn(ch, self.data['stings'].values())
        for key in self.data['legends']:
            self.assertIn(self.SPOTS[key]['kind'], ('legend', 'boss'), key)
            self.assertTrue(self.SPOTS[key]['kind'] == 'legend' or key == 'lake_first')
        self.assertEqual(self.coast, sorted(self.data['coast']))

    def test_resolution(self):
        r = self.node("""
          const s=await import(SM), a=await import(AU)
          const R=c=>s.resolveStory({scene:'field',...c})?.mood??null
          out([R({point:'tide_reveal'}), R({point:'lamplight',night:true}), R({point:'lamplight',night:false}),
               R({point:'maple',kind:'gym'}), R({point:'raikou',kind:'legend'}), R({point:'no07',kind:'boss'}),
               R({trip:{chapter4:{hold:'chasing'}}}), R({trip:{chapter4:{hold:'done'}}}),                R({trip:{escort:['platcat',0]}}), R({}),
               s.resolveStory({scene:'pick'}).mood, s.resolveStory({scene:'wildResult',badge:true}).mood, s.resolveStory({scene:'wildResult'}),
               a.chapterMusic({family:'cave',variant:'industrial'},'lab_yard',{incident:true},'晴'),
               a.chapterMusic({family:'cave',variant:'industrial'},'lab_yard',{incident:false},'晴'),
               a.chapterMusic(undefined,'thunder_gorge',null,'雷雨')])
        """)
        self.assertEqual(['sad', 'night', 'warm', 'heroic', 'legend', 'tense', 'playful', None, None, None,
                          'rival', 'celebrate', None, dict(family='cave', variant='bare'),
                          dict(family='cave', variant='industrial'), dict(family='mountain', variant='thunderstorm')], r)

    def test_story_scene_and_sting(self):
        r = self.node("""
          const s=await import(SM)
          const ids=['tide_town','maple_wood']
          const field=(point,spots,extra={})=>({scene:{kind:'field',minutes:600,trip:{point,spots,sky:'晴',...extra}},players:[{region:1},{region:0}]})
          const gym={id:'maple',kind:'gym',name:'枫桥双人道馆',form:'emberstag'}
          const a=s.storyScene({mode:'field',region:1},field({id:'maple'},[gym]),0,ids,1000)
          const pick=s.storyScene(null,{scene:{kind:'pick'}},0,ids)
          const coast=s.storyScene({mode:'field',region:0},{scene:{kind:'field',trip:{spots:[]}},players:[{region:0}]},0,ids)
          const st1=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',key:'emberstag'}},2000)
          const st2=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',key:'emberstag'}},2100)   // 同一场：不再响
          s.storyScene({mode:'field',region:1},field(null,[gym]),0,ids,30000)
          const st3=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',key:'emberstag'}},45000)  // 太久以前看的面板
          s._resetMemo()
          s.storyScene({mode:'field',region:1},field({id:'raikou'},[{id:'raikou',kind:'legend',name:'雷云下的影子',form:'raikou'}]),0,ids,50000)
          const st4=s.fightSting({scene:{kind:'wildFight',trial:'雷云下的影子',key:'raikou'}},52000)
          const st5=s.fightSting({scene:{kind:'wildFight',key:'pidgey'}},52000)
          out([a.story,a.storyId,pick,coast.coast,st1,st2,st3,st4,st5])
        """)
        self.assertEqual('heroic', r[0])
        self.assertEqual('kind_gym', r[1])
        self.assertEqual({'mode': 'title', 'story': 'rival', 'storyId': 'starter'}, r[2])
        self.assertTrue(r[3])
        self.assertEqual({'cue': 'bossIntro', 'chapter': 1, 'kind': 'gym'}, r[4])
        self.assertEqual([None, None], r[5:7])
        self.assertEqual('legendIntro', r[7]['cue'])
        self.assertIsNone(r[8])

    def test_zone_moods_are_time_limited(self):
        """评审 A3：任务状态（托球日追逐）每次只放 ZONE_MS，之后回到区域音乐；换区域或下一个剧情点后重新计时。
        第一次见阿响不换音乐，对质时才紧张（A4）。"""
        r = self.node("""
          const s=await import(SM)
          const ids=['maple_wood','orchard_slope']
          const st=(region,trip,me=0)=>({scene:{kind:'field',minutes:600,trip:{spots:[],sky:'晴',...trip}},players:[{region},{region}]})
          const M=(region,trip,t,me=0)=>s.storyScene({mode:'field',region},st(region,trip),me,ids,t).story??null
          const esc={chapter4:{hold:'chasing'}}
          const seq=[M(0,esc,0), M(0,esc,60000), M(0,esc,91000), M(0,esc,200000),
                     M(1,esc,201000), M(1,esc,292000),                                  // 换区域：重新计时，90 秒后又停
                     M(1,{...esc,point:{id:'honey',buttons:[]}},293000),                // 剧情点打开（没有情绪的线索）
                     M(1,esc,294000), M(1,esc,385000),                                  // 关掉后重新计时
                     M(0,{chapter4:{hold:'chasing'}},500000), M(0,{chapter4:{hold:'chasing'}},591000),
                     M(0,{...esc,point:{id:'glyph0'}},600000)]                    // 剧情点的情绪优先于任务状态
          const R=c=>s.resolveStory({scene:'field',...c})?.mood??null
          const ranch=[R({point:'ranch_fraud',kind:'gym_staff',buttons:['pay','refuse']}), R({point:'ranch_fraud',kind:'gym_staff',buttons:['fight']}),
                       R({point:'ranch_fraud',kind:'gym_staff',buttons:[]}), R({point:'ranch_evidence'})]
          out({seq,ranch,ms:s.ZONE_MS})
        """)
        self.assertEqual(90000, r['ms'])
        self.assertEqual(['playful', 'playful', None, None, 'playful', None, 'playful', 'playful', None, 'playful', None, 'mystery'], r['seq'])
        self.assertEqual([None, 'tense', None, 'mystery'], r['ranch'])
        self.assertIn("buttons = [['fight', '挑战阿响']]", (HERE / 'stories/ranch.py').read_text())

    def test_footstep_surface_from_zone_look(self):
        from world import regions
        r = self.node("""
          const s=await import(SM)
          out([s.surfaceFor('.',false,%s), s.surfaceFor('.',false,%s), s.surfaceFor('.',false,%s), s.surfaceFor('+',false,%s),
               s.surfaceFor('=',false,{}), s.surfaceFor('.',true,{}), s.surfaceFor('.',false,undefined)])
        """ % tuple(json.dumps(regions.zone_look(regions.Z(z))) for z in ('white_sand', 'north_wind', 'evergreen_wood', 'white_sand')))
        self.assertEqual(['sand', 'sand', 'grass', 'bridge', 'stone', 'wood', 'grass'], r)
        self.assertIn('fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))', (WEB / 'field.js').read_text())

    # ---- 滞回 ----
    def test_hysteresis(self):
        r = self.node("""
          const a=await import(AU)
          const d=a.createStoryDirector({enter:450,hold:4000,minPlay:2500})
          const seq=[]
          const at=(t,w,imm)=>seq.push(d.update(t,w,imm))
          at(0,null); at(100,'sad'); at(300,'sad'); at(400,null); at(600,null)         // 不到 450 ms 就关掉：不换
          at(1000,'sad'); at(1500,'sad')                                                  // 持续 500 ms：换
          for(let t=1600;t<5000;t+=200) at(t, t%400<200?null:'sad')                       // 对话逐句翻页，请求忽有忽无：一直保持
          at(5000,null); at(8700,null); at(8900,null)                                     // 最后一次请求在 4800：4 秒后才淡回
          at(9200,'tense'); at(9700,'tense')                                              // 连续请求 500 ms：换
          at(10000,'mystery'); at(10500,'mystery')                                        // 刚换不到 minPlay：先不换
          at(12300,'mystery')                                                            // 放够 2.5 秒且一直在请求：换
          at(12400,null,true)                                                            // 换区域：立刻
          out(seq)
        """)
        self.assertEqual([None, None, None, None, None, None, 'sad'], r[:7])
        self.assertEqual({'sad'}, set(r[7:7 + 17]))
        tail = r[7 + 17:]
        self.assertEqual(['sad', 'sad', None, None, 'tense', 'tense', 'tense', 'mystery', None], tail)

    def test_engine_applies_mood_with_hold(self):
        r = self.node("""
          const a=await import(AU)
          let clock=0
          globalThis.AudioContext=Ctx
          const au=a.createAudio({now:()=>clock,prefix:'t.'})
          await au.unlock()
          const keys=[]
          const send=(t,story)=>{clock=t;au.music({mode:'field',region:3,story});keys.push(au.stats().scene)}
          send(0); send(100,'mystery'); send(700,'mystery'); send(800); send(2000); send(5000)
          send(6000,'legend'); send(6050,'legend'); clock=6600; au._pump(1); keys.push(au.stats().scene)
          au.destroy()
          out(keys)
        """)
        region = 'field|mountain|3|d||'
        self.assertEqual([region, region, 'story|mystery', 'story|mystery', 'story|mystery', region,
                          region, region, 'story|legend'], r)

    # ---- 作曲 ----
    def test_moods_render_bars_deterministically(self):
        r = self.node("""
          const a=await import(AU)
          const sig={}
          for(const mood of a.MOODS){
            const run=()=>{const song=a.makeSong(a.normalize({mode:'field',region:5,night:true},mood));
              return JSON.stringify(Array.from({length:64},(_,b)=>a.barEvents(song,b)))}
            const x=run(), y=run()
            const song=a.makeSong(a.normalize({mode:'indoor',region:40},mood))
            const ev=Array.from({length:16},(_,b)=>a.barEvents(song,b)).flat(2)
            sig[mood]={same:x===y, other:run()===JSON.stringify(Array.from({length:64},(_,b)=>a.barEvents(song,b))),
              bpm:song.st.bpm, lead:ev.filter(e=>e.inst===song.st.lead&&e.midi).length, notes:ev.length,
              bad:ev.filter(e=>(e.midi!=null&&!Number.isFinite(e.midi))||(e.notes&&e.notes.some(n=>!Number.isFinite(n)))).length}
          }
          out(sig)
        """)
        bpms = set()
        for mood, s in r.items():
            self.assertTrue(s['same'], mood)
            self.assertTrue(s['other'], mood + '：同一种情绪在哪儿都是同一首')
            self.assertGreater(s['lead'], 8, mood)
            self.assertEqual(0, s['bad'], mood)
            bpms.add(s['bpm'])
        self.assertGreaterEqual(len(bpms), 6)

    def test_ambient_beds(self):
        r = self.node("""
          const a=await import(AU)
          const B=s=>a.normalize(s).beds
          out([B({mode:'field',region:'sea'}),B({mode:'field',region:'forest'}),B({mode:'field',region:'forest',night:true}),
               B({mode:'field',region:'forest',rain:true}),B({mode:'field',region:'mountain'}),B({mode:'field',region:'cave'}),
               B({mode:'field',region:9,coast:true}),B({mode:'indoor',region:40}),B({mode:'result'}),B({mode:'field',region:'meadow',story:'tense'}),
               a.normalize({mode:'field',region:3},'tense').beds, a.normalize({mode:'field',region:0,night:true},'uncanny').beds,B({mode:'field',region:'sea',burning:true}),B({mode:'field',region:'mountain',calm:true})])
        """)
        self.assertEqual([['waves'], ['birds'], ['crickets'], [], ['wind'], ['drips'], ['waves', 'birds'], [], [], ['birds'],
                          ['wind'], ['wind'], ['waves', 'fire'], ['breeze']], r)

    # ---- 暖的游戏：曲子 ----
    def test_every_home_region_has_its_own_tune(self):
        r = self.node("""
          const a=await import(AU)
          const song=s=>a.makeSong(a.normalize(s,s.story))
          const bars=x=>Array.from({length:64},(_,b)=>a.barEvents(x,b))
          const lead=x=>JSON.stringify(x.bars.map(b=>b.notes))
          const zones=a.REGION_TUNE.map((t,i)=>{const day=song({mode:'field',region:i}),night=song({mode:'field',region:i,night:true})
            return {tune:day.sc.tune,want:t,lead:lead(day),same:lead(day)===lead(night),slower:night.st.bpm<day.st.bpm,quieter:night.st.gain<day.st.gain,
              fewer:bars(night).flat(2).length<bars(day).flat(2).length}})
          const bad=Object.keys(a._tunes.TUNES).filter(n=>{const b=a._tunes.tuneBars(n)
            return b.length!==16||b.some(x=>x.notes.some(n=>!Number.isFinite(n.x)||n.s+n.len>16)||x.chord&&!Number.isFinite(x.chord[0]))})
          out({zones,bad})
        """)
        self.assertEqual([], r['bad'])
        self.assertEqual(12, len({z['lead'] for z in r['zones']}))
        for z in r['zones']:
            self.assertEqual(z['want'], z['tune'])
            self.assertTrue(z['same'] and z['slower'] and z['quieter'] and z['fewer'], z['want'] + '：夜里是同一首的轻声版')

    def test_moods_are_far_apart_by_the_score(self):
        """听感用谱面上的数字守住：暖的曲子协和、有旋律；诡异的稀疏、不协和、没有低音和鼓；俏皮的短促、有半音。"""
        r = self.node("""
          const a=await import(AU)
          const W=[0,1,.55,.1,.05,.02,.8], drums=['kick','snare','hat','shaker','rim','wood','brush','thump','handDrum','tom','drip']
          const measure=s=>{const x=a.makeSong(a.normalize(s,s.story)); let on=0,dr=0,dis=0,pairs=0,long=0; const act=[]
            for(let b=0;b<64;b++) a.barEvents(x,b).forEach((evs,i)=>{const t=b*16+i
              for(let k=act.length-1;k>=0;k--) if(act[k][1]<=t) act.splice(k,1)
              for(const e of evs){ if(drums.includes(e.inst)){dr++;continue} on++; if(e.len>=4) long++; for(const m of e.notes||[e.midi]) act.push([m,t+Math.max(1,e.len)]) }
              for(let i=0;i<act.length;i++) for(let j=0;j<i;j++){const k=Math.abs(act[i][0]-act[j][0])%12; pairs++; dis+=W[k>6?12-k:k]} })
            const T=64*16*60/x.st.bpm/4
            return {bpm:x.st.bpm,on:on/T,drums:dr/T,dis:dis/pairs,long:long/on,insts:[...new Set(a.barEvents(x,4).flat().map(e=>e.inst))]}}
          const o={}
          a.REGION_TUNE.forEach((t,i)=>o[t]=measure({mode:'field',region:i}))
          o.indoor=measure({mode:'indoor',region:40})
          for(const m of a.MOODS) o['m_'+m]=measure({mode:'field',region:9,story:m})
          o.lab=measure({mode:'field',region:30,music:{family:'cave',variant:'bare'}})
          out(o)
        """)
        warm = [k for k in r if not k.startswith('m_') and k != 'lab'] + ['m_warm', 'm_night', 'm_sad']
        for k in warm:
            self.assertLess(r[k]['dis'], .2, k)
            self.assertLessEqual(r[k]['bpm'], 90, k)
            self.assertLess(r[k]['drums'], 2, k)
        for k in ('m_uncanny', 'lab'):
            self.assertGreater(r[k]['dis'], .5, k)
            self.assertLess(r[k]['on'], 1, k)
            self.assertEqual(0, r[k]['drums'], k)
        self.assertGreater(r['m_playful']['on'], 3)
        self.assertLess(r['m_playful']['long'], .1)      # 没有长音
        self.assertGreater(r['m_warm']['long'], .6)
        self.assertGreater(r['m_tense']['drums'], 3)

    def test_the_town_changes_instruments_without_restarting(self):
        """枫桥镇：四个街区是同一首曲子、同一个场景键，只换乐器，而且等到下一个乐句才换；晨芽生物楼里是另一首。"""
        r = self.node("""
          const a=await import(AU), s=await import(SM)
          const at=(x,y,id='maple_bridge')=>s.townSound(id,[x*24,y*24])
          const scene=t=>({mode:'field',region:14,music:{family:'town',variant:'station'},...t})
          const places=[at(30,20),at(12,22),at(40,38),at(50,24)], N=places.map(t=>a.normalize(scene(t),null))
          const lead=(song,b)=>[...new Set(a.barEvents(song,b).flat().filter(e=>e.midi&&['keys','nylon','marimba','pluck'].includes(e.inst)&&e.vel>.6).map(e=>e.inst))]
          const songs=N.map(n=>lead(a.makeSong(n),2)[0])
          const moving=a.makeSong({...N[0]}); const seq=[2,3,4,5,6].map(b=>{if(b===4)moving.sc.voice='park';return lead(moving,b)[0]})
          const lab=a.normalize({mode:'field',region:60,...at(5,5,'room.sprout_lab')},null)
          const chordOnly=['soft','warm','airy','glass','dark','glassy'], bad=[]            // 只能弹和弦的音色不能当主奏、琶音
          for(const n of [...N,lab]){const song=a.makeSong(n);for(let b=0;b<64;b++)for(const e of a.barEvents(song,b).flat())if(chordOnly.includes(e.inst)!==Array.isArray(e.notes))bad.push(e.inst)}
          out({bad,keys:new Set(N.map(n=>n.key)).size,songs,seq,lab:[lab.tune,lab.beds],else:at(1,1,'ranch'),voices:N.map(n=>n.voice)})
        """)
        self.assertEqual([], r['bad'])
        self.assertEqual(1, r['keys'])
        self.assertEqual(['', 'market', 'park', 'modern'], r['voices'])
        self.assertEqual(['keys', 'nylon', 'marimba', 'pluck'], r['songs'])
        self.assertEqual(['keys', 'keys', 'keys', 'keys', 'marimba'], r['seq'])
        self.assertEqual(['sprout', []], r['lab'])
        self.assertIsNone(r['else'])

    def test_only_one_tune_sounds_at_a_time(self):
        """换曲：旧的几乎听不见了，新的才出第一个音；连着换几次也只有最后要的那一首；停音乐（进战斗）很快就没声；
        打完回来是同一片区域的曲子，从上次那一句接着放。"""
        r = self.node("""
          const a=await import(AU)
          let clock=0, timer=null; const starts=[]
          globalThis.setInterval=f=>{timer=f;return 1}; globalThis.clearInterval=()=>{}
          class C extends Ctx{createOscillator(){const n=new Node();n.start=t=>starts.push(t);return n}}
          let ctx; globalThis.AudioContext=class extends C{constructor(){super();ctx=this}}
          const au=a.createAudio({now:()=>clock,prefix:'one.'})
          await au.unlock()
          const run=secs=>{for(let i=0;i<secs*40;i++){clock+=25;ctx.currentTime+=.025;timer()}}
          const town={mode:'field',region:9}, meadow={mode:'field',region:5}, house={mode:'indoor',region:40}
          au.music(town); run(30)
          const t1=ctx.currentTime; au.music(meadow); run(6)
          const gap=starts.filter(t=>t>t1+.16&&t<t1+.65).length, after=starts.filter(t=>t>=t1+.65&&t<t1+3).length
          const t2=ctx.currentTime; au.music(house); run(.1); au.music(town); run(.1); au.music(meadow); const queued=au.stats().songs; run(3)
          const quick={queued,left:au.stats().songs,scene:au.stats().scene}
          const t3=ctx.currentTime; au.music(null); run(1)                       // 进战斗
          const silent=starts.filter(t=>t>t3+.16).length, songs=au.stats().songs
          run(20); const t4=ctx.currentTime; au.music(meadow); run(2)            // 打完回来
          const back={scene:au.stats().scene,first:Math.min(...starts.filter(t=>t>t4-.01))-t4}
          au.destroy()
          out({gap,after,quick,silent,songs,back})
        """)
        self.assertEqual(0, r['gap'])
        self.assertGreater(r['after'], 3)
        self.assertEqual({'queued': 2, 'left': 1, 'scene': 'field|meadow|5|d||'}, r['quick'])
        self.assertEqual([0, 0], [r['silent'], r['songs']])
        self.assertEqual('field|meadow|5|d||', r['back']['scene'])
        self.assertLess(r['back']['first'], .3)

    def test_uncanny_is_rare_and_ends(self):
        r = self.node("""
          const s=await import(SM)
          const ids=['mist_pines','fog_woods','red_rock_valley']
          const M=(region,minutes,trip={},t=0)=>s.storyScene({mode:'field',region},{scene:{kind:'field',minutes,trip:{spots:[],sky:'晴',...trip}},players:[{region}]},0,ids,t).story??null
          out({seq:[M(0,1380,{school:{mood:'eerie'}}),M(0,1380,{school:{mood:'eerie'}},200000),M(0,1380,{school:{mood:''}}),M(0,720),M(1,720,{fog:2,apart:true}),M(1,720,{fog:1}),M(1,720,{fog:0}),M(1,720,{fog:2,point:{id:'fog_granny'}}),M(2,720,{point:{id:'well'},valley:{mirror:true}}),M(2,720)],
               rows:s.STORY_TRIGGERS.filter(r=>r.mood==='uncanny').map(r=>r.id), warm:s.STORY_TRIGGERS.filter(r=>r.mood==='warm').length})
        """)
        self.assertEqual(['uncanny', 'uncanny', None, None, 'uncanny', None, None, 'sad', 'uncanny', None], r['seq'])
        self.assertEqual({'valley_mirror', 'ch4_faceless', 'fog_enter', 'pines_night', 'school_eerie', 'fog_apart'}, set(r['rows']))
        self.assertGreater(r['warm'], len(r['rows']))

    # ---- 音效 ----
    def test_new_cues_tables(self):
        t, fresh = self.data['tables'], self.data['fresh']
        need = {'itemGet', 'keyItem', 'questAccept', 'questComplete', 'badge', 'heal', 'shopBell', 'purchase', 'save',
                'jump', 'bump', 'splash', 'treeShake', 'rockSearch', 'encounter', 'pageTurn', 'bossIntro', 'legendIntro', 'episode',
                'beamCharge', 'beamFire', 'houseFall', 'dragonRoar', 'dragonPurr', 'ropeCut', 'cagePry', 'stoneShift',
                'mountUp', 'swim', 'mountHum', 'surge', 'hoof', 'neigh', 'whistle'}
        self.assertEqual(need, set(fresh))
        for cue in fresh:
            self.assertIn(cue, self.data['cues'])
            self.assertGreaterEqual(t['RATE'][cue], 30, cue)
            self.assertIn(t['PRIORITY'][cue], range(5), cue)
        for cue in ('badge', 'questComplete', 'keyItem', 'heal', 'bossIntro', 'legendIntro', 'questAccept', 'itemGet'):
            amount, secs = t['AUTO_DUCK'][cue]
            self.assertTrue(0 < amount <= 1 and 0 < secs <= 4, cue)
        # 小音效不压音乐、优先级最低
        self.assertGreaterEqual(t['RATE']['save'], 60000)   # 存档提示：进出门也会存档，最多一分钟响一次（评审 A9）
        for cue in ('bump', 'pageTurn', 'save'):
            self.assertNotIn(cue, t['AUTO_DUCK'])
            self.assertLessEqual(t['PRIORITY'][cue], 1)
        self.assertGreaterEqual(t['RATE']['bump'], 500)
        self.assertEqual(12, t['MAX_SFX'])

    def test_every_cue_plays_and_limits_hold(self):
        r = self.node("""
          const a=await import(AU)
          let clock=0
          globalThis.AudioContext=Ctx
          const au=a.createAudio({now:()=>clock,prefix:'t2.'})
          await au.unlock()
          const ok={}
          for(const cue of a.CUES){clock+=5000; ok[cue]=au.play(cue,{voice:'creature',chapter:2,kind:'gym',surface:'bridge'})}
          clock+=5000
          const bumps=[au.play('bump'),au.play('bump')]; clock+=700; bumps.push(au.play('bump'))
          for(let i=0;i<40;i++){clock+=1000;au.play('badge')}
          const st=au.stats()
          au.setEnabled(false)
          const off=au.play('itemGet')
          au.setEnabled(true)
          au.destroy()
          out({ok,bumps,groups:st.sfxGroups,stolen:st.stolen,off})
        """)
        self.assertEqual({k: True for k in self.data['cues']}, r['ok'])
        self.assertEqual([True, False, True], r['bumps'])
        self.assertLessEqual(r['groups'], 12)
        self.assertGreater(r['stolen'], 0)
        self.assertFalse(r['off'])

    def test_notice_cues_from_server_text(self):
        texts = ['乔叔的委托已开启 · 金币 +30', '最后一封信读完了。阿姨塞给你一袋柿饼 · 金币 +20', '天亮了。', '镇上的灯亮了。',
                 '天亮了。柿子巷口好像有谁在等你。', '鲤鱼王扑通一声跳回了水里。', '鲤鱼王扑通一声跳回水里了。精灵球不在身边，收不了它 · 金币 +5',
                 '衣柜 + 赶海雨衣', '体检卡收进了手记', '在角落里找到了精灵球 ×2', '小拉达扑了过来！',
                 '树叶沙沙响，什么也没掉下来。', '石头下有一道浅浅的爪印。', '水下闪过一道银光。', '退回 80 金币', '来到了潮汐镇', '小拉达跑进了草丛']
        for t in texts[:5] + texts[7:9]:
            self.assertTrue(any(t.split('。')[0][:6] in src for src in self.server_sources()), t)
        self.assertIn("'天亮了。' if hour == 8 else '镇上的灯亮了。'", (HERE / 'activities/life.py').read_text())   # 只在 rest() 里发
        self.assertIn('扑通一声跳回了水里', ''.join(p.read_text() for p in (HERE / 'field').glob('*.py')))
        self.assertIn("'在'+where+'找到了精灵球 ×'", (HERE / 'activities/skills.py').read_text())   # 地点（角落、大石头底下）是拼进去的
        r = self.node('const s=await import(SM); out(%s.map(s.noticeCue))' % json.dumps(texts))
        self.assertEqual(['questAccept', 'questComplete', 'heal', 'heal', 'notice', 'splash', 'splash', 'keyItem', 'keyItem', 'itemGet', 'encounter',
                          'treeShake', 'rockSearch', 'splash', 'questComplete', 'notice', 'getUp'], r)

    @classmethod
    def server_sources(cls):
        return [p.read_text() for p in HERE.rglob('*.py') if not p.name.startswith('test_')]

    def test_talk_and_field_sfx(self):
        r = self.node("""
          const s=await import(SM)
          const voices=['旁白','电龙','乔叔','咕咕'].map(n=>s.talkVoice(n,{pidgey:'咕咕'}))
          const log=[]; const beep=(c,_,__,o)=>log.push(c+(o?.surface?':'+o.surface:''))
          const rows=['....','.++.','====']
          const P=(x,y,moving,o={})=>({pos:[x,y],moving,region:1,...o})
          s._resetSfx()
          s.fieldSfx(P(8,8,false),null,rows,16,false,beep,null,0)
          s.fieldSfx(P(20,24,true),null,rows,16,false,beep,null,100)        // 走上木桥
          s.fieldSfx(P(26,24,true),null,rows,16,false,beep,null,250)        // 太快：不重复
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,500)        // 石板路
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,600)        // 顶墙
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,900)        // 超过 250 ms：撞墙
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,1200)       // 限频
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,1700)
          s.fieldSfx(P(44,40,true,{sneak:true}),null,rows,16,false,beep,null,2500)  // 潜行没有脚步声
          s.fieldSfx(P(48,40,true),null,rows,16,true,beep,null,3000)        // 室内木地板
          // 任务完成：剧情步骤多了一条
          const trip=(story,done)=>({story,spots:[{id:'letter_pile',kind:'story',done}]})
          s.fieldSfx(P(48,40,false),{trip:trip({},false)},rows,16,true,beep,null,4000)
          s.fieldSfx(P(48,40,false),{trip:trip({},true)},rows,16,true,beep,null,4100)
          s.fieldSfx(P(48,40,false),{trip:trip({bay:'x'},true)},rows,16,true,beep,null,4200)
          s.fieldSfx(P(48,40,false,{region:2}),{trip:{story:{bay:'x'},spots:[{id:'zz',kind:'story',done:true}]}},rows,16,true,beep,null,4300)
          out({voices,log})
        """)
        self.assertEqual(['narrator', 'creature', 'person', 'creature'], r['voices'])
        self.assertEqual(['step:bridge', 'step:stone', 'bump', 'bump', 'step:wood', 'questComplete', 'questComplete'], r['log'])

    def test_battle_page_goes_quiet_without_waiting_for_godot(self):
        # 收起的战场停在屏幕外，WebKit 约 10 秒才跑一帧：战斗曲不能等 Godot 读到 stop 才停，否则和野外配乐叠着放。
        page = (WEB / 'battle.html').read_text()
        inline = '\n'.join(re.findall(r'<script>(.*?)</script>', page, re.S))
        got = self.node("""
          const run=query=>{
            const node=extra=>Object.assign(new AudioNode(),extra)
            class AudioNode{constructor(){this.to=[]} connect(d){this.to.push(d);return d} disconnect(){this.to=[]}}
            const gains=[],pans=[],context={currentTime:0,destination:{}}
            context.createGain=()=>{const n=node({context,gain:{value:1,cancelScheduledValues(){},setTargetAtTime(v){this.value=v}}});gains.push(n);return n}
            context.createStereoPanner=()=>{const n=node({context,pan:{value:0}});pans.push(n);return n}
            const w={AudioNode,requestAnimationFrame:()=>1,cancelAnimationFrame(){}}
            const never=new Promise(()=>{})
            class Engine{init(){return never} preloadFile(){return never}}
            const canvas={getContext:()=>null,addEventListener(){}}
            new Function('window','parent','AudioNode','Engine','document','addEventListener',%s)(
              w,{location:{href:'http://game.test/'+query},prologueEngine:{}},AudioNode,Engine,{getElementById:()=>canvas},()=>{})
            const src=node({context});src.connect(context.destination)
            const out=gains[0],log=[out?.gain.value]
            const last=pans[0]||out
            log.push(src.to[0]===out&&last?.to[0]===context.destination,pans[0]?.pan.value??null)
            w.arenaPush({state:{},id:'a'});w.arenaRead();log.push(out?.gain.value)
            w.arenaPush({stop:true});log.push(out?.gain.value)          // Godot 还没读，已经静音
            w.arenaPush({mute:false});w.arenaPush({state:{},id:'b'});log.push(out?.gain.value)
            const read=[];for(let i=0;i<3;i++){read.push(Object.keys(JSON.parse(w.arenaRead()))[0]);log.push(out?.gain.value)}
            return {log,read,empty:w.arenaRead()}
          }
          out([run(''),run('?couch=1')])
        """ % json.dumps(inline))
        for case, pan in zip(got, (None, -.65)):
            self.assertEqual([1, True, pan, 1, 0, 0, 0, 0, 1], case['log'])
            self.assertEqual(['stop', 'mute', 'state'], case['read'])
            self.assertEqual('', case['empty'])

    def test_hooks_stay_small(self):
        game, field = (WEB / 'game.js').read_text(), (WEB / 'field.js').read_text()
        self.assertIn("from './story_music.js'", game)
        self.assertIn('storyScene(fieldScene(), state, me, regionIds)', game)
        self.assertIn("beep('badge')", game)
        self.assertIn('fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))', field)
        self.assertIn('beep(noticeCue(a.notice[1]))', field)
        self.assertEqual(1, len(re.findall(r"'story_music\.js'", (HERE / 'transport/resources.py').read_text())))
        # musicPlayer（菜单、战斗曲）本来就放 mp3，只查合成引擎和剧情表。
        engine = (WEB / 'audio.js').read_text().split('// 配乐：music 是「现在该放什么」')
        self.assertEqual(len(engine), 2)
        self.assertNotIn('.mp3', engine[0] + (WEB / 'story_music.js').read_text())


if __name__ == '__main__':
    unittest.main()
