// Panels, train prompts and keys of Maple Bridge's minigames. Rules and results (nobody loses) are
// in town_games.py on the server. This module draws snapshots, runs the local clock ahead a little
// between them, and sends keys as ['town',[key,time shown]]. Activities with a place on the map
// (race, show, check-up, portrait) shrink the panel to a strip at the bottom. When the friend plays
// alone nearby, a strip offers to join.
import { tr } from './i18n.js'
import {clock,trainAt,carAt,doodle,poser} from './town.js'
import {picture} from './town_rooms.js'
import {stamp,prepare} from './town_pixels.js'
import * as props from './town_props.js'
import * as scenes from './town_scenes.js'
import {actionKey,buttonFace,fingers,sayKeys} from './pad.js'
const $=id=>document.getElementById(id), PI=Math.PI, W=320, H=184
const DARK='#2c2233', CREAM='#fff2cf', GOLD='#ffd36b'
const mod=(a,b)=>((a%b)+b)%b, clamp=(v,a,b)=>Math.max(a,Math.min(b,v)), noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
const SEAT=['#ffcf4d','#6fd0ff']
let send, beep, art, ids, index=null, state=null, seat=0, play=null, ride=null, raf=0, got=0, shown=0, serverT=0, look=null, steerX=0, steerY=0, struck=null, armed=0, invited=0, passed=0, heard='', shape='', arrow=null, both=false
export function mount(transmit,sound,a,i) { send=transmit; beep=sound; art=a; ids=i }
export const active=()=>!!(play||ride)
export const playing=()=>!!play
// Replaces A / B / X / Y in hints with this player's real keys. Touch has none, and the panel
// covers the accept button, so it says to leave first.
export const keyed=(text,invitation=null)=>invitation&&fingers()?tr('同伴邀请你：{name}。离开小活动就能接受。',invitation):sayText(text)
// The rules name A and X. Fingers have the buttons themselves, in this order.
const sayText=text=>fingers()?sayKeys(text,k=>k==='x'?tr('第二个按钮'):tr('第一个按钮')).replace(/ ?(第[一二]个按钮) ?/g,'$1').replace(/(^|[.!?] )t(?=he )/g,'$1T'):sayKeys(text,k=>actionKey(k,couch(),onPad()))
// Games where every push of left or right is one key press. The others read the stick.
const TAPS=new Set(['drums','sort','contest','photo'])
const taps=()=>play?.phase==='play'&&TAPS.has(play.kind)
// Returns true when the game takes single presses, so that the stick is not sent as well.
export function steer(dx,dy=0) { steerX=dx; steerY=dy; return taps() }
const now=()=>performance.now()/1000
// The panel's clock. The server's game time runs a little slower than real time when it is busy, so
// the rate is measured from the snapshots; without it the beat would rush ahead and be pulled back
// with every one. Snapshots arrive unevenly: the clock leans towards them instead of jumping, and
// never runs backwards.
let rate=1, asked=0
function clockIn(t) {
  const at=now(), passed=at-got
  if(play.phase==='play'&&passed>.02&&passed<.6&&t>serverT) rate=clamp(rate+((t-serverT)/passed-rate)*.08,.6,1.05)
  serverT=t; got=at
}
const ahead=()=>play?.phase==='play'?Math.min(.4,now()-got)*rate:0
export function time() {
  if(!play) return 0
  const at=now(), step=Math.min(.1,at-asked), want=play.phase==='gather'?0:serverT+ahead()
  asked=at
  if(play.phase!=='play'||Math.abs(want-shown)>.35) return shown=want
  return shown+=Math.max(0,step*rate+(want-shown)*Math.min(1,step*5))
}
const since=v=>v+ahead()

// A round is easily left by accident with B beside the other keys: there it takes two presses.
const ASK=new Set(['koi','ring','drums','race','contest','photo','sort'])
const asking=()=>play?.phase==='play'&&ASK.has(play.kind)
export function tap(k) {
  if(!active()) return
  const stamp=Math.round(time()*1000)/1000
  if(asking()&&k==='b'&&now()>armed) { armed=now()+2.5; beep?.('back'); if($('townPlay')) layout($('townPlay')); return }
  if(k==='b') armed=0
  // X and A of drums and sorting are the left and right button of a controller.
  if(taps()&&(play.kind==='drums'||play.kind==='sort')) k={x:'left',a:'right'}[k]||k
  if(k==='left'||k==='right') {
    if(!taps()) return                          // the axis of stick or arrow keys carries the direction
    if(play.kind==='drums') { struck={lane:k,at:now()}; judge(k,stamp); beep?.(k==='left'?150:210,.12,0,.16); navigator.vibrate?.(18) }
    return send('town',['hit',k,stamp])
  }
  if(ride?.car && k==='a') beep?.(660,.18,0,.08)   // the engine's whistle waits for the server, so both players hear it together
  send('town',play?.phase==='play'?[k,stamp]:[k])
}
// Buttons on the panel, clicked or touched.
export const press=k=>tap(k)
// Shows the result of a beat at once, before the server confirms it. Windows as in Drums.
let guess=null
function judge(lane,t) {
  if(guess?.id!==play.id) guess={id:play.id,hits:new Map(),miss:null}
  const mine=new Map(play.hits?.[seat]||[]), side=lane==='right'?1:0
  let best=-1, off=9
  ;(play.notes||[]).forEach(([at,l],n)=>{ const d=Math.abs(at-t); if(l===side&&d<off&&!mine.has(n)&&!guess.hits.has(n)) { best=n; off=d } })
  if(off<.27) guess.hits.set(best,off<.16?2:1)
  else if(off<.56) guess.miss={lane:side,at:now(),early:play.notes[best][0]>t}
}
function pass() { passed=state?.scene.trip?.town?.invite?.id||0; $('townBar')?.classList.remove('show'); beep?.('click') }
function join() { const i=state?.scene.trip?.town?.invite; if(i) { beep?.('confirm'); send('town',['join',i.id]) } }

// ---- DOM ----
const onPad=()=>document.documentElement.hasAttribute('data-gamepad'), couch=()=>+document.documentElement.dataset.couch||0
// The buttons of this round, with "leave" asking once more after its first press.
const keys=()=>play.bar.map(([k,label])=>[k,k==='b'&&asking()&&now()<armed?tr('离开？'):label])
function buttons(box,list) {
  const key=JSON.stringify(list)+onPad()+fingers()
  if(box.dataset.key===key) return
  box.dataset.key=key; box.replaceChildren()
  for(const [k,label,id] of list) {
    const b=document.createElement('button'), [hint,words]=buttonFace(k,label,couch(),onPad())
    b.type='button'; b.className='tp-'+k
    if(hint) { const i=document.createElement('kbd'); i.textContent=hint; b.append(i) }
    b.append(words)
    // The join button is also pressed by its key, which clicks it (controller.js).
    if(id) { b.id=id; b.onclick=id==='passTown'?pass:join } else b.onpointerdown=e=>{ e.preventDefault(); press(k) }
    box.append(b)
  }
}
function ui() {
  let box=$('townPlay')
  if(box) return box
  box=document.createElement('section'); box.id='townPlay'; box.setAttribute('aria-label',tr('枫桥镇的小活动'))
  box.innerHTML='<header><strong></strong><span></span></header><canvas width="'+W*2+'" height="'+H*2+'"></canvas><p aria-live="polite"></p><footer></footer>'
  document.body.append(box)
  const bar=document.createElement('section'); bar.id='townBar'; bar.innerHTML='<canvas width="36" height="36"></canvas><span></span><footer></footer>'
  document.body.append(bar)
  return box
}
const IN_WORLD=new Set(['race','sitting'])
const compact=()=>play && play.phase!=='end' && (IN_WORLD.has(play.kind) || play.kind==='contest' && play.acts?.[seat]?.step==='show')

