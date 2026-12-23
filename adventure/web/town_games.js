// Panels, train prompts and keys of Maple Bridge's minigames. Rules and results (nobody loses) are
// in town_games.py on the server. This module draws snapshots, runs the local clock ahead a little
// between them, and sends keys as ['town',[key,time shown]]. Activities with a place on the map
// (race, show, check-up, portrait) shrink the panel to a strip at the bottom. When the friend plays
// alone nearby, a strip offers to join.
import { tr } from './i18n.js'
import {clock,trainAt,carAt,doodle,poser} from './town.js'
import {prize,picture,heart} from './town_rooms.js'
import {actionKey,buttonFace,sayKeys} from './pad.js'
const $=id=>document.getElementById(id), PI=Math.PI, W=320, H=184
const DARK='#2c2233', CREAM='#fff2cf', GOLD='#ffd36b', RED='#c8553a'
const mod=(a,b)=>((a%b)+b)%b, clamp=(v,a,b)=>Math.max(a,Math.min(b,v)), noise=(x,y)=>{ const v=Math.sin(x*127.1+y*311.7)*43758.5; return v-Math.floor(v) }
const SEAT=['#ffcf4d','#6fd0ff']
let send, beep, art, ids, index=null, state=null, seat=0, play=null, ride=null, raf=0, got=0, shown=0, serverT=0, look=null, turn=0, steerX=0, steerY=0, glance=0, struck=null, armed=0, invited=0, heard='', shape='', arrow=null, both=false, mateSteer=0
export function mount(transmit,sound,a,i) { send=transmit; beep=sound; art=a; ids=i }
export const active=()=>!!(play||ride)
export const playing=()=>!!play
// Replaces A / B / X / Y in hints with this player's real keys. Touch has none, and the panel
// covers the accept button, so it says to leave first.
const touchOnly=()=>!onPad()&&!couch()&&matchMedia('(pointer:coarse)').matches
export const keyed=(text,invitation=null)=>invitation&&touchOnly()?tr('同伴邀请你：{name}。离开小活动就能接受。',invitation):sayKeys(text,k=>actionKey(k,couch(),onPad()))
// Games where every push of left or right is one key press. The others read the stick.
const TAPS=new Set(['drums','sort','contest','photo'])
const taps=()=>play?.phase==='play'&&TAPS.has(play.kind)
// Returns true when the game takes single presses, so that the stick is not sent as well.
export function steer(dx,dy=0) { steerX=dx; steerY=dy; if(dx) glance=0; return taps() }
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
export const press=k=>{
  if(k!=='left'&&k!=='right'||taps()) return tap(k)
  if(play?.kind==='ferris') glance=k==='left'?-1:1
}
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
function join() { const i=state?.scene.trip?.town?.invite; if(i) { beep?.('confirm'); send('town',['join',i.id]) } }

