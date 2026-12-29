"""Story music and sound effects (web/story_music.js, web/audio.js): every id in the trigger table
exists, mood pieces always come out the same, switching does not flicker, every new sound has a
recipe with sensible limits, priorities and ducking, and hint texts map to the right sound.
Only the standard library is imported at the top; node is needed (skipped without it). Server
data is imported in setUpClass. The sound itself (not silent, no NaN, peak at most 1) is
rendered offline in Chromium by audio_render_check.cjs.
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[1] / 'server'
WEB = HERE.parent / 'web'

# node has no Web Audio: a fake AudioContext that only keeps records, enough for createAudio to
# build its graph, schedule notes and play sounds.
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
        from stories import registry
        from world import places, regions
        cls.SPOTS = places.SPOTS
        cls.points = {*places.SPOTS, *registry.TALK_OWNERS}
        cls.kinds = {s['kind'] for s in places.SPOTS.values()}
        cls.region_ids = set(regions.REGION_IDS)
        cls.coast = sorted(z['id'] for z in regions.ZONES if z.get('coast'))
        cls.data = cls.node("""
          const s=await import(SM), a=await import(AU)
          out({triggers:s.STORY_TRIGGERS, stings:s.BOSS_STINGS, legends:s.LEGEND_STINGS, coast:s.COAST_ZONES,
               moods:a.MOODS, cues:a.CUES, fresh:a.NEW_CUES, variants:Object.keys(a.VARIANTS), families:a.FAMILIES, tables:a._tables})
        """)

    def test_nothing_rings_out_on_a_sad_day(self):
        """On the day the old woman died a wild battle still ended with a cheerful rising tune."""
        res = self.node("""
          const s=await import(SM), a=await import(AU)
          const result=(quiet,badge)=>s.storyScene({mode:'result'},{quiet,scene:{kind:'wildResult',badge}},0)
          const field=quiet=>s.storyScene({mode:'field'},{quiet,players:[{region:0}],scene:{kind:'field',minutes:720,
            trip:{spots:[],point:{id:'meadow_result'}}}},0,['windmill_meadow'])
          out({cues:Object.fromEntries(a.CUES.map(c=>[c,s.cueToday(c,{delay:.2},true)])),
               ends:[[{type:'battle_ended'}],[{type:'hit'}],undefined].map(events=>[true,false].map(q=>s.endsQuietly({events},q))),
               usual:a.CUES.every(c=>s.cueToday(c,undefined,false)[0]===c),
               result:[result(true),result(true,'x'),result(false).mode,result(false,'x').story], field:[field(true).story||'',field(false).story]})
        """)
        for cue in ('victory', 'knockDown', 'caught', 'levelUp', 'evolveFanfare', 'badge', 'itemGet', 'keyItem', 'questAccept'):
            self.assertEqual(['back', {'delay': .2, 'volume': .4, 'pitch': -7}], res['cues'][cue], cue)
        self.assertIsNone(res['cues']['questComplete'])
        for cue in ('timingGood', 'timingPerfect', 'timingBoth'):  # soft, and no higher with a streak
            self.assertEqual([cue, {'delay': .2, 'volume': .4, 'pitch': 0}], res['cues'][cue])
        for cue in ('timingLead', 'timingPress'):  # they help to press in time
            self.assertEqual([cue, {'delay': .2}], res['cues'][cue])
        self.assertTrue(all(row is None or row[0] in self.data['cues'] for row in res['cues'].values()))
        self.assertEqual('talk', res['cues']['talk'][0])
        self.assertTrue(res['usual'])
        self.assertEqual([[True, False], [False, False], [False, False]], res['ends'])  # the arena has a tune of its own
        self.assertEqual([None, None, 'result', 'celebrate'], res['result'])
        self.assertEqual(['', 'celebrate'], res['field'])

    @staticmethod
    def node(body):
        script = ('const SM=%s, AU=%s; const out=x=>console.log(JSON.stringify(x));' % (
            json.dumps((WEB / 'story_music.js').as_uri()), json.dumps((WEB / 'audio.js').as_uri()))) + FAKE_CONTEXT + body
        res = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        if res.returncode or res.stderr:
            raise AssertionError(res.stderr or res.stdout)
        return json.loads(res.stdout)

    # ---- trigger table ----
    def test_trigger_ids_exist(self):
        seen = set()
        for row in self.data['triggers']:
            when = row['when']
            self.assertNotIn(row['id'], seen, '重复的触发 id')
            seen.add(row['id'])
            self.assertTrue(('mood' in row) != ('music' in row), row['id'])
            if 'mood' in row:
                # empty string: keep the music of the zone on purpose
                self.assertIn(row['mood'], self.data['moods'] + [''], row['id'])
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
            # Story summaries are only in comments and never reach the client.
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
                          ('north.step', 'walk'), ('north.play', True), ('north.gives', True), ('valley.mirror', True)}, flags)
        north = (HERE / 'stories/north.py').read_text()
        self.assertIn("out = dict(step='soup' if self.north_evening() else at", north)  # trip.north.step
        self.assertIn("out['gives'] = True", north)
        self.assertIn("self.north_go('walk')", (HERE / 'stories/north_games.py').read_text())
        self.assertIn("out['mirror'] = 1", (HERE / 'stories/valley.py').read_text())
        ch4, ch5 = (HERE / 'stories/chapter4.py').read_text(), (HERE / 'stories/chapter5.py').read_text()
        self.assertIn("state='chasing'", ch4)
        self.assertIn('chapter4=dict(hold=', ch4)
        self.assertIn('incident=ch', ch5)
        fog = (HERE / 'stories/fog.py').read_text()
        self.assertIn('fog=self.fog_level(z)', fog)
        self.assertIn('return 1 if THIN in self.flags or self.fog_crossing() else 2', fog)  # 2 = separated
        self.assertIn("mood='eerie' if", (HERE / 'stories/school.py').read_text())

    def test_coverage_per_chapter(self):
        moods = [r for r in self.data['triggers'] if 'mood' in r]
        # the old chapter one is gone; Maple Bridge uses the zone music without a mood piece
        for ch in (0, 2, 3, 4, 5):
            self.assertGreaterEqual(len([r for r in moods if r['chapter'] == ch]), 2, ch)
        ids = {r['id'] for r in moods}
        for need in ('starter', 'opening', 'kind_legend', 'kind_gym', 'kind_boss', 'badge'):
            self.assertIn(need, ids)
        # every mood is used by at least one real moment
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
        # The slow piece has the same melody as the original, and after the fading there is no
        # note at all.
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
          const st1=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',site:'maple',key:'emberstag'}},2000)
          const st2=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',site:'maple',key:'emberstag'}},2100)   // same battle: not again
          s.storyScene({mode:'field',region:1},field(null,[gym]),0,ids,30000)
          const st3=s.fightSting({scene:{kind:'wildFight',trial:'枫桥双人道馆',site:'maple',key:'emberstag'}},45000)  // the panel was seen too long ago
          s._resetMemo()
          s.storyScene({mode:'field',region:1},field({id:'raikou'},[{id:'raikou',kind:'legend',name:'雷云下的影子',form:'raikou'}]),0,ids,50000)
          const st4=s.fightSting({scene:{kind:'wildFight',trial:'雷云下的影子',site:'raikou',key:'raikou'}},52000)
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
        """A task state (the chase on held days) only plays for ZONE_MS and then returns to the
        zone music; changing zones or the next story place starts the time again. Meeting
        Axiang for the first time does not change the music, only the confrontation does.
        """
        r = self.node("""
          const s=await import(SM)
          const ids=['maple_wood','orchard_slope']
          const st=(region,trip,me=0)=>({scene:{kind:'field',minutes:600,trip:{spots:[],sky:'晴',...trip}},players:[{region},{region}]})
          const M=(region,trip,t,me=0)=>s.storyScene({mode:'field',region},st(region,trip),me,ids,t).story??null
          const esc={chapter4:{hold:'chasing'}}
          const seq=[M(0,esc,0), M(0,esc,60000), M(0,esc,91000), M(0,esc,200000),
                     M(1,esc,201000), M(1,esc,292000),                                  // other zone: time starts again and ends after 90 seconds
                     M(1,{...esc,point:{id:'honey',buttons:[]}},293000),                // a story place opens (a clue without a mood)
                     M(1,esc,294000), M(1,esc,385000),                                  // time starts again after closing it
                     M(0,{chapter4:{hold:'chasing'}},500000), M(0,{chapter4:{hold:'chasing'}},591000),
                     M(0,{...esc,point:{id:'glyph0'}},600000)]                    // the mood of a story place comes before a task state
          const R=c=>s.resolveStory({scene:'field',...c})?.mood??null
          const ranch=[R({point:'ranch_fraud',kind:'gym_staff',buttons:['pay','refuse']}), R({point:'ranch_fraud',kind:'gym_staff',buttons:['fight']}),
                       R({point:'ranch_fraud',kind:'gym_staff',buttons:[]}), R({point:'ranch_evidence'})]
          out({seq,ranch,ms:s.ZONE_MS})
        """)
        self.assertEqual(90000, r['ms'])
        self.assertEqual(['playful', 'playful', None, None, 'playful', None, 'playful', 'playful', None, 'playful', None, 'mystery'], r['seq'])
        self.assertEqual([None, 'tense', None, 'mystery'], r['ranch'])

    def test_footstep_surface_from_zone_look(self):
        from world import regions
        r = self.node("""
          const s=await import(SM)
          out([s.surfaceFor('.',false,%s), s.surfaceFor('.',false,%s), s.surfaceFor('.',false,%s), s.surfaceFor('+',false,%s),
               s.surfaceFor('=',false,{}), s.surfaceFor('.',true,{}), s.surfaceFor('.',false,undefined)])
        """ % tuple(json.dumps(regions.zone_look(regions.Z(z))) for z in ('white_sand', 'north_wind', 'evergreen_wood', 'white_sand')))
        self.assertEqual(['sand', 'sand', 'grass', 'bridge', 'stone', 'wood', 'grass'], r)
        self.assertIn('fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))', (WEB / 'field.js').read_text())

    # ---- switching without flicker ----
    def test_hysteresis(self):
        r = self.node("""
          const a=await import(AU)
          const d=a.createStoryDirector({enter:450,hold:4000,minPlay:2500})
          const seq=[]
          const at=(t,w,imm)=>seq.push(d.update(t,w,imm))
          at(0,null); at(100,'sad'); at(300,'sad'); at(400,null); at(600,null)         // closed within 450 ms: no change
          at(1000,'sad'); at(1500,'sad')                                                  // for 500 ms: change
          for(let t=1600;t<5000;t+=200) at(t, t%400<200?null:'sad')                       // paging through a talk, requests come and go: keep it
          at(5000,null); at(8700,null); at(8900,null)                                     // last request at 4800: fades back after 4 seconds
          at(9200,'tense'); at(9700,'tense')                                              // requested for 500 ms: change
          at(10000,'mystery'); at(10500,'mystery')                                        // changed less than minPlay ago: wait
          at(12300,'mystery')                                                            // played for 2.5 seconds and still requested: change
          at(12400,null,true)                                                            // other zone: at once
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

    # ---- composition ----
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

    # ---- pieces for a warm game ----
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
        """The feeling is checked with numbers from the score: warm pieces are consonant and have
        a melody; uncanny ones are sparse, dissonant and without bass and drums; playful ones
        are short with semitones.
        """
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
        self.assertLess(r['m_playful']['long'], .1)  # no long notes
        self.assertGreater(r['m_warm']['long'], .6)
        self.assertGreater(r['m_tense']['drums'], 3)

    def test_the_town_changes_instruments_without_restarting(self):
        """Maple Bridge: four districts share one piece and one scene key. Only the instruments
        change, and only at the next phrase; Sprout Biotech has another piece.
        """
        r = self.node("""
          const a=await import(AU), s=await import(SM)
          const at=(x,y,id='maple_bridge')=>s.townSound(id,[x*24,y*24])
          const scene=t=>({mode:'field',region:14,music:{family:'town',variant:'station'},...t})
          const places=[at(30,20),at(12,22),at(40,38),at(50,24)], N=places.map(t=>a.normalize(scene(t),null))
          const lead=(song,b)=>[...new Set(a.barEvents(song,b).flat().filter(e=>e.midi&&['keys','nylon','marimba','pluck'].includes(e.inst)&&e.vel>.6).map(e=>e.inst))]
          const songs=N.map(n=>lead(a.makeSong(n),2)[0])
          const moving=a.makeSong({...N[0]}); const seq=[2,3,4,5,6].map(b=>{if(b===4)moving.sc.voice='park';return lead(moving,b)[0]})
          const lab=a.normalize({mode:'field',region:60,...at(5,5,'room.sprout_lab')},null)
          const chordOnly=['soft','warm','airy','glass','dark','glassy'], bad=[]            // timbres for chords only, not for lead or arpeggio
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
        """Changing pieces: the new one starts when the old one is almost silent, and after
        several quick changes only the last one plays. Stopping for a battle is fast;
        afterwards the zone's piece goes on from its last phrase.
        """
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
          const t3=ctx.currentTime; au.music(null); run(1)                       // into a battle
          const silent=starts.filter(t=>t>t3+.16).length, songs=au.stats().songs
          run(20); const t4=ctx.currentTime; au.music(meadow); run(2)            // back from the battle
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
        self.assertEqual(['mystery', 'mystery', None, None, 'uncanny', None, None, 'sad', 'uncanny', None], r['seq'])
        self.assertEqual({'valley_mirror', 'ch4_faceless', 'fog_enter', 'school_eerie', 'fog_apart'}, set(r['rows']))
        self.assertGreater(r['warm'], len(r['rows']))

    # ---- sound effects ----
    def test_new_cues_tables(self):
        t, fresh = self.data['tables'], self.data['fresh']
        need = {'itemGet', 'keyItem', 'questAccept', 'questComplete', 'badge', 'heal', 'shopBell', 'purchase', 'save',
                'jump', 'bump', 'splash', 'treeShake', 'rockSearch', 'encounter', 'pageTurn', 'bossIntro', 'legendIntro', 'episode',
                'beamCharge', 'beamFire', 'houseFall', 'dragonRoar', 'dragonPurr', 'ropeCut', 'cagePry', 'stoneShift',
                'mountUp', 'swim', 'mountHum', 'surge', 'hoof', 'neigh', 'whistle', 'clap', 'shutter'}
        self.assertEqual(need, set(fresh))
        for cue in fresh:
            self.assertIn(cue, self.data['cues'])
            self.assertGreaterEqual(t['RATE'][cue], 30, cue)
            self.assertIn(t['PRIORITY'][cue], range(5), cue)
        for cue in ('badge', 'questComplete', 'keyItem', 'heal', 'bossIntro', 'legendIntro', 'questAccept', 'itemGet'):
            amount, secs = t['AUTO_DUCK'][cue]
            self.assertTrue(0 < amount <= 1 and 0 < secs <= 4, cue)
        # Small sounds do not duck the music and have the lowest priority.
        # the save sound: doors save too, so at most once a minute
        self.assertGreaterEqual(t['RATE']['save'], 60000)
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
        texts = ['接受乔叔的委托', '最后一封信读完了。阿姨塞给你一袋柿饼，还有 20 金币。', '天亮了。', '镇上的灯亮了。',
                 '天亮了。柿子巷口好像有谁在等你。', '鲤鱼王扑通一声跳回了水里。', '鲤鱼王扑通一声跳回水里了。精灵球不在身边，收不了它 · 金币 +5',
                 '乔叔送的赶海雨衣，已经挂进衣柜了。', '体检卡收进了手记', '在角落里找到了精灵球 ×2', '小拉达扑了过来！',
                 '树叶沙沙响，什么也没掉下来。', '石头下有一道浅浅的爪印。', '水下闪过一道银光。', '退回 80 金币', '来到了潮汐镇', '小拉达跑进了草丛']
        for t in texts[:5] + texts[7:9]:
            self.assertTrue(any(t.split('。')[0][:6] in src for src in self.server_sources()), t)
        # only sent by rest()
        self.assertIn("'天亮了。' if hour == 8 else '镇上的灯亮了。'", (HERE / 'activities/life.py').read_text())
        self.assertIn('扑通一声跳回了水里', ''.join(p.read_text() for p in (HERE / 'field').glob('*.py')))
        # places in corners and below boulders are added when the table is built
        self.assertIn('在{where}找到了精灵球 ×', (HERE / 'activities/skills.py').read_text())
        from field import cues
        r = [cues.cue_for(t) for t in texts]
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
          s.fieldSfx(P(20,24,true),null,rows,16,false,beep,null,100)        // onto the wooden bridge
          s.fieldSfx(P(26,24,true),null,rows,16,false,beep,null,250)        // too soon: not repeated
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,500)        // paved road
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,600)        // against a wall
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,900)        // after 250 ms: the bump
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,1200)       // rate limit
          s.fieldSfx(P(40,40,true),null,rows,16,false,beep,null,1700)
          s.fieldSfx(P(44,40,true,{sneak:true}),null,rows,16,false,beep,null,2500)  // sneaking is silent
          s.fieldSfx(P(48,40,true),null,rows,16,true,beep,null,3000)        // wooden floor indoors
          // task finished: one more story step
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
        # A battlefield that is put away sits outside the screen, where WebKit runs about one
        # frame in 10 seconds. Battle music must not wait for Godot to read "stop", or it plays
        # over the field music.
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
            w.arenaPush({stop:true});log.push(out?.gain.value)          // silent before Godot has read it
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

    def test_battle_page_sleeps_between_battles(self):
        # A parked arena that keeps its main loop or its sound graph costs every frame of the field
        # after the first battle.
        page = (WEB / 'battle.html').read_text()
        inline = '\n'.join(re.findall(r'<script>(.*?)</script>', page, re.S))
        got = self.node("""
          class AudioNode{constructor(){this.to=[]} connect(d){return d} disconnect(){}}
          const sound=[],context={state:'running',currentTime:0,destination:{},addEventListener(){},
            resume(){sound.push('on');return Promise.resolve()},suspend(){sound.push('off');return Promise.resolve()}}
          context.createGain=()=>Object.assign(new AudioNode(),{context,gain:{value:1,cancelScheduledValues(){},setTargetAtTime(v){this.value=v}}})
          let timers=[],frames=[]
          const w={AudioNode,requestAnimationFrame:f=>frames.push(f),cancelAnimationFrame(){}}
          const never=new Promise(()=>{})
          class Engine{init(){return never} preloadFile(){return never}}
          const calls=[],count=n=>(...a)=>{calls.push(n);return n.startsWith('create')?{n:calls.length}:null}
          const gl=new Proxy({ELEMENT_ARRAY_BUFFER:1,ARRAY_BUFFER:2,SCISSOR_TEST:3,getExtension:()=>null},{get:(o,k)=>o[k]??(o[k]=count(k))})
          const canvas={getContext:()=>gl,addEventListener(){}}
          new Function('window','parent','AudioNode','Engine','document','addEventListener','setTimeout','clearTimeout',%s)(
            w,{location:{href:'http://game.test/'},prologueEngine:{}},AudioNode,Engine,{getElementById:()=>canvas},()=>{},f=>timers.push(f),()=>{})
          Object.assign(new AudioNode(),{context}).connect(context.destination)
          let runs=0;const loop=()=>{runs++;w.requestAnimationFrame(loop)}
          const turn=()=>{const t=timers,f=frames;timers=[];frames=[];[...t,...f].forEach(g=>g())}
          w.requestAnimationFrame(loop);w.arenaPush({state:{}});turn();const awake=runs
          w.arenaPush({stop:true});for(let i=0;i<30;i++)turn()
          const asleep=runs-awake,left=timers.length+frames.length,quiet=[...sound]
          w.arenaPush({state:{}});for(let i=0;i<3;i++)turn()
          // Deleted buffers and vertex arrays are handed out again, those for indices apart.
          const g=canvas.getContext('webgl2',{});calls.length=0
          for(let i=0;i<50;i++){const v=g.createVertexArray(),b=g.createBuffer(),e=g.createBuffer();g.bindVertexArray(v);g.bindBuffer(2,b);g.bindBuffer(1,e);g.enableVertexAttribArray(0);g.deleteBuffer(b);g.deleteBuffer(e);g.deleteVertexArray(v)}
          const n=k=>calls.filter(c=>c===k).length
          out({awake,asleep,left,quiet,again:runs-awake-asleep,sound:sound.at(-1),made:[n('createBuffer'),n('createVertexArray')],reset:n('disableVertexAttribArray')})
        """ % json.dumps(inline))
        self.assertEqual(1, got['awake'])
        self.assertLessEqual(got['asleep'], 6)
        self.assertEqual(0, got['left'])
        self.assertEqual('off', got['quiet'][-1])
        self.assertGreaterEqual(got['again'], 2)
        self.assertEqual('on', got['sound'])
        self.assertEqual([2, 1], got['made'])
        self.assertEqual(49, got['reset'])

    def test_hooks_stay_small(self):
        game, field = ''.join((WEB / 'game' / f).read_text() for f in ('sound.js', 'connection.js')), (WEB / 'field.js').read_text()
        self.assertIn("from '../story_music.js'", game)
        self.assertIn('storyScene(fieldScene(), state, me, regionIds)', game)
        self.assertIn("beep('badge')", game)
        self.assertIn('fieldSfx(p,a,map.rows,tile,indoor,beep,look(region))', field)
        self.assertIn("beep(cue==='invitation'?'notice':cue||'notice')", field)
        self.assertEqual(1, len(re.findall(r"'story_music\.js'", (HERE / 'transport/resources.py').read_text())))
        # musicPlayer (menu, battle music) plays mp3 on purpose; only the generator and the story
        # table are checked.
        engine = [WEB / 'audio.js', *(p for p in (WEB / 'audio').glob('*.js') if p.name != 'music_player.js')]
        self.assertGreater(len(engine), 1)
        self.assertNotIn('.mp3', ''.join(p.read_text() for p in engine) + (WEB / 'story_music.js').read_text())


if __name__ == '__main__':
    unittest.main()