// field.js calls this with every snapshot.
export function update(s,me,data) {
  state=s; seat=me; index=data
  const town=s.scene.trip?.town, was=play, point=s.scene.trip?.point
  ride=town?.rides?.[me]||null; if(ride) ride={...ride,off:town.off}
  play=town?.play||null
  if(town) whistle(town,s)
  look=!play && (point?.id==='sprout_photo'||point?.id==='town_drawings'&&town?.drawings?.length) ? point.id : null
  if(play) {
    if(!was||was.id!==play.id) { shown=0; struck=null; heard=''; armed=0; smooth.clear(); warm(play.kind); beep?.('notice'); art.loadWild(['magikarp','butterfree','pichu',...s.players.map(p=>p.lead),...(play.runners||[]).map(r=>r[0])].filter(k=>index?.forms?.[k]),['Walk','Idle','Sleep']).catch(()=>{}) }
    if(play.phase!==was?.phase||was.id!==play.id) { serverT=play.t; got=now() } else if(play.t!==serverT) clockIn(play.t)
    cues(was)
  }
  if(town?.invite&&town.invite.id===passed) delete town.invite
  const invite=!play&&!ride&&town?.invite
  if(invite&&invite.id!==invited) beep?.('notice')
  invited=invite?invite.id:0
  const bar=!play&&(ride||invite||town?.wait||town?.job?.mine&&!town.job.done)
  const box=$('townPlay')||(play||look||bar?ui():null)
  $('ui')?.classList.toggle('town-busy',active())
  // The invitation takes the A key, so the button that had it steps aside.
  $('ui')?.classList.toggle('town-invited',!!invite)
  if(!box) return
  box.classList.toggle('show',!!play||!!look); $('townBar').classList.toggle('show',!!bar)
  if(play||look) { layout(box); if(!raf) raf=requestAnimationFrame(frame) }
  if(bar) strip(town)
}
export function hide() { share(false); play=ride=look=null; $('townPlay')?.classList.remove('show'); $('townBar')?.classList.remove('show'); $('ui')?.classList.remove('town-busy','town-invited') }
// Whistle: the train is near and about to leave, or somebody pulled it.
let blew=0, stood=null
function whistle(town,s) {
  const p=s.players[seat]
  if(p.region!==index?.town?.zone) { stood=null; return }
  const t=town.t, st=trainAt(t), leaving=st.stop!=null&&st.left<1.6, pull=town.toot>blew&&t-town.toot<1.5
  if(pull||leaving&&stood===false) { const [x,y]=carAt(t,0); if(ride||Math.hypot(x-p.pos[0],y-p.pos[1])<330) { beep?.(520,.24,0,.06); beep?.(690,.34,.09,.06) } }
  if(pull) blew=town.toot
  stood=leaving
}
// Texts of the panel: shape is the size (full, small for a strip, look for viewing pictures), how
// the rules (the same for both), line is for this player only.
function words() {
  const shape=look?'look':compact()?'small':'full'
  const text=look?'':play.phase==='gather'?play.how:play.phase==='end'?[play.line,both?'':play.together].filter(Boolean).join('\n'):waitLine()||(play.kind==='sitting'&&play.oops!=null&&play.oops<1.6?play.seats.length>1&&play.mover!=null?tr('「哎呀，{name}动了！再来——」',{name:state.players[play.mover].name||tr('好友')}):tr('「哎呀，动了动了！再来——」'):play.kind==='ferris'||play.kind==='card'||play.kind==='koi'||play.kind==='ring'||play.kind==='drums'||play.kind==='sort'?'':play.kind==='race'?raceLine():'')
  const name=look?(look==='sprout_photo'?tr('墙上的相框'):tr('墙上的画')):play.title
  const clockText=look||play.kind==='card'||play.phase==='end'||play.kind==='sitting'?'':play.phase==='gather'?tr('{left} 秒后开始', { left: Math.ceil(play.left) }):tr('{left} 秒', { left: Math.ceil(play.left) })
  return {shape,title:name,clock:clockText,text}
}
// Ready before the friend: say what everybody is waiting for.
function waitLine() {
  if(play.phase!=='play'||play.seats.length<2) return ''
  if(play.kind==='photo'&&play.count==null&&play.ready?.includes(seat)) return tr('等好友摆好')
  return play.kind==='contest'&&play.acts?.[seat]?.step==='wait' ? tr('等好友打扮好') : ''
}
function layout(box) {
  const {shape,title:name,clock:clockText,text}=words(), [title,left]=box.firstChild.children, line=box.children[2]
  if(box.dataset.shape!==shape) box.dataset.shape=shape
  if(box.dataset.kind!==(play?.kind||'')) box.dataset.kind=play?.kind||''
  if(title.textContent!==name) title.textContent=name
  if(left.textContent!==clockText) left.textContent=clockText
  const said=sayText(text)
  if(line.textContent!==said) line.textContent=said
  buttons(box.lastChild,look?[]:keys())
}
// For the couch host (town_shared.js): the current round with texts, buttons and picture, or null.
export function sharedInfo() {
  const box=$('townPlay')
  if(!play||!box) return null
  const {shape,title,clock,text}=words(), gather=play.phase==='gather'
  return {id:play.id,kind:play.kind,region:state.players[seat].region,shape,title,clock,how:gather?text:'',line:gather?'':text,together:play.phase==='end'&&play.together||'',bar:keys(),pad:onPad(),canvas:box.children[1]}
}
// The host merged both panels (on): hide this one and mark both players in the picture.
export function share(on) {
  if(both===on) return
  both=on; document.body.toggleAttribute('data-town-shared',on)
}
function raceLine() { const me=play.runners?.find(r=>r[2]===seat); return !me?'':me[7]!=null?tr('跑完啦！'):me[5]?{flower:tr('{name}停下来闻花了——喊它！', { name: me[1] }),butterfly:tr('{name}追蝴蝶去了——喊它！', { name: me[1] }),nap:tr('{name}趴下打盹了——喊它！', { name: me[1] }),dance:tr('{name}跳起舞来了——喊它！', { name: me[1] })}[me[5]]:tr('第 {lap} / {laps} 圈', { lap: Math.min(play.laps,Math.floor(me[4])+1), laps: play.laps }) }
// The stop of the little train nearest to a place.
export const stopFor=(stops,x,y)=>stops.reduce((a,b)=>Math.hypot(b.x-x,b.y-y)<Math.hypot(a.x-x,a.y-y)?b:a)
function strip(town) {
  const bar=$('townBar'), stops=index?.town?.train.stops||[], text=bar.children[1], g=bar.firstChild.getContext('2d')
  let line='', list=[], point=null
  const job=town.job?.mine&&!town.job.done?town.job:null, p=state.players[seat].pos
  if(job&&(ride||!town.invite)) point=Math.atan2(job.y*24+12-p[1],job.x*24+12-p[0])
  if(!ride&&town.invite) { line=tr('{name}在玩「{title}」',{name:town.invite.name,title:town.invite.title}); list=[['a',tr('一起玩'),'joinTown'],['b',tr('先不了'),'passTown']] }
  else if(ride) {
    const st=trainAt(clock(state.scene.trip,now())), stop=st.stop!=null
    line=(stop?tr('{name} · 停站中', { name: stops[st.stop].name }):tr('下一站 {name} · {n} 秒', { name: stops[st.next].name, n: Math.max(1,Math.ceil(st.left)) }))+(ride.off&&!stop?' · '+tr('到站就下'):'')
    if(job&&stops.length) line+=' · '+tr('包裹给{name}，在{stop}下车最近',{name:job.name,stop:stopFor(stops,job.x,job.y).name})
    list=[['a',ride.car?tr('挥手'):tr('拉汽笛')],['x',tr('换车厢')],...(ride.car===2&&!town.away?[['y',tr('叫醒爷爷')]]:[]),['b',stop?tr('下车'):ride.off?tr('再坐会儿'):tr('下站下车')]]
  } else if(job) {
    line=tr('把包裹送到{name}', { name: job.name })+(job.there?' · '+tr('小机器人已经到了'):'')
  } else { line=tr('{name} · 小火车还有 {n} 秒', { name: stops[town.wait[0]].name, n: Math.max(1,Math.ceil(town.wait[1])) }) }
  if(text.textContent!==line) text.textContent=line
  buttons(bar.lastChild,list)
  // The arrow is the way to go: drawn larger than the other little pictures.
  const size=point!=null?54:36
  if(bar.firstChild.width!==size) bar.firstChild.width=bar.firstChild.height=size
  bar.classList.toggle('way',point!=null)
  g.clearRect(0,0,size,size); g.save(); g.translate(size/2,size/2)
  const friend=!ride&&town.invite&&state.players[1-seat]
  if(friend) art.drawOn(g,()=>art.hero(art.dressed(friend.look,friend.outfit,friend.accessories),0,15,0,null,1))
  else if(point!=null) { g.imageSmoothingEnabled=false; g.rotate(point+PI/2); stamp(g,props.arrow(0),0,0,2.8) }
  else { g.imageSmoothingEnabled=false; stamp(g,scenes.wagon(0),0,10,2) }
  g.restore()
}
// Sounds: start, caught, ringed, a dance step, finish.
function cues(was) {
  if(was?.id!==play.id) return
  // On a shared screen both pages see the same round: one of them makes its sounds.
  const quiet=both&&seat!==Math.min(...play.seats)
  if(!quiet&&play.phase==='play'&&was.phase==='gather') beep?.(880,.16,0,.08)
  if(!quiet&&play.phase==='end'&&was.phase!=='end') { ;[660,880,1100].forEach((f,n)=>beep?.(f,.16,n*.1,.07)) }
  const count=play.kind==='koi'?play.fish?.filter(f=>f[4]>=0).length:play.kind==='ring'?play.items?.filter(q=>q[3]>=0).length:play.kind==='sort'?play.good:play.kind==='checkup'?play.pats:play.kind==='ferris'?Object.keys(play.found||{}).length:play.kind==='contest'?play.acts?.[seat]?.votes:play.kind==='photo'?Math.floor(play.count??-1):0
  const mark=play.id+':'+count
  if(!quiet&&heard&&heard!==mark&&count>0) beep?.(play.kind==='photo'?(count>=3?1320:760):990,.09,0,.07)
  heard=mark
}