// ---- DOM ----
const onPad=()=>document.documentElement.hasAttribute('data-gamepad'), couch=()=>+document.documentElement.dataset.couch||0
// The buttons of this round, with "leave" asking once more after its first press.
const keys=()=>play.bar.map(([k,label])=>[k,k==='b'&&asking()&&now()<armed?tr('离开？'):label])
function buttons(box,list) {
  const key=JSON.stringify(list)+onPad()
  if(box.dataset.key===key) return
  box.dataset.key=key; box.replaceChildren()
  for(const [k,label,id] of list) {
    const b=document.createElement('button'), [hint,words]=buttonFace(k,label,couch(),onPad())
    b.type='button'; b.className='tp-'+k
    if(hint) { const i=document.createElement('kbd'); i.textContent=hint; b.append(i) }
    b.append(words)
    // The join button is also pressed by its key, which clicks it (controller.js).
    if(id) { b.id=id; b.onclick=join } else b.onpointerdown=e=>{ e.preventDefault(); press(k) }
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
const compact=()=>play && play.phase!=='end' && (IN_WORLD.has(play.kind) || play.kind==='checkup' && play.phase==='play' || play.kind==='contest' && play.acts?.[seat]?.step==='show')

// field.js calls this with every snapshot.
export function update(s,me,data) {
  state=s; seat=me; index=data
  const town=s.scene.trip?.town, was=play, point=s.scene.trip?.point
  ride=town?.rides?.[me]||null; if(ride) ride={...ride,off:town.off}
  play=town?.play||null
  if(town) whistle(town,s)
  look=!play && (point?.id==='sprout_photo'||point?.id==='town_drawings'&&town?.drawings?.length) ? point.id : null
  if(play) {
    if(!was||was.id!==play.id) { shown=0; turn=0; struck=null; heard=''; armed=0; glance=0; smooth.clear(); beep?.('notice'); art.loadWild(['magikarp','butterfree',...s.players.map(p=>p.lead),...(play.runners||[]).map(r=>r[0])].filter(k=>index?.forms?.[k]),['Walk','Idle','Sleep']).catch(()=>{}) }
    if(play.phase!==was?.phase||was.id!==play.id) { serverT=play.t; got=now() } else if(play.t!==serverT) clockIn(play.t)
    cues(was)
  }
  const invite=!play&&!ride&&town?.invite
  if(invite&&invite.id!==invited) beep?.('notice')
  invited=invite?invite.id:0
  const bar=!play&&(ride||invite||town?.wait||town?.job?.mine&&!town.job.done)
  const box=$('townPlay')||(play||look||bar?ui():null)
  $('ui')?.classList.toggle('town-busy',active())
  if(!box) return
  box.classList.toggle('show',!!play||!!look); $('townBar').classList.toggle('show',!!bar)
  if(play||look) { layout(box); if(!raf) raf=requestAnimationFrame(frame) }
  if(bar) strip(town)
}
export function hide() { share(false); play=ride=look=null; $('townPlay')?.classList.remove('show'); $('townBar')?.classList.remove('show'); $('ui')?.classList.remove('town-busy') }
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
  const text=look?'':play.phase==='gather'?play.how:play.phase==='end'?[play.line,both?'':play.together].filter(Boolean).join('\n'):waitLine()||(play.kind==='sitting'&&play.oops!=null&&play.oops<1.6?tr('「哎呀，动了动了！再来——」'):play.kind==='ferris'||play.kind==='card'||play.kind==='koi'||play.kind==='ring'||play.kind==='drums'||play.kind==='sort'?'':play.kind==='race'?raceLine():'')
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
  const said=sayKeys(text,k=>actionKey(k,couch(),onPad()))
  if(line.textContent!==said) line.textContent=said
  buttons(box.lastChild,look?[]:keys())
}
// For the couch host (town_shared.js): the current round with texts, buttons and picture, or null.
export function sharedInfo() {
  const box=$('townPlay')
  if(!play||!box) return null
  const {shape,title,clock,text}=words(), gather=play.phase==='gather'
  return {id:play.id,kind:play.kind,region:state.players[seat].region,shape,title,clock,how:gather?text:'',line:gather?'':text,together:play.phase==='end'&&play.together||'',bar:keys(),pad:onPad(),steer:steerX,canvas:box.children[1]}
}
// The host merged both panels (on): hide this one and mark both players in the picture. Both can
// turn the Ferris wheel's window.
export function share(on,steer=0) {
  mateSteer=steer
  if(both===on) return
  both=on; document.body.toggleAttribute('data-town-shared',on)
}
function raceLine() { const me=play.runners?.find(r=>r[2]===seat); return !me?'':me[7]!=null?tr('跑完啦！'):me[5]?{flower:tr('{name}停下来闻花了——喊它！', { name: me[1] }),butterfly:tr('{name}追蝴蝶去了——喊它！', { name: me[1] }),nap:tr('{name}趴下打盹了——喊它！', { name: me[1] }),dance:tr('{name}跳起舞来了——喊它！', { name: me[1] })}[me[5]]:tr('第 {lap} / {laps} 圈', { lap: Math.min(play.laps,Math.floor(me[4])+1), laps: play.laps }) }
function strip(town) {
  const bar=$('townBar'), stops=index?.town?.train.stops||[], text=bar.children[1], g=bar.firstChild.getContext('2d')
  let line='', list=[], point=null
  if(!ride&&town.invite) { line=tr('{name}在玩「{title}」',{name:town.invite.name,title:town.invite.title}); list=[['y',tr('一起玩'),'joinTown']] }
  else if(ride) {
    const st=trainAt(clock(state.scene.trip,now())), stop=st.stop!=null
    line=(stop?tr('{name} · 停站中', { name: stops[st.stop].name }):tr('下一站 {name} · {n} 秒', { name: stops[st.next].name, n: Math.max(1,Math.ceil(st.left)) }))+(ride.off&&!stop?' · '+tr('到站就下'):'')
    list=[['a',ride.car?tr('挥手'):tr('拉汽笛')],['x',tr('换车厢')],...(ride.car===2?[['y',tr('叫醒爷爷')]]:[]),['b',stop?tr('下车'):ride.off?tr('再坐会儿'):tr('下站下车')]]
  } else if(town.job?.mine && !town.job.done) {
    const p=state.players[seat].pos, j=town.job; point=Math.atan2(j.y*24+12-p[1],j.x*24+12-p[0]); line=tr('把包裹送到{name}', { name: j.name })+(j.arrived?' · '+tr('小机器人已经到了'):'')
  } else { line=tr('{name} · 小火车还有 {n} 秒', { name: stops[town.wait[0]].name, n: Math.max(1,Math.ceil(town.wait[1])) }) }
  if(text.textContent!==line) text.textContent=line
  buttons(bar.lastChild,list)
  g.clearRect(0,0,36,36); g.save(); g.translate(18,18)
  const friend=!ride&&town.invite&&state.players[1-seat]
  if(friend) art.drawOn(g,()=>art.hero(art.dressed(friend.look,friend.outfit,friend.accessories),0,15,0,null,1))
  else if(point!=null) { g.rotate(point); g.fillStyle=GOLD; g.beginPath(); g.moveTo(14,0); g.lineTo(-6,-10); g.lineTo(-2,0); g.lineTo(-6,10); g.fill() }
  else { g.fillStyle='#c23a34'; g.fillRect(-13,-3,18,10); g.fillStyle='#e2563f'; g.fillRect(3,-11,10,18); g.fillStyle='#4a4653'; g.fillRect(-10,-10,5,7); g.fillStyle='#bfe8ef'; g.fillRect(5,-8,6,6); g.fillStyle='#aeb8c2'; for(const x of [-9,0,8]) { g.beginPath(); g.arc(x,9,3.6,0,7); g.fill() } }
  g.restore()
}
// Sounds: start, caught, ringed, a dance step, finish.
function cues(was) {
  if(was?.id!==play.id) return
  // On a shared screen both pages see the same round: one of them makes its sounds.
  const quiet=both&&seat!==Math.min(...play.seats)
  if(!quiet&&play.phase==='play'&&was.phase==='gather') beep?.(880,.16,0,.08)
  if(!quiet&&play.phase==='end'&&was.phase!=='end') { ;[660,880,1100].forEach((f,n)=>beep?.(f,.16,n*.1,.07)) }
  const count=play.kind==='koi'?play.fish?.filter(f=>f[4]>=0).length:play.kind==='ring'?play.items?.filter(q=>q[3]>=0).length:play.kind==='sort'?play.good:play.kind==='contest'?play.acts?.[seat]?.votes:play.kind==='photo'?Math.floor(play.count??-1):0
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
    if(look==='sprout_photo') { backdrop(g,'#e3f1ee','#cfe6e2'); picture(art,g,W/2,H/2+4,4.6) }
    else if(look) { backdrop(g,'#e9d8b6','#dcc79c'); const list=state.scene.trip.town?.drawings||[]; list.forEach((d,n)=>sheet(g,W/2+(list.length>1?(n?72:-72):0),H/2,d)) }
    else { (SCENES[play.kind]||(()=>backdrop(g,'#244b52','#1c3b42')))(g,time(),t); if(play.phase==='gather') gather(g,t) }
  })
}
function backdrop(g,a,b) { g.fillStyle=a; g.fillRect(0,0,W,H); g.fillStyle=b; for(let k=0;k<12;k++) g.fillRect(k*28,0,14,H) }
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
  const {rect,oval,line}=art, X=10, Y=16
  backdrop(g,'#a56a45','#96603e'); rect(X-6,Y-6,312,162,DARK); rect(X-4,Y-4,308,158,'#d9b98a'); rect(X,Y,300,150,'#3f9fc0')
  for(let k=0;k<26;k++) { const x=X+mod(noise(k,1)*300+wall*6,300), y=Y+noise(k,2)*150; g.globalAlpha=.25; rect(x,y,16+noise(k,3)*18,1.4,'#dff8ff') } g.globalAlpha=1
  const dt=Math.min(.12,ahead())
  for(const [x,y,a,gold,by] of play.fish||[]) {
    if(by>=0) continue
    const v=(gold?48:34)*dt, wag=Math.sin(wall*9+x)*.35
    g.save(); g.translate(X+x+Math.cos(a)*v,Y+y+Math.sin(a)*v); g.fillStyle='#1c567044'; g.beginPath(); g.ellipse(3,6,12,6,a,0,7); g.fill(); g.rotate(a)
    const body=gold?'#ffc93c':'#ef6b3c', fin=gold?'#fff0a8':'#ffd9a0'
    g.fillStyle=fin; g.beginPath(); g.moveTo(-9,0); g.lineTo(-18,-6+wag*8); g.lineTo(-15,wag*6); g.lineTo(-18,6+wag*8); g.fill(); g.beginPath(); g.ellipse(-1,-7,5,3,-.5,0,7); g.ellipse(-1,7,5,3,.5,0,7); g.fill()
    g.fillStyle=DARK; g.beginPath(); g.ellipse(0,0,12.4,7.4,0,0,7); g.fill(); g.fillStyle=body; g.beginPath(); g.ellipse(0,0,11.4,6.4,0,0,7); g.fill(); g.fillStyle='#ffffff55'; g.beginPath(); g.ellipse(-1,-2,7,2,0,0,7); g.fill()
    g.fillStyle='#fff'; for(const s of [-3.6,3.6]) { g.beginPath(); g.arc(6.4,s,2.3,0,7); g.fill() } g.fillStyle=DARK; for(const s of [-3.8,3.8]) g.fillRect(6.6,s-.8,1.7,1.7)
    g.strokeStyle=fin; g.lineWidth=1; for(const s of [-1,1]) { g.beginPath(); g.moveTo(10,s*3); g.quadraticCurveTo(15,s*4,17,s*(7+wag*4)); g.stroke() } g.restore()
  }
  for(const [i,[x,y,tool,life,dip,torn]] of Object.entries(play.hands||{})) {
    const [sx,sy]=glide(i,x,y), px=X+sx, py=Y+sy, age=since(dip), down=age<.42?Math.sin(clamp(age/.42,0,1)*PI):0, color=SEAT[i]
    if(age<.9) { g.globalAlpha=1-age/.9; g.strokeStyle='#efffff'; g.lineWidth=2; for(const r of [1,.6]) { g.beginPath(); g.ellipse(px,py,(tool==='net'?12:22)+age*(tool==='net'?22:62)*r,8+age*(tool==='net'?14:44)*r,0,0,7); g.stroke() } g.globalAlpha=1 }
    const lift=10*(1-down); g.globalAlpha=.25; oval(px+4,py+7,15,9,'#0d3b52'); g.globalAlpha=1
    line(px+9,py-lift+8,px+34,py-lift+38,DARK,6); line(px+9,py-lift+8,px+34,py-lift+38,color,3.6)
    if(tool==='net') { g.lineWidth=4; g.strokeStyle=DARK; g.beginPath(); g.ellipse(px,py-lift,16,14,0,0,7); g.stroke(); if(!torn) { g.globalAlpha=.45+.09*life; oval(px,py-lift,15,13,'#fffdf4'); g.globalAlpha=1; for(let k=0;k<5-life;k++) oval(px-8+k*5,py-lift+(k%2?4:-4),2.4,2.2,'#8fcbe0') } else for(let k=0;k<5;k++) line(px+Math.cos(k*1.26)*14,py-lift+Math.sin(k*1.26)*12,px+Math.cos(k*1.26)*7,py-lift+Math.sin(k*1.26)*6,'#fffdf4',2); g.lineWidth=2; g.strokeStyle=color; g.beginPath(); g.ellipse(px,py-lift,16,14,0,0,7); g.stroke() }
    else { oval(px,py-lift,14,11,DARK); oval(px,py-lift,12.6,9.6,'#c98a55'); oval(px-2,py-lift-2,8,5,'#e0a868') }
  }
  const caught=(play.fish||[]).filter(f=>f[4]>=0)
  caught.forEach((f,n)=>{ oval(28+n*19,176,9,6,DARK); oval(28+n*19,175.4,8,5,'#d8f2f8'); mon(g,'magikarp',28+n*19,179-Math.abs(Math.sin(wall*6+n))*3,17,0,'Idle',!!f[3]) })
}
const RX=(x,d)=>W/2+x*126*(1-.38*d), RY=d=>158-d*104
function ring(g,t,wall) {
  const {rect,oval,line}=art
  backdrop(g,'#d9534a','#f7ecd2'); rect(0,34,W,H,'#6b4131'); g.fillStyle='#a56a45'; g.beginPath(); g.moveTo(40,36); g.lineTo(280,36); g.lineTo(318,H); g.lineTo(2,H); g.fill()
  for(let d=0;d<3;d++) { const y=RY(.3+d*.28)+4; rect(30-d*0,y,260,2,'#8a5538') }
  ;[...(play.items||[])].sort((a,b)=>b[2]-a[2]).forEach(([k,x,d,by])=>{ const px=RX(x,d), py=RY(d), s=2.1*(1-.3*d); oval(px,py+1,13*(1-.3*d),4,'#00000044'); prize(art,g,k,px,py,s); if(by>=0) { g.strokeStyle=DARK; g.lineWidth=5; g.beginPath(); g.ellipse(px,py-2,15*(1-.3*d),5,0,0,7); g.stroke(); g.strokeStyle=SEAT[by]; g.lineWidth=3; g.stroke() } })
  const hands=Object.entries(play.hands||{})
  hands.forEach(([i,[left,step,s0,aim,power,hit]],n)=>{
    const s=since(s0), color=SEAT[i], bx=W/2+(hands.length>1?(+i?22:-22):0), by=176, a=step==='aim'?Math.sin(s*2.1):aim
    if(step==='aim'||step==='power') {
      const ex=RX(a,.9), ey=RY(.9); g.globalAlpha=.8; g.setLineDash([5,5]); line(bx,by-10,ex,ey,color,2.4); g.setLineDash([]); g.globalAlpha=1
      g.save(); g.translate(bx+(ex-bx)*.24,by-10+(ey-by+10)*.24); g.rotate(Math.atan2(ey-by,ex-bx)); g.fillStyle=color; g.beginPath(); g.moveTo(10,0); g.lineTo(-5,-7); g.lineTo(-5,7); g.fill(); g.restore()
    }
    if(step==='power') {
      // Where the ring would land right now; a prize within reach lights up.
      const q=s*.75%2, p=q<1?q:2-q, lx=RX(aim,p), ly=RY(p), z=1-.3*p
      const hot=(play.items||[]).find(([,x,d,by])=>by<0&&Math.abs(x-aim)<.26&&Math.abs(d-p)<.15)
      if(hot) { g.strokeStyle=GOLD; g.lineWidth=2.5; g.beginPath(); g.ellipse(RX(hot[1],hot[2]),RY(hot[2])+1,17*z,6*z,0,0,7); g.stroke() }
      g.strokeStyle=DARK; g.lineWidth=4.4; g.beginPath(); g.ellipse(lx,ly-2,14*z,5.4*z,0,0,7); g.stroke(); g.strokeStyle=color; g.lineWidth=2.6; g.stroke()
    }
    const mx=+i?W-20:8
    rect(mx-1,58,14,102,DARK); rect(mx,59,12,100,'#24485a'); for(let d=0;d<3;d++) { const p=.3+.28*d; rect(mx,159-(p+.1)*100,12,20,'#4f8f6a') }
    if(step==='power'||step==='fly') { const k=s*.75%2, p=step==='power'?(k<1?k:2-k):power; rect(mx-3,158-p*100,18,4,color) }
    let rx=bx, ry=by-12, tilt=1
    if(step==='fly') { const q=clamp(s/.75,0,1), tx=RX(aim,power), ty=RY(power); rx=bx+(tx-bx)*q; ry=by-12+(ty-by+12)*q-Math.sin(q*PI)*46; tilt=1+Math.sin(q*9)*.4; if(q===1) { if(!hit) { rx+=Math.min(1,s-.75)*50; ry+=Math.min(1,s-.75)*22 } else { text(g,tr('套中了！'),tx,ty-34-(s-.75)*12,13,GOLD,'center',DARK); rx=-99 } } }
    if(left||step==='fly') { g.strokeStyle=DARK; g.lineWidth=5; g.beginPath(); g.ellipse(rx,ry,13,5*tilt,0,0,7); g.stroke(); g.strokeStyle=color; g.lineWidth=3; g.stroke() }
    for(let k=0;k<left;k++) { g.strokeStyle=color; g.lineWidth=2; g.beginPath(); g.ellipse((+i?W-34:36)+(+i?-1:1)*k*9,H-8,4,3,0,0,7); g.stroke() }
  })
}
const LANE=[W/2-52,W/2+52], LINE_Y=136
function drums(g,t,wall) {
  const {rect,oval}=art, beat=play.beat||.56, pulse=1-mod(t/beat,1)
  backdrop(g,'#7a2a3a','#8a3346'); for(let k=0;k<6;k++) { const x=20+k*56; oval(x,14+Math.sin(wall+k)*2,9,10,DARK); oval(x,14+Math.sin(wall+k)*2,8,9,k%2?'#ffc85a':'#ff9b4a') }
  // When merged, the friend's step is drawn from the server's record.
  const mate=both?play.last?.[1-seat]:null, stepped=side=>struck?.lane===side&&now()-struck.at<.16||mate?.[1]===side&&t-mate[0]<.2
  LANE.forEach((x,n)=>{ g.globalAlpha=.35; rect(x-24,0,48,LINE_Y,n?'#2d7f86':'#d8912c'); g.globalAlpha=1; const hit=stepped(n?'right':'left'); oval(x,LINE_Y+10,37,24,DARK); oval(x,LINE_Y+8,34,21,'#b8322f'); oval(x,LINE_Y+(hit?8:5),28+pulse*1.6,16,DARK); oval(x,LINE_Y+(hit?8:5),26.6+pulse*1.6,14.6,hit?GOLD:'#fbeed0'); text(g,n?tr('右'):tr('左'),x,LINE_Y+11,13,n?'#2d7f86':'#b8691c') })
  // Remove drum notes already hit. When merged, only after both hit them; whoever was first gets a
  // heart in their own colour beside it.
  const who=both?play.seats:[seat], hits=i=>new Map([...(i===seat&&guess?.id===play.id?guess.hits:[]),...(play.hits?.[i]||[])]), mine=who.map(hits), other=both?null:hits(1-seat)
  ;(play.notes||[]).forEach(([at,lane],n)=>{ const dy=(at-t)*96, y=LINE_Y+5-dy, x=LANE[lane]
    const age=t-at
    if(age<.6&&age>-.3) mine.forEach((got,k)=>{ if(!got.has(n)) return; const good=got.get(n)>1, right=both?who[k]:lane; g.globalAlpha=clamp(1-age/.6,0,1); text(g,good?tr('咚！'):tr('哒'),x+(right?46:-46),LINE_Y-6-age*24,good?15:12,both?SEAT[who[k]]:good?GOLD:CREAM,'center',DARK); g.globalAlpha=1 })
    if(mine.every(got=>got.has(n))) return
    if(y<-12||y>H+6) return; g.globalAlpha=y>LINE_Y+20?.35:1; oval(x,y,15,12,DARK); oval(x,y,13.4,10.4,lane?'#4fc0b4':'#ffb347'); oval(x-3,y-3,5,3,'#ffffff99'); if(other?.has(n)) heart(g,x+15,y-6,2.4,SEAT[1-seat]); if(both) who.forEach((i,k)=>mine[k].has(n)&&heart(g,x+(i?17:-17),y-6,3,SEAT[i])); g.globalAlpha=1 })
  const miss=guess?.id===play.id&&guess.miss, late=miss?now()-miss.at:1
  if(late<.5) text(g,miss.early?tr('早了一点'):tr('晚了一点'),LANE[miss.lane]+(miss.lane?52:-52),LINE_Y-8-late*20,11,CREAM,'center',DARK)
  if(play.phase==='play'&&t<beat*3.6) text(g,[tr('先听'),tr('三'),tr('二'),tr('一')][clamp(Math.floor(t/beat),0,3)],W/2,82,22,CREAM,'center',DARK)
  // A soft tick on every beat; the creatures dance on both sides.
  if(play.phase==='play') { const n=Math.floor(t/beat); if(drums.id!==play.id||drums.n!==n) { if(drums.id===play.id&&!(both&&seat!==Math.min(...play.seats))) beep?.(n%4?330:440,.05,0,.05); drums.id=play.id; drums.n=n } }
  const list=state.players.filter((p,i)=>play.seats.includes(i)||state.solo)
  list.forEach((p,n)=>mon(g,p.lead,n?W-34:34,H-12-Math.abs(Math.sin(t/beat*PI))*13,42,[7,0,1,0][Math.floor(t/beat)%4],'Idle',p.shiny))
  if(play.phase==='end') { backdrop(g,'#7a2a3a','#8a3346'); oval(W/2,122,136,22,'#5e1f2e'); play.seats.forEach((i,n)=>{ const x=W/2+(play.seats.length>1?(n?70:-70):0); mon(g,state.players[i].lead,x,120-Math.abs(Math.sin(wall*4+n))*12,70,0,'Idle',state.players[i].shiny); text(g,tr('踩中 {n} 下',{n:(play.hits?.[i]||[]).length}),x,164,15,SEAT[i],'center',DARK,130) }) }
}
function ferris(g,t) {
  const {rect,oval,line}=art, k=clamp(t/(play.length||34),0,1), up=Math.sin(k*PI), night=isNight(), mins=state.scene.minutes??720, dusk=mins>=990&&mins<1140
  const pull=clamp((steerX||glance)+(both?mateSteer:0),-1,1); turn=clamp(turn+pull*.02,-1,1); if(!pull) turn*=.996
  const sky=g.createLinearGradient(0,0,0,H); sky.addColorStop(0,night?'#16244a':dusk?'#5a5a9a':'#6fc0ea'); sky.addColorStop(1,night?'#3b4d7a':dusk?'#ffb27a':'#e2f6f6'); g.fillStyle=sky; g.fillRect(0,0,W,H)
  const px=-turn*110
  if(night) for(let n=0;n<40;n++) rect(mod(noise(n,1)*W*1.6+px*.2,W*1.2)-20,noise(n,2)*80,1.6,1.6,noise(n,Math.floor(now()*2))>.2?'#fff6cf':'#8fa0cf')
  const h=112+up*24-24
  // Places already visited line up on the horizon.
  g.fillStyle=night?'#23406a':'#4fa3cf'; g.fillRect(0,h-6,W,12)
  const far=(x,fn)=>{ g.save(); g.translate(W/2+x+px,h); g.globalAlpha=clamp((up-.35)*2.6,0,1); fn(); g.restore(); g.globalAlpha=1 }
  g.fillStyle=night?'#2c4a55':'#8fbf8a'; g.beginPath(); g.moveTo(0,H); for(let x=0;x<=W;x+=8) g.lineTo(x,h+4-Math.sin((x-px)*.021)*7-Math.sin((x-px)*.05)*3); g.lineTo(W,H); g.fill()
  far(-190,()=>{ rect(-3,-34,8,34,'#f4efe0'); rect(-3,-26,8,5,'#d9493c'); rect(-3,-14,8,5,'#d9493c'); rect(-5,-39,12,6,'#ffe58a'); label(tr('潮汐镇'),1) })
  far(-92,()=>{ oval(0,-2,30,5,'#8fd8f0'); for(let n=0;n<4;n++) oval(-18+n*12,-3+n%2*2,2,1,'#fff'); label(tr('星落湖'),0) })
  far(0,()=>{ for(const x of [-14,14]) { rect(x-3,-20,7,20,'#fff2dc'); for(let n=0;n<4;n++) { const a=now()*.8+n*PI/2+x; line(x,-20,x+Math.cos(a)*13,-20+Math.sin(a)*13,'#fff',2.4) } } label(tr('风车草原'),0) })
  far(96,()=>{ g.fillStyle='#6b4b3a'; g.beginPath(); g.moveTo(-20,-10); g.lineTo(18,-15); g.lineTo(12,0); g.lineTo(-14,0); g.fill(); line(-2,-12,4,-34,'#6b4b3a',2.6); label(tr('沉船湾'),0) })
  far(196,()=>{ g.fillStyle='#8fa3bd'; g.beginPath(); g.moveTo(-34,0); g.lineTo(-6,-46); g.lineTo(8,-26); g.lineTo(18,-38); g.lineTo(40,0); g.fill(); g.fillStyle='#fff'; g.beginPath(); g.moveTo(-6,-46); g.lineTo(-13,-34); g.lineTo(2,-34); g.fill(); label(tr('北风山'),0) })
  function label(s) { text(g,s,0,14,9,'#fffaf0','center','#2a4a5a') }
  // The town below: smaller with height, the train going round.
  const z=1.35-up*.6, base=h+30+up*8
  for(let n=0;n<34;n++) { const x=W/2+(noise(n,4)-.5)*520*z+px*1.3, y=base+noise(n,5)*52*z; if(x<-20||x>W+20) continue; const c=['#c8553a','#d8912c','#3f7a86','#7a5a9a','#b5517a'][n%5]; if(n%3===0) { oval(x,y-5*z,9*z,8*z,n%2?'#e88a35':'#d9532f'); continue } rect(x-8*z,y-9*z,16*z,10*z,'#f3dcb8'); g.fillStyle=c; g.beginPath(); g.moveTo(x-10*z,y-9*z); g.lineTo(x,y-18*z); g.lineTo(x+10*z,y-9*z); g.fill(); rect(x-2*z,y-5*z,4*z,5*z,night?'#ffe08a':'#6b4131') }
  for(let n=0;n<5;n++) { const a=now()*.5-n*.16, x=W/2+Math.cos(a)*120*z+px*1.3, y=base+22*z+Math.sin(a)*18*z; rect(x-5*z,y-6*z,10*z,6*z,['#b8322f','#2d7f86','#d8912c','#6b4f96','#c4472f'][n]) }
  // The window frame of the car, and everyone leaning at it.
  const sway=Math.sin(now()*.9)*2; rect(0,0,W,9,RED); rect(0,9,W,3,GOLD); for(const x of [0,W/2-3,W-8]) rect(x,0,x===W/2-3?6:8,H,RED); rect(0,H-32,W,32,DARK); rect(0,H-30,W,30,'#8e3a2c'); rect(0,H-30,W,5,'#e0a45c')
  const who=state.players.filter((p,i)=>play.seats.includes(i)||state.solo); who.forEach((p,n)=>{ const x=W/2+(who.length>1?(n?66:-66):0); art.hero(art.dressed(p.look,p.outfit,p.accessories),x-16,H-6+sway*.4,turn<-.25?3:turn>.25?5:4,null,2); mon(g,p.lead,x+24,H-24+sway*.4-Math.abs(Math.sin(now()*3))*(up>.8?4:0),30,turn<-.25?3:turn>.25?5:4,'Idle',p.shiny) })
  if(up>.965) text(g,tr('最高处！'),W/2,34,15,CREAM,'center',DARK)
}
const isNight=()=>{ const m=state?.scene.minutes??720; return m<330||m>=1140 }
function contest(g,t,wall) {
  const {rect,oval}=art; backdrop(g,'#8a2f4a','#a43c5a'); rect(0,H-44,W,44,DARK); rect(0,H-42,W,12,'#e0b27a'); rect(0,H-30,W,30,'#a56a45')
  const list=Object.entries(play.acts||{})
  list.forEach(([i,a],n)=>{ const x=list.length>1?W/2+(n?78:-78):W/2, y=H-36; g.globalAlpha=.25; g.fillStyle='#fff6c0'; g.beginPath(); g.moveTo(x-10,0); g.lineTo(x+10,0); g.lineTo(x+46,y+4); g.lineTo(x-46,y+4); g.fill(); g.globalAlpha=1; oval(x,y+2,40,7,'#ffe9a8')
    poser(art,g,{...a,pose:a.step==='hat'?'':a.pose},state.players[+i],ids[a.form],x,y,wall,2); const word=a.step==='hat'?a.hatName:a.step==='pose'?a.poseName:a.step==='wait'?tr('准备好了！'):'' ; if(word) { text(g,a.step==='wait'?word:'◀ '+word+' ▶',x,H-10,12,both||+i===seat?SEAT[i]:CREAM,'center',DARK) }
    if(play.phase==='end'||a.step==='show') { text(g,a.award,x,26,list.length>1?9:13,GOLD,'center',DARK,list.length>1?148:W-16); for(let k=0;k<12;k++) heart(g,x-38+(k%6)*15,40+Math.floor(k/6)*12,3.4,'#ff7f94') } })
}
// The group photo, used in the viewfinder, on the print and in the journal.
function bridge(g,night) {
  const {rect,oval}=art, sky=g.createLinearGradient(0,0,0,H); sky.addColorStop(0,night?'#1b2850':'#8fd0ee'); sky.addColorStop(1,night?'#4a5a8a':'#fff0d0'); g.fillStyle=sky; g.fillRect(0,0,W,H)
  for(let k=0;k<30;k++) { const x=noise(k,6)*W, y=52+noise(k,7)*34; oval(x,y,22,17,['#d9532f','#e88a35','#c23a34','#f0b445'][k%4]); oval(x-5,y-5,10,7,'#ffffff22') }
  rect(0,96,W,H,night?'#2c4a7a':'#6fb8d8'); for(let k=0;k<16;k++) rect(noise(k,8)*W,100+noise(k,9)*24,22,1.6,'#ffffff77'); rect(0,140,W,H,'#8a3a2c'); for(let k=0;k<27;k++) rect(k*12,142,11,H,['#c2553c','#cf6446','#b64a36'][k%3])
  for(let k=0;k<9;k++) { rect(k*40-3,104,8,40,'#5a2222'); rect(k*40-2,104,5,39,'#d8493a') } for(const y of [106,122]) { rect(0,y,W,7,'#5a2222'); rect(0,y+1,W,4,'#ef6a4f') }
}
function group(g,snap,wall) {
  const {line}=art
  snap.seats.forEach((p,n)=>{ const x=W/2+(snap.seats.length>1?(n?52:-52):-14), y=170, hop=p.pose==='jump'?20:0, dir=n?-1:1, hug=p.pose==='hug'; art.hero(art.dressed(p.look,p.outfit,p.accessories),x,y-hop,p.pose==='back'?4:hug?(dir>0?2:6):0,null,2.4)
    if(p.pose==='peace') { const hx=x+dir*20, hy=y-46; line(x+dir*13,y-26,hx,hy,'#ffd9b0',4.4); line(hx,hy,hx-3,hy-9,'#ffd9b0',2.6); line(hx,hy,hx+4,hy-9,'#ffd9b0',2.6) }
    mon(g,p.form,x-dir*(hug?24:44),y+(hug?-1:2)-hop*.8,hug?46:48,p.pose==='back'?4:hug?(dir>0?6:2):0,'Idle',p.shiny,wall); if(hug) heart(g,x-dir*12,y-66,4,'#ff7f94') })
}
function photo(g,t,wall) {
  const snap=play.snap
  if(play.phase==='end'&&snap) { backdrop(g,'#6b4131','#5e392b'); g.save(); g.translate(W/2,H/2); g.rotate(-.035); g.scale(.84,.84); g.fillStyle='#00000055'; g.fillRect(-W/2-5,-H/2-3,W+20,H+20); g.fillStyle='#fffaf0'; g.fillRect(-W/2-8,-H/2-8,W+16,H+16); g.translate(-W/2,-H/2); g.beginPath(); g.rect(0,0,W,H); g.clip(); bridge(g,snap.night); group(g,snap,0); g.restore(); return }
  bridge(g,isNight()); const who=state.solo?[0,1]:play.seats; group(g,{seats:who.map(i=>{ const p=state.players[i]; return {look:p.look,outfit:p.outfit,accessories:p.accessories,form:p.lead,shiny:p.shiny,pose:(play.pose?.[i]||['peace'])[0]} })},wall)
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
  const {rect,oval,line}=art; backdrop(g,'#e6f0f0','#dbe8e9'); rect(W/2-26,0,52,118,'#4f7f86'); rect(W/2-24,0,48,116,'#38565e'); for(let k=0;k<8;k++) rect(W/2-24,mod(k*16+wall*30,120)-4,48,2,'#5d7f88')
  for(const [x,c,d,w] of [[62,'#e2563f','#ffd0c4',tr('红')],[W-62,'#4a86d0','#cfe2ff',tr('蓝')]]) { oval(x,152,48,22,DARK); oval(x,150,46,20,d); oval(x,146,40,14,c); oval(x,146,38,12,'#00000022'); rect(x-46,150,92,22,DARK); rect(x-44,150,88,20,d); text(g,x<W/2?'◀ '+w:w+' ▶',x,165,13,c) }
  for(const [at,blue,to,when] of play.items||[]) {
    const age=t-at; if(age<0) continue
    let x=W/2, y=-8+age/(play.fall||1.9)*122
    if(to!=null) { const q=clamp((t-when)/.45,0,1), sy=-8+(when-at)/(play.fall||1.9)*122; x=W/2+(to?W/2-62:62-W/2)*q; y=sy+(142-sy)*q-Math.sin(q*PI)*30; if(q>=1) { if(t-when<1) text(g,to===blue?'✓':tr('吃掉了'),x,130-(t-when)*16,to===blue?16:11,to===blue?'#3f8a5a':'#8a5a3a','center','#fff'); if(t-when>.5) continue } } else if(age>(play.fall||1.9)) { y=114+Math.min(40,(age-1.9)*70); g.globalAlpha=clamp(1-(age-1.9),0,1) }
    const c=blue?'#4a86d0':'#e2563f'; oval(x,y,11,10.6,DARK); oval(x,y,9.8,9.4,c); oval(x-3,y-3.6,3.4,2.4,'#ffffffaa'); line(x,y-9,x+3,y-15,'#4f8f56',2.4); oval(x+6,y-14,4,2.2,'#7cc25a'); g.globalAlpha=1
  }
  const arm=(play.items||[]).filter(q=>q[2]!=null).at(-1), lean=arm&&t-arm[3]<.35?(arm[2]?1:-1)*26:0; line(W/2-34,H,W/2-34+lean*.4,100,DARK,9); line(W/2-34,H,W/2-34+lean*.4,100,'#fff',6); oval(W/2-34+lean*.4,98,7,7,'#57b79c')
  // the number goes to the upper right: the claw's rod is in the middle at the bottom
  text(g,tr('分好 {good} / {total}', { good: play.good||0, total: play.total||18 }),W-10,20,12,'#2f5a62','right','#fff')
  if(play.clap!=null&&t-play.clap<.8) { const q=t-play.clap; text(g,tr('击掌！'),W/2,74-q*18,17,GOLD,'center',DARK); heart(g,W/2-34,66-q*22,4,SEAT[0]); heart(g,W/2+34,66-q*22,4,SEAT[1]) }
  if(play.seats.length>1) for(const i of play.seats) mon(g,state.players[i].lead,W/2+(i?62:-62),116,30,0,'Idle',state.players[i].shiny)
  else mon(g,state.players[seat].lead,W/2+42,H-24,30,0,'Idle',state.players[seat].shiny)
}
function checkupCard(g,t,wall) {
  const {rect,oval}=art, c=play.card; backdrop(g,'#e3f1ee','#d4e8e4'); rect(38,8,244,168,'#4f7f86'); rect(40,10,240,164,'#fffefa'); rect(40,10,240,22,'#57b79c'); text(g,tr('伙伴体检卡'),W/2,26,13,'#fff')
  if(!c) { mon(g,play.form,W/2,130,72,0,'Idle',play.shiny); return }
  oval(88,112,34,9,'#cdeee6'); mon(g,play.form,88,116-Math.abs(Math.sin(wall*3))*3,62,0,'Idle',play.shiny); text(g,play.name,88,140,12,'#2f5a62')
  g.font='bold 10px system-ui'; const values=Math.max(166,146+Math.max(...c.rows.map(([a])=>g.measureText(a).width)))
  c.rows.forEach(([a,b],n)=>{ text(g,a,140,58+n*28,10,'#57a08c','left'); g.fillStyle='#2f4a52'; text(g,b,values,58+n*28,CJK.test(b)&&b.length>9?9:11,'#2f4a52','left',null,268-values); rect(140,64+n*28,128,1,'#d4e8e4') }); text(g,tr('医嘱：{advice}', { advice: c.advice }),W/2,166,11,'#c8553a','center',null,228)
}
function sheet(g,x,y,d) { const {rect}=art; rect(x-55,y-70,110,140,'#00000033'); rect(x-57,y-73,112,140,'#fffaf0'); rect(x-14,y-79,26,10,'#ffd36bcc'); doodle(art,g,x-1,y+32,d,1.7) }
function sitting(g) { backdrop(g,'#e9d8b6','#dcc79c'); if(play.drawing) sheet(g,W/2,H/2,play.drawing) }
const MARK={koi:tr('鱼'),ring:tr('圈'),drums:tr('鼓'),race:tr('跑'),ferris:tr('轮'),contest:tr('星'),photo:tr('照'),delivery:tr('送')}
function card(g,t,wall) {
  const {rect,oval}=art, own=new Set(state.scene.trip.town?.stamps||[]), all=index?.town?.stamps||[]
  backdrop(g,'#c8553a','#bd4c33'); rect(14,8,292,168,DARK); rect(16,10,288,164,'#fff6e0'); rect(16,10,288,20,RED); text(g,tr('枫桥镇集章卡'),W/2,24,12,CREAM,'center',null,276)
  all.forEach(([k,name],n)=>{ const x=54+(n%4)*71, y=57+Math.floor(n/4)*63; if(own.has(k)) { g.save(); g.translate(x,y); g.rotate((noise(n,3)-.5)*.5); oval(0,0,23,23,'#c23a34'); oval(0,0,20,20,'#fff2cf'); g.strokeStyle='#c23a34'; g.lineWidth=1.4; g.beginPath(); g.arc(0,0,17,0,7); g.stroke(); text(g,MARK[k]||tr('枫'),0,7,19,'#c23a34','center',null,30); g.restore() } else { g.setLineDash([4,4]); g.strokeStyle='#c9ab84'; g.lineWidth=1.6; g.beginPath(); g.arc(x,y,22,0,7); g.stroke(); g.setLineDash([]) } text(g,name,x,y+33,9,own.has(k)?'#8a2f26':'#a58f74','center',null,68) })
  text(g,tr('五个章：红叶头饰　八个章：一节写着你们名字的车厢'),W/2,169,8.4,'#8a5a3a','center',null,276)
}
// After the race, in the order of arrival; who is still out there stands behind.
function finishers(g,t,wall) {
  backdrop(g,'#7fbf7a','#74b370'); art.oval(W/2,150,146,20,'#c96a48')
  const all=play.runners||[], order=[...(play.order||[]),...all.map((_,n)=>n).filter(n=>!play.order?.includes(n))]
  order.forEach((n,k)=>{
    const [form,name,s,shiny,,,,done]=all[n], x=46+k*76
    mon(g,form,x,152-(done!=null||s>=0?Math.abs(Math.sin(wall*5+k))*12:0),s>=0?50:40,0,'Idle',shiny)
    text(g,name,x,173,9,s>=0?SEAT[s]:CREAM,'center',DARK,72)
    if(done!=null) text(g,tr('{done} 秒', { done }),x,84,10,CREAM,'center',DARK)
    if(done!=null&&k<3) { art.oval(x,64,10,10,DARK); art.oval(x,64,8.6,8.6,[GOLD,'#dfe6ea','#e0a068'][k]); text(g,String(k+1),x,68,11,DARK) }
  })
}
const SCENES={koi,ring,drums,ferris,contest,photo,sort,checkup:checkupCard,sitting,card,race:finishers}