// ---- Picture ----
function frame() {
  raf=0
  const box=$('townPlay')
  if(!box || !(play||look)) return
  raf=requestAnimationFrame(frame)
  if(play && play.phase==='play') { if(play.kind==='race') box.children[2].textContent=raceLine(); }
  if(box.dataset.shape==='small') return
  // A merged panel is larger, so draw it finer.
  const c=box.children[1], fine=both?3:2, g=c.getContext('2d'), t=now()
  if(c.width!==W*fine) { c.width=W*fine; c.height=H*fine }
  art.drawOn(g,()=>{
    g.setTransform(fine,0,0,fine,0,0); g.imageSmoothingEnabled=false; g.globalAlpha=1; g.clearRect(0,0,W,H)
    if(look==='sprout_photo') { back(g,scenes.parlour('hall','#cfe3dd')); picture(art,g,W/2,H/2+4,4.6) }
    else if(look) { back(g,scenes.parlour('art','#e6cf9f')); const list=state.scene.trip.town?.drawings||[]; list.forEach((d,n)=>sheet(g,W/2+(list.length>1?(n?72:-72):0),H/2,d)) }
    else if(painted!==play.id) { g.fillStyle='#142636'; g.fillRect(0,0,W,H) }
    else { (SCENES[play.kind]||(()=>back(g,scenes.parlour('art','#e6cf9f'))))(g,time(),t); if(play.phase==='gather') gather(g,t) }
  })
}
const back=(g,s)=>stamp(g,s,0,0)
const love=(g,x,y,who)=>stamp(g,props.heart(who),x,y)
// The pictures each game needs, painted in the background when its panel opens.
const seats=[0,1], range=n=>Array.from({length:n},(_,k)=>k)
const PAINT={
  koi:()=>[['scenes','pond'],['scenes','shade'],...range(4).flatMap(n=>[['scenes','ripples',n],['scenes','spark',n]]),['props','bowl','back'],['props','bowl','front'],...range(props.SPLASH*2).map(n=>['props','splash',n>>1,n%2===1]),
    ...seats.flatMap(i=>[...range(6).flatMap(l=>range(3).map(d=>['props','net',i,l,d])),['props','spoon',i,0],['props','spoon',i,1]])],
  ring:()=>[['scenes','stall'],['scenes','awning'],['scenes','shade'],['props','gauge'],...(play.items||[]).map(q=>['props','prize',q[0]]),
    ...seats.flatMap(i=>[...TILTS.map(r=>['props','rope',i,r]),['props','rope',i,5,'back'],['props','rope',i,5,'front'],['props','coil',i],['props','arrow',i],['props','pointer',i,!i]])],
  drums:()=>[['scenes','drumStage'],['scenes','showStage'],['props','lantern',true],['props','lantern',false],...[false,true].flatMap(r=>[...range(3).map(k=>['props','drum',r,k]),...range(4).map(k=>['props','shock',r,k]),['props','bean',r,true],['props','bean',r,false]])],
  ferris:()=>{ const night=isNight(); return [...['day','dusk','night'].map(k=>['scenes','skyView',k]),['scenes','cabin'],['scenes','sea',night],['scenes','hills',night],['scenes','cloud',0],['scenes','cloud',1],...seats.flatMap(i=>[['props','lens',i,true],['props','lens',i,false],['props','heart',i]]),...['lighthouse','lake','mill','wreck','peak'].map(k=>['scenes','place',k,night]),...range(8).map(n=>['scenes','blades',n]),...range(5).flatMap(n=>[['scenes','house',n,night],['scenes','tree',n,night],['scenes','wagon',n]])] },
  contest:()=>[['scenes','showStage'],['props','heart',undefined],...['leaf','straw','party','crown','bow','pot'].map(k=>['props','hat',k])],
  photo:()=>[['scenes','bridge',isNight()],['scenes','parlour','art','#e6cf9f']],
  sort:()=>[['scenes','lab'],['scenes','belt'],...[false,true].flatMap(b=>[['props','fruit',b],['props','basket',b]]),...range(3).map(n=>['props','tag',n]),...range(5).map(k=>['props','arm',k-2])],
  race:()=>[['scenes','meadow'],...range(3).map(n=>['props','medal',n])],
  checkup:()=>[['scenes','ward'],['scenes','scanner','back'],['scenes','scanner','front'],['scenes','clinic'],['props','heart',0],['props','heart',1]], sitting:()=>[['scenes','parlour','art','#e6cf9f'],['props','paper',112,140]],
  card:()=>[['scenes','board'],['scenes','slot'],...range(8).map(n=>['scenes','ink',n])],
}
let painted=0
function warm(kind) {
  const id=play.id, done=()=>{ if(play?.id===id) painted=id }
  prepare(PAINT[kind]?.()||[]).then(done); setTimeout(done,900)
}
const CJK=/[\u3400-\u9fff]/
// With `room`, a text wider than that is drawn smaller.
function text(g,s,x,y,size=11,color=CREAM,align='center',edge,room) { g.font='bold '+size+'px system-ui'; if(room) { const w=g.measureText(s).width; if(w>room) g.font='bold '+size*room/w+'px system-ui' } g.textAlign=align; if(edge) { g.lineWidth=3; g.strokeStyle=edge; g.lineJoin='round'; g.strokeText(s,x,y) } g.fillStyle=color; g.fillText(s,x,y) }
function gather(g,t) {
  g.fillStyle='#142636c0'; g.fillRect(0,0,W,H)
  state.players.forEach((p,i)=>{ const on=play.seats.includes(i)||state.solo; g.globalAlpha=on?1:.35; art.hero(art.dressed(p.look,p.outfit,p.accessories),W/2+(i?34:-34),108-(on?Math.abs(Math.sin(t*4+i))*4:0),0,null,2); g.globalAlpha=1; if(on) text(g,p.name||'',W/2+(i?34:-34),124,9,SEAT[i],'center',DARK); if(play.agreed?.includes(i)) text(g,tr('准备好了'),W/2+(i?34:-34),46,10,SEAT[i],'center',DARK,64) })
  if(play.waiting) text(g,tr('已经喊{name}了，开始以后也能加入',{name:state.players[1-seat].name||tr('好友')}),W/2,150,11,CREAM,'center',DARK,W-16)
}
function mon(g,form,x,y,size,face=0,anim='Idle',shiny=false,t=now()) { const id=ids[form], b=art.imgs[id+'Idle']?.bounds; if(!b) return; art.sprite(id,x,y,face,art.imgs[id+anim]?anim:'Idle',size/Math.max(b.width,b.height),t,!!shiny,true) }

// Nets as drawn: snapshots come 20 times a second, so each net glides to its latest place. A net
// steered on this page runs ahead by what its stick does meanwhile.
const smooth=new Map()
function glide(i,x,y) {
  const mine=+i===seat&&play.phase==='play'&&!steerIdle(), run=mine?Math.min(.12,ahead())*105:0
  const l=Math.max(1,Math.hypot(steerX,steerY)), gx=clamp(x+steerX/l*run,14,286), gy=clamp(y+steerY/l*run,14,136)
  const was=smooth.get(i), at=now(), k=was?1-Math.exp(-(at-was.at)*22):1
  const q={at,x:was?was.x+(gx-was.x)*k:gx,y:was?was.y+(gy-was.y)*k:gy}
  smooth.set(i,q); return [q.x,q.y]
}
const steerIdle=()=>!steerX&&!steerY
function koi(g,t,wall) {
  const X=10, Y=16
  back(g,scenes.pond())
  g.save(); g.beginPath(); g.rect(X,Y,300,150); g.clip()
  const light=scenes.ripples(Math.floor(wall*4)%4), drift=Math.floor(mod(wall*5,300))
  stamp(g,light,X+drift,Y); stamp(g,light,X+drift-300,Y)
  const dt=Math.min(.12,ahead())
  for(const [x,y,a,gold,by] of play.fish||[]) {
    if(by>=0) continue
    const v=(gold?48:34)*dt, px=X+x+Math.cos(a)*v, py=Y+y+Math.sin(a)*v
    stamp(g,scenes.shade(),px+3,py+9)
    // The golden one keeps its ordinary sprite and shines.
    if(gold) stamp(g,scenes.halo(),px,py)
    mon(g,'magikarp',px,py+11+Math.sin(wall*5+x)*.8,28,mod(Math.round((a-PI/2)/(PI/4)),8),'Walk',false,wall+x)
    if(gold) stamp(g,scenes.spark(Math.floor(wall*6)%4),px,py)
  }
  g.restore()
  for(const [i,[x,y,tool,life,dip,torn]] of Object.entries(play.hands||{})) {
    const [sx,sy]=glide(i,x,y), px=X+sx, py=Y+sy, age=since(dip), down=age<.42?Math.sin(clamp(age/.42,0,1)*PI):0, lift=10*(1-down)
    const sag=down>.7?2:down>.25?1:0
    stamp(g,scenes.shade(),px+4,py+7)
    const n=Math.floor(age/.9*props.SPLASH)
    if(n>=0&&n<props.SPLASH) stamp(g,props.splash(n,tool!=='net'),px,py)
    stamp(g,tool==='net'?props.net(+i,torn?0:clamp(life,1,5),torn?0:sag):props.spoon(+i,sag?1:0),px,py-lift)
  }
  // What was caught waits in bowls on the edge.
  ;(play.fish||[]).filter(f=>f[4]>=0).forEach((f,n)=>{ const x=26+n*27; if(f[3]) stamp(g,scenes.halo(),x,166); stamp(g,props.bowl('back'),x,172); mon(g,'magikarp',x,176-Math.abs(Math.sin(wall*6+n))*3,19); stamp(g,props.bowl('front'),x,172) })
}
const RX=(x,d)=>W/2+x*126*(1-.38*d), RY=d=>158-d*104
const TILTS=[3,5,7,10]
function ring(g,t,wall) {
  back(g,scenes.stall())
  // A prize counts at once on the server; its ring shows when it has landed.
  const flying=new Set(Object.values(play.hands||{}).filter(h=>h[1]==='fly'&&since(h[2])<.75).map(h=>h[5]))
  ;[...(play.items||[])].sort((a,b)=>b[2]-a[2]).forEach(([k,x,d,owner])=>{
    const by=flying.has(k)?-1:owner
    const px=RX(x,d), py=RY(d)
    stamp(g,scenes.shade(),px,py)
    if(by>=0) stamp(g,props.rope(by,5,'back'),px,py-2)
    stamp(g,props.prize(k),px,py+1)
    if(k==='doll') mon(g,'pichu',px,py-5,24,0,'Idle',false,0)
    if(by>=0) stamp(g,props.rope(by,5,'front'),px,py-2)
  })
  back(g,scenes.awning())
  const hands=Object.entries(play.hands||{})
  hands.forEach(([i,[left,step,s0,aim,power,hit]])=>{
    const s=since(s0), color=SEAT[i], bx=W/2+(hands.length>1?(+i?22:-22):0), by=174, a=step==='aim'?Math.sin(s*2.1):aim
    if(step==='aim'||step==='power') {
      const ex=RX(a,.9), ey=RY(.9), dx=ex-bx, dy=ey-by+10
      for(let k=3;k<13;k++) { const x=Math.round(bx+dx*k/13), y=Math.round(by-10+dy*k/13); g.fillStyle=DARK; g.fillRect(x-2,y-2,5,5); g.fillStyle=color; g.fillRect(x-1,y-1,3,3) }
      g.save(); g.translate(bx+dx*.2,by-10+dy*.2); g.rotate(Math.atan2(dy,dx)+PI/2); stamp(g,props.arrow(+i),0,0); g.restore()
    }
    const gx=+i?W-14:14, k=s*.75%2, p=step==='power'?(k<1?k:2-k):power
    if(step==='power') {
      // Where the ring would land right now; a prize within reach lights up.
      const hot=(play.items||[]).find(([,x,d,by])=>by<0&&Math.abs(x-aim)<.26&&Math.abs(d-p)<.15)
      if(hot) stamp(g,scenes.halo(),RX(hot[1],hot[2]),RY(hot[2])-12)
      g.globalAlpha=.75; stamp(g,props.rope(+i,5),RX(aim,p),RY(p)-2); g.globalAlpha=1
    }
    stamp(g,props.gauge(),gx,159)
    if(step==='power'||step==='fly') stamp(g,props.pointer(+i,!+i),+i?gx-9:gx+9,157-p*100)
    let rx=bx, ry=by-12, tilt=5
    if(step==='fly') {
      const q=clamp(s/.75,0,1), tx=RX(aim,power), ty=RY(power)
      rx=bx+(tx-bx)*q; ry=by-12+(ty-by+12)*q-Math.sin(q*PI)*46; tilt=TILTS[Math.floor(s*14)%4]
      if(q===1) { if(!hit) { rx+=Math.min(1,s-.75)*50; ry+=Math.min(1,s-.75)*22 } else { text(g,tr('套中了！'),tx,ty-34-(s-.75)*12,13,GOLD,'center',DARK); rx=-99 } }
    }
    if(left||step==='fly') stamp(g,props.rope(+i,tilt),rx,ry)
    for(let n=0;n<left;n++) stamp(g,props.coil(+i),(+i?W-36:36)+(+i?-1:1)*n*11,H-9)
  })
}
const LANE=[W/2-52,W/2+52], LINE_Y=136
function drums(g,t,wall) {
  const beat=play.beat||.56, pulse=1-mod(t/beat,1), end=play.phase==='end'
  back(g,end?scenes.showStage():scenes.drumStage())
  for(let k=0;k<6;k++) { const x=20+k*56, y=(end?22:5)+Math.sin(wall+k); g.globalAlpha=.5+pulse*.5; stamp(g,props.lampGlow(),x,y+17); g.globalAlpha=1; stamp(g,props.lantern(k%2===0),x,y) }
  if(end) { play.seats.forEach((i,n)=>{ const x=W/2+(play.seats.length>1?(n?70:-70):0); stamp(g,scenes.beam(),x,84); mon(g,state.players[i].lead,x,154-Math.abs(Math.sin(wall*4+n))*12,70,0,'Idle',state.players[i].shiny); text(g,tr('踩中 {n} 下',{n:(play.hits?.[i]||[]).length}),x,175,15,SEAT[i],'center',DARK,130) }); return }
  // When merged, the friend's step is drawn from the server's record.
  const mate=both?play.last?.[1-seat]:null
  const ago=side=>Math.min(struck?.lane===side?now()-struck.at:9,mate?.[1]===side&&t>=mate[0]?t-mate[0]:9)
  LANE.forEach((x,n)=>{
    const age=ago(n?'right':'left'), wave=Math.floor(age/.07)
    if(wave<4) stamp(g,props.shock(n===1,wave),x,LINE_Y+4)
    stamp(g,props.drum(n===1,age<.09?1:age<.19?2:0),x,LINE_Y+5)
    text(g,n?tr('右'):tr('左'),x,LINE_Y+(age<.09?11:9),13,n?'#1f6a70':'#a5560f')
  })
  // Remove drum notes already hit. When merged, only after both hit them; whoever was first gets a
  // heart in their own colour beside it.
  const who=both?play.seats:[seat], hits=i=>new Map([...(i===seat&&guess?.id===play.id?guess.hits:[]),...(play.hits?.[i]||[])]), mine=who.map(hits), other=both?null:hits(1-seat)
  ;(play.notes||[]).forEach(([at,lane],n)=>{ const dy=(at-t)*96, y=LINE_Y+5-dy, x=LANE[lane]
    const age=t-at
    if(age<.6&&age>-.3) mine.forEach((got,k)=>{ if(!got.has(n)) return; const good=got.get(n)>1, right=both?who[k]:lane; g.globalAlpha=clamp(1-age/.6,0,1); text(g,good?tr('咚！'):tr('哒'),x+(right?46:-46),LINE_Y-6-age*24,good?15:12,both?SEAT[who[k]]:good?GOLD:CREAM,'center',DARK); g.globalAlpha=1 })
    if(mine.every(got=>got.has(n))) return
    if(y<-12||y>H+6) return; g.globalAlpha=y>LINE_Y+20?.35:1; stamp(g,props.bean(lane===1,Math.abs(age)<.16),x,y); if(other?.has(n)) love(g,x+17,y-8,1-seat); if(both) who.forEach((i,k)=>mine[k].has(n)&&love(g,x+(i?18:-18),y-7,i)); g.globalAlpha=1 })
  const miss=guess?.id===play.id&&guess.miss, late=miss?now()-miss.at:1
  if(late<.5) text(g,miss.early?tr('早了一点'):tr('晚了一点'),LANE[miss.lane]+(miss.lane?52:-52),LINE_Y-8-late*20,11,CREAM,'center',DARK)
  if(play.phase==='play'&&t<beat*3.6) text(g,[tr('先听'),tr('三'),tr('二'),tr('一')][clamp(Math.floor(t/beat),0,3)],W/2,82,22,CREAM,'center',DARK)
  // A soft tick on every beat; the creatures dance on both sides.
  if(play.phase==='play') { const n=Math.floor(t/beat); if(drums.id!==play.id||drums.n!==n) { if(drums.id===play.id&&!(both&&seat!==Math.min(...play.seats))) beep?.(n%4?330:440,.05,0,.05); drums.id=play.id; drums.n=n } }
  const list=state.players.filter((p,i)=>play.seats.includes(i)||state.solo)
  list.forEach((p,n)=>mon(g,p.lead,n?W-32:32,H-10-Math.abs(Math.sin(t/beat*PI))*13,42,[7,0,1,0][Math.floor(t/beat)%4],'Idle',p.shiny))
}
// Without rounding, for what drifts or shrinks smoothly.
const float=(g,s,x,y,k=1)=>g.drawImage(s.image,x-s.ox*k,y-s.oy*k,s.image.width*k,s.image.height*k)
const VIEW=138, HIGH={lighthouse:58,lake:20,mill:50,wreck:46,peak:50}
const PLACE={lighthouse:tr('潮汐镇'),lake:tr('星落湖'),mill:tr('风车草原'),wreck:tr('沉船湾'),peak:tr('北风山')}
const TOWN=Array.from({length:34},(_,n)=>[(noise(n,4)-.5)*560,noise(n,5)*56,n])
// Words over the view, [text, x, y, size, seat, heart]: each one stays between the sides and moves
// up until it is clear of those before it.
const SIDE=8, HEART=10 // the frame of the window; half of what a heart before a name takes
export function lifted(words,wide) {
  const put=[]
  return words.map(word=>{
    const [s,,,size,,heart]=word, half=wide(s,size)/2+(heart?HEART:3), x=clamp(word[1],half+SIDE,W-half-SIDE), tall=size+2
    let y=word[2]
    for(let hit; (hit=put.find(p=>Math.abs(p.x-x)<p.half+half && y>p.y-p.tall && y-tall<p.y));) y=hit.y-hit.tall
    put.push({x,y,half,tall})
    return [s,x,y,size,word[4],heart]
  })
}
function ferris(g,t) {
  const k=clamp(t/(play.length||34),0,1), up=Math.sin(k*PI), night=isNight(), mins=state.scene.minutes??720, dusk=mins>=990&&mins<1140
  // Each telescope glides to its latest place; the view leans a little towards the middle of both.
  const eyes=Object.entries(play.eye||{}).map(([i,x])=>{
    const was=smooth.get(i), at=now(), k=was?1-Math.exp(-(at-was.at)*18):1, goal=clamp(x+(+i===seat?steerX*.85*Math.min(.12,ahead()):0),-1,1), eye=was?was.x+(goal-was.x)*k:goal
    smooth.set(i,{at,x:eye}); return [+i,eye]
  })
  const turn=eyes.reduce((sum,q)=>sum+q[1],0)/Math.max(1,eyes.length), px=-turn*14, h=112+up*24-24
  back(g,scenes.skyView(night?'night':dusk?'dusk':'day'))
  if(night) for(let n=0;n<40;n++) { g.fillStyle=noise(n,Math.floor(now()*2))>.2?'#fff6cf':'#8fa0cf'; g.fillRect(Math.round(mod(noise(n,1)*W*1.6+px*.2,W*1.2)-20),Math.round(noise(n,2)*80),1,1) }
  else for(let n=0;n<4;n++) float(g,scenes.cloud(n%2),mod(noise(n,14)*420+now()*3+px*.35,420)-50,26+n*13+up*10,n%2?.9:.7)
  stamp(g,scenes.sea(night),0,h-3); float(g,scenes.hills(night),W/2+px*.6,h+8)
  // Places already visited line up on the horizon.
  const far=clamp((up-.35)*2.6,0,1), names=[]
  if(far) { g.globalAlpha=far
    for(const [kind,at] of Object.entries(play.places||{})) {
      const x=W/2+at*VIEW+px*.4, by=play.found?.[kind]
      float(g,scenes.place(kind,night),x,h+4)
      if(kind==='mill') { const n=Math.floor(now()*8)%8; float(g,scenes.blades(n),x-15,h-31); float(g,scenes.blades(n),x+15,h-25) }
      if(by!=null) names.push([PLACE[kind],x,h-HIGH[kind],by])
    }
    g.globalAlpha=1 }
  // The town below: smaller with height, the train going round.
  const z=1.05-up*.4, base=h+34+up*8, below=[]
  for(const [x,y,n] of TOWN) below.push([y*z,n%3===0?scenes.tree(n%5,night):scenes.house(n%5,night),W/2+x*z+px*1.3])
  for(let n=0;n<5;n++) { const a=now()*.5-n*.16; below.push([(24+Math.sin(a)*16)*z,scenes.wagon(n),W/2+Math.cos(a)*130*z+px*1.3]) }
  below.sort((a,b)=>a[0]-b[0]).forEach(([y,s,x])=>{ if(x>-24&&x<W+24) float(g,s,x,base+y,z) })
  // The window frame of the car, and everyone leaning at it.
  const sway=Math.sin(now()*.9)*2; back(g,scenes.cabin())
  const hints=[]
  if(play.phase==='play') for(const [i,x] of eyes) {
    const age=play.point?.[i]!=null?t-play.point[i]:9, lx=W/2+x*VIEW+px*.4
    stamp(g,props.lens(i,age<.18),lx,h-14)
    // Pointed at nothing in particular, or still too low to see.
    if(age<.9&&!Object.entries(play.found||{}).some(([k,by])=>Math.abs(play.places[k]-play.eye[i])<.16)) hints.push([far<.5?tr('再高一点……'):tr('咦？'),lx,h+24-age*8,11,i]) // below the telescope: above it stand the names
  }
  const who=state.players.map((p,i)=>[p,i]).filter(([,i])=>play.seats.includes(i)||state.solo), gaze=i=>{ const x=eyes.find(q=>q[0]===i)?.[1]||0; return x<-.35?3:x>.35?5:4 }; who.forEach(([p,i],n)=>{ const x=W/2+(who.length>1?(n?66:-66):0); art.hero(art.dressed(p.look,p.outfit,p.accessories),x-16,H-6+sway*.4,gaze(i),null,2); mon(g,p.lead,x+24,H-24+sway*.4-Math.abs(Math.sin(now()*3))*(up>.8?4:0),30,gaze(i),'Idle',p.shiny) })
  // Written last, and one above the other where two would meet; a heart stands before each name.
  const wide=(s,size)=>{ g.font='bold '+size+'px system-ui'; return g.measureText(s).width }
  for(const [s,x,y,size,by,heart] of [...lifted(names.map(([s,x,y,by])=>[s,x,y,10,by,true]),wide),...lifted(hints,wide)]) { text(g,s,heart?x+7:x,y,size,SEAT[by],'center',DARK); if(heart) love(g,x-wide(s,size)/2-1,y-4,by) }
  if(up>.965) text(g,tr('最高处！'),W/2,34,15,CREAM,'center',DARK)
}
const isNight=()=>{ const m=state?.scene.minutes??720; return m<330||m>=1140 }
// As poser in town.js, with the larger hat of this panel.
function performer(g,a,p,id,x,y,t) {
  const box=art.imgs[id+'Idle']?.bounds
  if(!box) return
  poser(art,g,{...a,hat:null},p,id,x,y,t,2)
  if(!a.hat) return
  const k=clamp(34/Math.max(box.width,box.height),.6,1.2)*2, s=t*4
  g.save(); g.translate(x,y-(a.pose==='jump'?Math.abs(Math.sin(s))*20:0))
  if(a.pose==='sway') g.rotate(Math.sin(s)*.14)
  stamp(g,props.hat(a.hat),0,-box.height*k*(a.pose==='nap'?.62:.86)*(a.pose==='proud'?1.1:1)); g.restore()
}
function contest(g,t,wall) {
  back(g,scenes.showStage())
  const list=Object.entries(play.acts||{})
  list.forEach(([i,a],n)=>{ const x=list.length>1?W/2+(n?78:-78):W/2, y=H-36; stamp(g,scenes.beam(),x,y-69)
    performer(g,{...a,pose:a.step==='hat'?'':a.pose},state.players[+i],ids[a.form],x,y,wall); const word=a.step==='hat'?a.hatName:a.step==='pose'?a.poseName:a.step==='wait'?tr('准备好了！'):'' ; if(word) { text(g,a.step==='wait'?word:'◀ '+word+' ▶',x,H-10,12,both||+i===seat?SEAT[i]:CREAM,'center',DARK) }
    if(play.phase==='end'||a.step==='show') { text(g,a.award,x,26,list.length>1?9:13,GOLD,'center',DARK,list.length>1?148:W-16); for(let k=0;k<12;k++) love(g,x-45+(k%6)*18,42+Math.floor(k/6)*16-Math.abs(Math.sin(wall*4-k*.5))*2) } })
}
// The group photo, used in the viewfinder, on the print and in the journal.
const bridge=(g,night)=>back(g,scenes.bridge(!!night))
function group(g,snap,wall) {
  snap.seats.forEach((p,n)=>{ const x=W/2+(snap.seats.length>1?(n?52:-52):-14), y=170, hop=p.pose==='jump'?20:0, dir=n?-1:1, hug=p.pose==='hug'; art.hero(art.dressed(p.look,p.outfit,p.accessories),x,y-hop,p.pose==='back'?4:hug?(dir>0?2:6):0,null,2.4)
    if(p.pose==='peace') { const wear=art.wearColors(art.dressed(p.look,p.outfit,p.accessories)); stamp(g,props.salute(wear.skin,wear.shirt,dir<0),x+dir*21,y-22) }
    mon(g,p.form,x-dir*(hug?24:44),y+(hug?-1:2)-hop*.8,hug?46:48,p.pose==='back'?4:hug?(dir>0?6:2):0,'Idle',p.shiny,wall); if(hug) love(g,x-dir*12,y-70) })
}
function photo(g,t,wall) {
  const snap=play.snap
  if(play.phase==='end'&&snap) { back(g,scenes.parlour('art','#e6cf9f')); g.save(); g.translate(W/2,H/2); g.rotate(-.035); g.scale(.84,.84); g.fillStyle='#00000055'; g.fillRect(-W/2-5,-H/2-3,W+20,H+20); g.fillStyle='#fffaf0'; g.fillRect(-W/2-8,-H/2-8,W+16,H+16); g.translate(-W/2,-H/2); g.beginPath(); g.rect(0,0,W,H); g.clip(); bridge(g,snap.night); group(g,snap,0); g.restore(); return }
  bridge(g,isNight()); const who=play.shown||play.seats; group(g,{seats:who.map(i=>{ const p=state.players[i]; return {look:p.look,outfit:p.outfit,accessories:p.accessories,form:p.lead,shiny:p.shiny,pose:(play.pose?.[i]||['peace'])[0]} })},wall)
  g.strokeStyle='#ffffffcc'; g.lineWidth=2; for(const [x,y,a,b] of [[14,12,1,1],[W-14,12,-1,1],[14,H-12,1,-1],[W-14,H-12,-1,-1]]) { g.beginPath(); g.moveTo(x+a*18,y); g.lineTo(x,y); g.lineTo(x,y+b*14); g.stroke() }
  if(!snap) for(const i of both?play.seats:[seat]) if(play.pose?.[i]) text(g,(play.ready?.includes(i)?'✓ ':'◀ ')+play.pose[i][1]+(play.ready?.includes(i)?'':' ▶'),W/2+(both?(i?64:-64):0),24,13,SEAT[i],'center',DARK)
  if(play.count!=null) { const c=since(play.count); if(c<3) text(g,String(3-Math.floor(c)),W/2,60,40,CREAM,'center',DARK); else { g.globalAlpha=clamp(1-(c-3)/.5,0,1); g.fillStyle='#fff'; g.fillRect(0,0,W,H); g.globalAlpha=1 } }
}
export function snapshot(canvas,snap,a=art) {
  canvas.width=W*2; canvas.height=H*2
  const g=canvas.getContext('2d'), paint=()=>a.drawOn(g,()=>{ g.setTransform(2,0,0,2,0,0); g.imageSmoothingEnabled=false; bridge(g,snap.night); group(g,snap,0) })
  paint(); a.loadWild(snap.seats.map(p=>p.form)).then(paint).catch(()=>{})
}
function sort(g,t,wall) {
  const speed=122/(play.fall||1.9), items=play.items||[]
  back(g,scenes.lab()); g.drawImage(scenes.belt().image,0,mod(-t*speed,13),44,117,W/2-22,0,44,117)
  // The arm swings to the basket it was sent to, and back.
  const last=items.filter(q=>q[2]!=null).at(-1), swing=last?t-last[3]:9, lean=swing<.4?(swing<.07||swing>.3?1:2)*(last[2]?1:-1):0
  stamp(g,props.arm(lean),W/2-46,H)
  // Two creatures peek over their baskets.
  if(play.seats.length>1) for(const i of play.seats) mon(g,state.players[i].lead,W/2+(i?98:-98),146-Math.abs(Math.sin(wall*3+i))*3,36,0,'Idle',state.players[i].shiny)
  for(const [x,blue,w] of [[62,false,tr('红')],[W-62,true,tr('蓝')]]) { stamp(g,props.basket(blue),x,152); text(g,blue?w+' ▶':'◀ '+w,x,171,12,'#fff','center',DARK,52) }
  for(const [at,blue,to,when,who=-1,hands=[]] of play.items||[]) {
    const age=t-at; if(age<0) continue
    // Two players' fruit lie side by side; one for both is in the middle.
    const x0=W/2+(who===0?-11:who===1?11:0)
    let x=x0, y=-8+age/(play.fall||1.9)*122
    if(to!=null) { const q=clamp((t-when)/.45,0,1), sy=-8+(when-at)/(play.fall||1.9)*122; x=x0+((to?W-62:62)-x0)*q; y=sy+(142-sy)*q-Math.sin(q*PI)*30; if(q>=1) { if(t-when<1) text(g,to===blue?'✓':tr('吃掉了'),x,130-(t-when)*16,to===blue?16:11,to===blue?'#3f8a5a':'#8a5a3a','center','#fff'); if(t-when>.5) continue } } else if(age>(play.fall||1.9)) { y=114+Math.min(40,(age-1.9)*70); g.globalAlpha=clamp(1-(age-1.9),0,1) }
    if(who>=0&&to==null) stamp(g,props.tag(who),x,y)
    stamp(g,props.fruit(!!blue),x,y); if(who===2&&to==null) hands.forEach(i=>love(g,x+(i?20:-20),y,i)); g.globalAlpha=1
  }
  // the number goes to the upper right: the claw's rod is in the middle at the bottom
  text(g,tr('分好 {good} / {total}', { good: play.good||0, total: play.total||18 }),W-10,20,12,'#2f5a62','right','#fff')
  if(play.clap!=null&&t-play.clap<.8) { const q=t-play.clap; text(g,tr('一起！'),W/2,74-q*18,17,GOLD,'center',DARK); love(g,W/2-36,68-q*22,0); love(g,W/2+36,68-q*22,1) }
  if(play.seats.length<2) mon(g,state.players[seat].lead,W/2+42,H-24,30,0,'Idle',state.players[seat].shiny)
}
// On the platform: the ring of light, and both players' strokes.
function ward(g,t,wall) {
  back(g,scenes.ward())
  const busy=play.phase==='play', ages=Object.entries(play.last||{}).map(([i,at])=>[+i,t-at]), stroked=ages.some(q=>q[1]<.25), scan=108-58*Math.abs(Math.sin(t*1.2))
  const ring=half=>{ if(busy) stamp(g,scenes.scanner(half),W/2,scan+34) }
  ring('back'); mon(g,play.form,W/2+(busy&&!stroked?Math.sin(wall*22)*.8:0),148+(stroked?2:0),stroked?74:72,0,'Idle',play.shiny); ring('front')
  for(const [i,age] of ages) if(age<1) { g.globalAlpha=clamp(1.4-age*1.4,0,1); for(let k=0;k<3;k++) love(g,W/2+(i?1:-1)*(34+k*11)+Math.sin(age*6+k)*3,104-age*34-k*9,i); g.globalAlpha=1 }
  if(busy) text(g,tr('摸了 {n} 下',{n:play.pats}),W/2,24,13,'#2f5a62','center','#fff')
}
function checkupCard(g,t,wall) {
  const {rect,oval}=art, c=play.card
  if(!c) return ward(g,t,wall)
  back(g,scenes.clinic()); text(g,tr('伙伴体检卡'),W/2,26,13,'#fff')
  oval(88,112,34,9,'#cdeee6'); mon(g,play.form,88,116-Math.abs(Math.sin(wall*3))*3,62,0,'Idle',play.shiny); text(g,play.name,88,140,12,'#2f5a62')
  g.font='bold 10px system-ui'; const values=Math.max(166,146+Math.max(...c.rows.map(([a])=>g.measureText(a).width)))
  c.rows.forEach(([a,b],n)=>{ text(g,a,140,58+n*28,10,'#57a08c','left'); g.fillStyle='#2f4a52'; text(g,b,values,58+n*28,CJK.test(b)&&b.length>9?9:11,'#2f4a52','left',null,268-values); rect(140,64+n*28,128,1,'#d4e8e4') }); text(g,tr('医嘱：{advice}', { advice: c.advice }),W/2,166,11,'#c8553a','center',null,228)
}
function sheet(g,x,y,d) { stamp(g,props.paper(112,140),x,y); doodle(art,g,x-1,y+32,d,1.7) }
function sitting(g) { back(g,scenes.parlour('art','#e6cf9f')); const list=play.drawings||[]; list.forEach((d,n)=>sheet(g,W/2+(list.length>1?(n?74:-74):0),H/2,d)) }
const MARK={koi:tr('鱼'),ring:tr('圈'),drums:tr('鼓'),race:tr('跑'),ferris:tr('轮'),contest:tr('星'),photo:tr('照'),delivery:tr('送')}
function card(g,t,wall) {
  const own=new Set(state.scene.trip.town?.stamps||[]), all=index?.town?.stamps||[]
  back(g,scenes.board()); text(g,tr('枫桥镇集章卡'),W/2,25,12,CREAM,'center',null,276)
  all.forEach(([k,name],n)=>{ const x=54+(n%4)*71, y=57+Math.floor(n/4)*63; if(own.has(k)) { g.save(); g.translate(x,y); g.rotate((noise(n,3)-.5)*.5); stamp(g,scenes.ink(n),0,0); text(g,MARK[k]||tr('枫'),0,7,19,'#c23a34','center',null,30); g.restore() } else stamp(g,scenes.slot(),x,y); text(g,name,x,y+33,9,own.has(k)?'#8a2f26':'#a58f74','center',null,68) })
  text(g,tr('五个章：红叶头饰　八个章：一节写着你们名字的车厢'),W/2,169,8.4,'#8a5a3a','center',null,276)
}
// After the race, in the order of arrival; who is still out there stands behind.
function finishers(g,t,wall) {
  back(g,scenes.meadow())
  const all=play.runners||[], order=[...(play.order||[]),...all.map((_,n)=>n).filter(n=>!play.order?.includes(n))]
  order.forEach((n,k)=>{
    const [form,name,s,shiny,,,,done]=all[n], x=46+k*76
    mon(g,form,x,152-(done!=null||s>=0?Math.abs(Math.sin(wall*5+k))*12:0),s>=0?50:40,0,'Idle',shiny)
    text(g,name,x,173,9,s>=0?SEAT[s]:CREAM,'center',DARK,72)
    if(done!=null) text(g,tr('{done} 秒', { done }),x,84,10,CREAM,'center',DARK)
    if(done!=null&&k<3) { stamp(g,props.medal(k),x,64); text(g,String(k+1),x,69,11,DARK) }
  })
}
const SCENES={koi,ring,drums,ferris,contest,photo,sort,checkup:checkupCard,sitting,card,race:finishers}
