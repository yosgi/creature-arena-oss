// Dialogue: the story box, conversations in the sheet, and reading together in couch play, where
// the host shows one box for both seats (talk.js).
import { tr, idOf, language, SOURCE } from '../i18n.js'
import { map, art } from '../world.js'
import { bandPicture } from '../town_rooms.js'
import * as pad from '../pad.js'
import { talkVoice } from '../story_music.js'
import { $, send, beep, state, seat as mySeat, DIFFICULTY_LABEL } from './context.js'
import { fillIcons } from './creature_card.js'
import { dim, finish, reveal } from '../reveal.js'
import { SLOTS, HOLD, BOTH, drawChoices, paintChoices, jointHint, ownHint } from '../choices.js'
import { forgetSpeaker, whoIs, speakerNow, showSpeaker, talkFace } from './speaker.js'

let storyPoint=null, storyLine=0
// What was being read (dialogue and line) before the page was rebuilt, to continue there.
let reading=null
// How far the last talk was read before it was closed. After a change of the team in the middle (point.on)
// the same talk goes on there. opened: the line with which this one began.
let left=null, opened=0, openedAt=0
const JUST=2000 // ms after which a talk that went on is one like any other
export function forgetStory() {
  reading=left=null
  storyPoint=null
  storyLine=0
}
// The page is rebuilt: remember what was being read.
export function keepReading() {
  if(storyPoint)reading={point:storyPoint,line:storyLine}
  leaveOff()
  storyPoint=null
  storyLine=0
}
// Where a page may end: after a sentence, also when a quotation mark or space follows.
function pageEnd(text) {
  let end=0
  for(const m of text.matchAll(/[。！？；]|[.!?;][”"’)]*(?= |$)/g))end=m.index+m[0].length
  return end
}
export const readOn=(was,point)=>was?.point.ticket===point.ticket?was:null
// Merging couch dialogues (talk.js). sheetTalk: the dialogue open in the card; together: callback
// while the host shows both as one; heldUntil: the partner has just paged or closed it, so ignore
// confirm until then, or two near-simultaneous presses would skip a line.
let sheetTalk=null, together=null, heldUntil=0
const TURN_HOLD=350
// Two or more choices take no confirm for this time (ms) after they can be read; a confirm within it
// restarts it.
const CHOICE_HOLD=450
// A new line comes phrase by phrase (reveal.js). Whoever presses meanwhile sees all of it at once, and
// the next press turns the page: no press is lost, and none skips words nobody saw. Only the first line
// of a talk takes no press for a moment, for that one was still meant for the map.
// Two who read together both need the time to read: a line stays a little after all of it is there.
// A press meanwhile is kept, only the latest, and turns the page then.
const FIRST_HOLD=450, SHOWN_HOLD=120, SHARED_HOLD=700, LAST_PHRASE=450
// Whoever hurries through the result of a battle still presses when the next talk is there. Those presses
// belong to the result until they pause for a moment, but no longer than CALM.
const PAUSE=350, CALM=1500
let resultAt=-Infinity
export const resultClosed=()=>{ resultAt=performance.now() }
let lineUntil=0, firstUntil=0, lineBox=null, early=false
let restUntil=0, choiceFrom=0, kept=null
export const lineHeld=()=>performance.now()<lineUntil
function showLine() {
  if(!lineHeld()||early)return
  const now=performance.now()
  early=true
  lineUntil=now+SHOWN_HOLD
  restUntil=now+SHARED_HOLD
  choiceFrom=now+CHOICE_HOLD
  if(lineBox)finish(lineBox)
}
// Before anything a press does here: true when it only showed the rest of the line, or came too soon.
// again: what the press does, for one that is kept.
function pressedEarly(again=null) {
  if(waits)return true
  const now=performance.now()
  if(now<firstUntil){
    if(now-resultAt<CALM)firstUntil=Math.max(firstUntil,Math.min(now+PAUSE,resultAt+CALM))
    return true
  }
  if(lineHeld()&&!early){showLine();return true}
  if(again&&together&&now<restUntil){kept={box:lineBox,again};return true}
  return lineHeld()
}
function turnKept() {
  if(!kept||performance.now()<restUntil)return
  const {box,again}=kept
  kept=null
  if(box===lineBox&&box.isConnected&&!box.hidden&&(box===$('storyDialogue')||$('fieldSheet')?.open))again()
}
// The friend's page still brings this line, heard here before: it comes for both.
export function talkComing(ms) {
  if(early||kept||!lineBox)return
  const now=performance.now()
  if(lineUntil>=now+ms-60)return
  lineTimes(now,ms)
  dim(lineBox,ms)
}
function lineTimes(now,hold) {
  lineUntil=now+hold
  restUntil=(hold?lineUntil-LAST_PHRASE:now)+SHARED_HOLD
  choiceFrom=lineUntil+CHOICE_HOLD
}
// The friend, who reads the same, has had the whole line shown.
export const talkShown=showLine
// Choosing (choices.js): the rows on screen, what this trainer holds, and for a decision of both
// the state of the two trainers from the server.
let picks=null, holding=null, pointed=false, sentHold=0, pledges=null, pledgesAt=0, armed=false, shortAt=-9999
// A press that began before the answers could be chosen never becomes an answer, however long it lasts: it may
// have been meant for the page before. Once that would matter the small print says to let go first.
let stuck=false, soon=false // by a key; by a finger or the mouse
export const pressStuck=()=>!!picks&&(stuck||soon)&&performance.now()>=choiceFrom
const later=/^(later|dismiss|awake|leave)$/
let movedRow=null // {from, at}: a held key whose answer has another place since the page was drawn anew
// The rows this page offers now, or null. A talk with one answer has none: A simply goes on.
export const choosing=()=>{
  if(!picks)return null
  if(waits){ holding=null; armed=false; return null }
  // A reward card covers the page: nothing is chosen behind it, and afterwards only by a new press.
  if($('catchReward')?.classList.contains('show')&&!(picks.inSheet&&!$('catchReward').open)){ holding=null; armed=false; return null }
  if(!picks.box.isConnected||picks.box.hidden||picks.inSheet&&!$('fieldSheet')?.open)picks=holding=null
  return picks
}
// buttons: the plain buttons of these choices, clicked once a row is full; they stay in the page,
// out of sight. inSheet: in the card instead of the story box.
function offerChoices(box,buttons,{joint=null,own=null,leave,inSheet=false}) {
  picks=holding=movedRow=null
  armed=stuck=false
  // More answers than keys (the floors of a lift): a grid with a cursor, here and in talk.js.
  box.classList.toggle('many',buttons.length>SLOTS.length)
  if(buttons.length<2||buttons.length>SLOTS.length)return
  if(joint)buttons.sort((a,b)=>(joint.cmds.indexOf(a.dataset.resolve)+1||9)-(joint.cmds.indexOf(b.dataset.resolve)+1||9))
  const out=buttons.length<SLOTS.length?'x':'start'
  picks={box,buttons,joint,own,leave,out,inSheet,rows:buttons.map(b=>[b.textContent,b.dataset.difficulty,'shut' in b.dataset]),
    // An answer such as "later" already leaves; a second way out would only be one more key to read.
    way:joint?joint.host!=null?tr('先不玩了'):tr('先商量一下'):buttons.some(b=>later.test(b.dataset.resolve))?'':tr('返回')}
  box.classList.add('picking')
  drawCaps() // also under a reward card, or the page has no rows once that is gone
}
// Draws the rows, with the keys of the device in use. Again after a change between controller,
// keyboard and touch; what a finger holds stays held.
export function choiceCaps() {
  if(choosing())drawCaps()
}
function drawCaps() {
  const {box,rows,way,out,leave}=picks
  drawChoices(box,rows,slot=>[pad.choiceKey(slot===out&&out!=='start'?'leave':slot)],holdChoice,way?[way,()=>leaveChoices(),out]:null)
}
export function leaveChoices(from=picks) {
  if(from&&choosing()===from&&!pressedEarly(()=>leaveChoices(from)))from.leave()
}
function holdRow(n) {
  const now=performance.now()
  if(!choosing()||n!=null&&(lineHeld()||picks.joint&&picks.joint.chief===1-mySeat&&n<2||picks.rows[n]?.[2]))n=null
  if((holding?.at??null)===(n??null)){
    // A held decision of both is reported again and again, so the server notices a lost page.
    if(holding&&shared(n)&&now-sentHold>=450){sentHold=now;send('pledge',[storyPoint.ticket,picks.joint.cmds[n]])}
    return
  }
  const was=holding
  if(was&&!was.done)shortAt=now
  holding=n==null?null:{at:n,since:now}
  if(n!=null)beep('click')
  if(picks?.joint&&(shared(n)||was&&shared(was.at))){sentHold=now;send('pledge',[storyPoint.ticket,shared(n)?picks.joint.cmds[n]:null])}
  // An answer of one's own as well: the friend's may count first, and then the page waits for this one.
  else if(picks&&!picks.inSheet&&storyPoint&&!state.solo)send('pledge',[storyPoint.ticket,n==null?null:picks.buttons[n].dataset.resolve])
}
const shared=n=>n!=null&&!!picks?.joint&&n<picks.joint.cmds.length
// A finger or mouse on row n, or null once it is gone. The keys, read in every frame, do not end it.
export function holdChoice(n) {
  soon=n!=null&&(soon||!!choosing()&&pressedEarly())
  if(soon)return
  pointed=n!=null
  holdRow(n)
}
// Keys of a controller or keyboard: held a, b, x, y; fresh: one of them went down just now; leave:
// the key to go was just pressed. A key still down from turning the page does not count.
export function choiceKeys({fresh,leave,start,...held}) {
  const now=choosing()
  if(!now)return false
  const down=SLOTS.slice(0,now.buttons.length).filter(slot=>held[slot])
  const any=SLOTS.some(slot=>held[slot])
  if(fresh||!any)armed=true
  // Holds something down for the friend, who turns the dial (works, stories/sprout.py): that key means no answer here.
  const works=!!storyPoint?.works&&!now.inSheet
  stuck=any&&!armed&&!works
  if(leave||(now.out==='start'?start:fresh&&held.x)){leaveChoices(now);return true}
  if(works){ armed=false; if(!pointed)holdRow(null); return true }
  if(fresh&&down.length&&pressedEarly()){ armed=false; stuck=true; holdRow(null); return true }
  if(down.length)pointed=false
  // The rows moved up under a key that is held (paintStory): it goes on filling the answer it began with.
  if(movedRow&&(fresh||!held[SLOTS[movedRow.from]]))movedRow=null
  if(movedRow){holdRow(movedRow.at);return true}
  if(!pointed)holdRow(armed&&down.length===1?SLOTS.indexOf(down[0]):null)
  return true
}
// Who holds what on this page: both trainers in a decision of both, else only this one.
export function holdView() {
  const now=performance.now(), own=mySeat, joint=choosing()?.joint
  const rows=holding&&!shared(holding.at)?[{seat:own,at:holding.at,full:Math.min(1,(now-holding.since)/1000/HOLD)}]:[]
  if(joint)(pledges||[]).forEach((p,seat)=>p&&rows.push({seat,at:joint.cmds.indexOf(p[0]),full:Math.min(1,(p[1]+(now-pledgesAt)/1000)/BOTH)}))
  return rows
}
export const holdHint=(holds,both='')=>pressStuck()?state?.solo?tr('先松开，再按住来选'):tr('{name}先松开，再按住来选',{name:trainers()[mySeat]}):picks?.own&&!picks.joint?.gone?ownHint(picks.own):picks?.joint?jointHint(picks.joint,holds,trainers())
  :!holds.length&&performance.now()-shortAt<1600?tr('按住不放，等圆圈转满'):both||(pad.fingers()?tr('长按一个来选'):tr('长按按键来选'))
// Whether this trainer answers for both, because the friend is not there.
export const holdsAlone=()=>!!picks?.own
export const holdNames=()=>state?.solo?null:trainers()
const trainers=()=>[0,1].map(n=>state.players?.[n]?.name||(n+1)+'P')
export function updatePledges(next) {
  pledges=next||[null,null]
  pledgesAt=performance.now()
}
// Whether the box being read reaches the buttons of the field, which then give way (body.talk-over):
// nothing there can be pressed during a talk anyway.
let measuredAt=0
function giveWay() {
  const now=performance.now()
  if(now-measuredAt<90)return
  measuredAt=now
  let box=storyActive()&&storyPoint?$('storyDialogue'):sheetTalk?.box.isConnected&&$('fieldSheet')?.open?$('fieldSheet'):null
  // The host's box for both is on the same screen as this page.
  if(box&&document.body.dataset.talk==='shared')try{box=parent.document.getElementById('sharedTalk')||box}catch{}
  const r=box?.getBoundingClientRect()
  const reaches=id=>{const b=$(id)?.getBoundingClientRect();return !!b?.width&&r.left<b.right+6&&r.top<b.bottom+6}
  document.body.classList.toggle('talk-over',!!r?.height&&(innerHeight<=500||reaches('fieldNav')||reaches('photoButton')))
}
globalThis.requestAnimationFrame?.(function draw(){
  giveWay()
  if(choosing()){
    if(pointed&&holding)holdRow(holding.at) // a resting finger sends no events of its own
    const {box,buttons}=picks, holds=holdView()
    paintChoices(box,holds,holdNames(),holdHint(holds))
    if(holding&&!shared(holding.at)&&performance.now()-holding.since>=HOLD*1000){
      const chosen=buttons[holding.at]
      holding=null
      beep('confirm')
      chosen.click()
    }
  }
  turnKept()
  requestAnimationFrame(draw)
})
function sayLine(box,el,text,first=false) {
  const hold=reveal(el,text), now=performance.now()
  lineTimes(now,hold)
  kept=null
  firstUntil=first?now+FIRST_HOLD:0
  lineBox=box
  early=false
  dim(box,hold)
}

// Narrative interactions use the same bottom-of-screen reading rhythm as
// chapter dialogue. All decisions appear after the last line has been read. who is the title in the
// source language; a line is [speaker, text, speaker in the source language].
export function storyDialogue(id, name, text, form, choices=[], {endLabel, who=name}={}) {
  const sheet=$('fieldSheet')
  const seatWidth=document.body.dataset.half ? innerWidth/2 : innerWidth
  // About four lines. Latin letters are half as wide as Chinese characters.
  const limit=Math.max(32,Math.min(108,Math.floor((seatWidth-64)/17)*4))*(language===SOURCE?1:2)
  const pages=[]
  const speech=Array.isArray(text)?text:[[name,text,who]]
  for(const [speaker,line,source=speaker] of speech)for(const paragraph of String(line||'').split(/\n+/).filter(Boolean)){
    let rest=paragraph.trim()
    while(rest.length>limit){
      const head=rest.slice(0,limit)
      const cut=pageEnd(head)
      const end=cut>=limit*.55?cut:Math.max(head.lastIndexOf(' ')+1,0)||limit
      pages.push([speaker,rest.slice(0,end).trim(),source])
      rest=rest.slice(end).trim()
    }
    if(rest)pages.push([speaker,rest,source])
  }
  if(!pages.length)pages.push([name,'',who])
  $('sheetBody').innerHTML='<section id="' + id +
    '" class="storyDialogue"><header><canvas width="48" height="48" hidden></canvas><h3></h3></header><p class="storyLine" aria-live="polite"></p><footer><small class="storyCount"></small><button id="storyNext" class="gold">' +
    tr('继续　›') + '</button><div class="storyChoices" hidden></div>' + (id==='gymGreeting'?'':'<button class="talkBack padOnly">' + tr('返回') + '</button>') +
    '</footer></section>'
  const box=$(id), next=box.querySelector('#storyNext'), options=box.querySelector('.storyChoices')
  choices.forEach(button=>options.append(button))
  // Pause briefly when repeated confirms reach the choices, so none is picked by accident (as
  // CHOICE_HOLD).
  let openAt=0
  options.addEventListener('click',e=>{
    if(performance.now()>=openAt)return
    openAt=performance.now()+CHOICE_HOLD
    e.stopImmediatePropagation()
    e.preventDefault()
  },true)
  if(choices.length===1){
    const later=document.createElement('button')
    later.textContent=tr('稍后再说')
    later.className='talkBack'
    later.onclick=()=>{ if(!pressedEarly(later.onclick))sheet.close() }
    options.append(later)
  }
  let at=0
  const paint=()=>{
    if(sheetTalk?.box===box)sheetTalk.at=at
    showSpeaker(box,'h3',pages[at][2],who,form,pages[at][0])
    sayLine(box,box.querySelector('.storyLine'),pages[at][1],!at)
    box.querySelector('.storyCount').textContent=pages.length>1?(at+1)+' / '+pages.length:''
    next.textContent=at<pages.length-1||choices.length?tr('继续　›'):endLabel||tr('结束对话')
  }
  const advance=()=>{
    if(at<pages.length-1){at++;paint();return true}
    if(!choices.length||next.hidden)return false
    next.hidden=true
    options.hidden=false
    offerChoices(box,choices.slice(),{leave:()=>sheet.close(),inSheet:true})
    if(back&&options.querySelector('.talkBack'))back.hidden=true
    pad.clear()
    openAt=performance.now()+CHOICE_HOLD
    // Keep a cursor when "continue" disappears, so the arrow keys can choose at once (a controller
    // finds one itself).
    if(!document.documentElement.dataset.couch)options.querySelector('button')?.focus({preventScroll:true})
    return true
  }
  next.onclick=()=>{ if(pressedEarly(next.onclick))return; if(!advance()){ sheet.close(); talkDone(id,'dismiss') } }
  // Clicking the text also turns the page, as in story dialogue.
  const turn=()=>{ if(!pressedEarly(at<pages.length-1?turn:null)&&at<pages.length-1)advance() }
  box.querySelector('.storyLine').onclick=turn
  const back=box.querySelector('.padOnly')
  if(back)back.onclick=()=>{ if(!pressedEarly(back.onclick))sheet.close() }
  forgetSpeaker()
  sheetTalk={id,box,at,advance,title:who,rows:pages.map(([who,line])=>who+'\n'+line),speakers:pages.map(row=>row[2]),ends:choices.map(b=>b.dataset.resolve+b.textContent).join('|')}
  paint()
  fillIcons()
  if(!sheet.open)sheet.showModal()
}

export function gymGreeting(greeting) {
  const sheet=$('fieldSheet')
  if(!greeting){
    if(sheet.open&&$('gymGreeting'))sheet.close()
    delete sheet.dataset.greeting
    return
  }
  const key=greeting.id+':'+greeting.started
  if(sheet.dataset.greeting===key)return
  sheet.dataset.greeting=key
  storyDialogue('gymGreeting',greeting.name,greeting.text,'',[],{
    who:idOf(greeting),
    endLabel:tr('开始对战'),
  })
}
// Which page is open, for a key that is held from before it.
export const storyTicket=()=>storyPoint?.ticket
export function storyActive() {
  return !!$('storyDialogue') && !$('storyDialogue').hidden
}
const leaveOff=()=>{if(storyPoint)left={id:storyPoint.id,read:storyPoint.dialogue.slice(0,storyLine+1).map(r=>r.text)}}
// Where to go on: at the last line that was read, or at the first that is another one now.
function goOn(point) {
  if(point.on==='end')return point.dialogue.length-1 // it is settled who chooses: only the choice is left
  if(!point.on&&point.at)return Math.min(point.at,point.dialogue.length-1) // closed there the last time; the server knows (bookmark)
  if(!point.on||left?.id!==point.id)return 0
  const other=left.read.findIndex((text,k)=>text!==point.dialogue[k]?.text)
  return Math.min(other<0?left.read.length-1:other,point.dialogue.length-1)
}
function closeStory() {
  leaveOff()
  storyPoint=null
  storyLine=0
  kept=null
  const box=$('storyDialogue')
  forgetSpeaker()
  // empty it, since the old buttons would share ids with those in the dialogue card
  if(box){box.hidden=true;box.textContent=''}
  showPhoto(null)
  $('ui').classList.remove('story-talking')
}
// The dialogue just answered: a late state from before the server received the answer still
// contains it and must not open it again. If the answer was refused, it reappears after a while.
let answered=null, answeredUntil=0
function chooseStory(point, command) {
  answered=point.ticket
  answeredUntil=performance.now()+1200
  const line=storyLine
  closeStory()
  send(command==='dismiss'?'dismiss':'resolve',[point.ticket,command==='dismiss'?line:command])
}
// How long (ms) the line still comes by itself.
const lineLeft=()=>early?0:Math.max(0,lineUntil-performance.now())
// The dialogue being read here, or null if there is none or something covers it.
export function talkInfo() {
  const sheet=$('fieldSheet')
  if(storyActive()&&storyPoint) {
    const box=$('storyDialogue'), last=storyPoint.dialogue.length-1
    if(!storyRows.has(storyPoint))storyRows.set(storyPoint,storyPoint.dialogue.map(r=>(r.speaker||storyPoint.title)+'\n'+r.text))
    return {id:storyPoint.id,early,left:lineLeft(),hush:!!storyPoint.hush&&storyLine===last,mirror:!!storyPoint.mirror,rows:storyRows.get(storyPoint),stage:storyLine,keep:!!storyPoint.keep&&storyLine<last,wentOn:storyPoint.on!=='end'&&opened>0&&storyLine===opened&&performance.now()-openedAt<JUST,ends:JSON.stringify([storyPoint.buttons,storyPoint.shut]),
      ...talkButtons(storyLine===last?box:null),face:talkFace(box),speaker:speakerNow(...lineSpeaker(storyPoint))}
  }
  const t=sheetTalk
  if(!t||!sheet?.open||!t.box.isConnected)return null
  const options=t.box.querySelector('.storyChoices'), open=!options.hidden
  return {id:t.id,early,left:lineLeft(),rows:t.rows,stage:t.at+open,ends:t.ends,...talkButtons(open?options:null),face:talkFace(t.box),speaker:speakerNow(t.speakers[t.at],t.title,t.rows[t.at].split('\n')[0])}
}
const storyRows=new WeakMap()
function talkButtons(root) {
  const buttons=root?[...root.querySelectorAll('button:not(.answers button)')]:[]
  const at=pad.marked(), now=root&&choosing()
  // pad: a controller is in use here; back: index of the button for B; onBack: the cursor is on it.
  return {holds:now&&holding&&!shared(holding.at)&&now.buttons[holding.at]?.dataset.resolve||'',picks:now&&{rows:now.rows,joint:now.joint,way:now.way,out:now.out,keys:Object.fromEntries([...SLOTS,'leave'].map(k=>[k,pad.choiceKey(k==='leave'&&now.out==='start'?'start':k)]))},choices:buttons.map(b=>b.textContent),cmds:buttons.map(b=>b.dataset.resolve||''),focus:buttons.indexOf(at),
    pad:document.documentElement.hasAttribute('data-gamepad'),back:buttons.findIndex(b=>b.matches('.talkBack')),onBack:!!at?.matches('.talkBack')}
}
// The host says whether the dialogues are merged; while they are, hide this page's box. It
// reappears a little late, so that a closing box does not flash.
export function talkTogether(picked) {
  together=picked
  if(picked)document.body.dataset.talk='shared'
  else if(document.body.dataset.talk&&(talkInfo()||performance.now()>heldUntil))delete document.body.dataset.talk
}
// On one screen a talk for both waits until neither of them has the card of a new partner before them
// (couch.js), as the own page hides it under its own card. Then its line comes from the beginning.
let waits=false
export function talkWaits(on) {
  if(on===waits)return
  waits=on
  if(on){ kept=null; document.body.dataset.talk='waits'; return }
  delete document.body.dataset.talk
  if(storyActive()&&storyPoint)paintStory()
}
// Not while a line is still coming: a press then only shows the rest of it, and the next one is kept.
export const talkHeld=()=>performance.now()<heldUntil&&!lineHeld()&&!(early&&together)
const talkHold=()=>{heldUntil=performance.now()+TURN_HOLD}
// The partner moved to this step: follow without a sound.
export function talkGo(stage) {
  talkHold()
  if(storyActive()&&storyPoint) {
    storyLine=Math.min(stage,storyPoint.dialogue.length-1)
    return paintStory(true)
  }
  for(let i=talkInfo()?.stage??stage;i<stage&&sheetTalk.advance();i++);
}
// cmd was chosen here (dismiss closes after reading): while merged, tell the host, which decides
// about the partner.
export function talkDone(id,cmd) {
  const tell=together
  if(!tell)return
  talkHold()
  tell(id,cmd)
}
// The partner chose cmd: do the same, or close if there is no such choice.
export function talkPartner(id,cmd) {
  if(talkInfo()?.id!==id)return // this page has just moved to another dialogue and must not answer that one
  together=null
  talkHold()
  if(cmd==='mirror') {
    // One answer went to the server for both; only put this box away.
    answered=storyPoint?.ticket
    answeredUntil=performance.now()+1200
    return closeStory()
  }
  if(storyActive()&&storyPoint)return chooseStory(storyPoint,storyPoint.buttons.some(([c])=>c===cmd)?cmd:'dismiss')
  const same=sheetTalk?.box.isConnected&&[...sheetTalk.box.querySelectorAll('[data-resolve]')].find(b=>b.dataset.resolve===cmd)
  if(same)same.click()
  else $('fieldSheet')?.close()
}
// Click or tap on the host's box: -1 continue, -2 back, otherwise the index of the choice.
export function talkPress(i) {
  const root=storyActive()?$('storyDialogue'):sheetTalk?.box
  if(i<0)root?.querySelector(i===-2?'.talkBack':'#storyNext')?.click()
  else (storyActive()?root:root?.querySelector('.storyChoices'))?.querySelectorAll('button:not(.answers button)')[i]?.click()
}

// A dialogue with a photo (dragon_photo.py): shown above the box until the dialogue closes, with a
// flash when it has just been taken.
function showPhoto(point) {
  const card=$('storyPhoto'), key=point?.photo?point.ticket+point.photo:''
  if(!card || (card.dataset.shown||'')===key)return
  card.dataset.shown=key
  card.hidden=!key
  if(!key)return
  card.className=point.photo
  if(point.photo==='old')art.oldPhoto(card.firstChild)
  else if(point.photo==='band')bandPicture(card.firstChild)
  else{
    art.dragonPhoto(card.firstChild,state.scene.trip.dragonPhoto)
    beep('pageTurn')
  }
}
function advanceStory() {
  if(!storyPoint || pressedEarly(advanceStory) || storyLine>=storyPoint.dialogue.length-1)return
  storyLine++
  paintStory()
}
// [speaker, title, name shown] of the line on screen, the first two in the source language.
function lineSpeaker(point) {
  const row=point.dialogue[storyLine], title=idOf(point,point.title)
  return row?.speaker?[idOf(row,row.speaker),title,row.speaker]:[title,title,point.title]
}
function paintStory(quiet=false) {
  const box=$('storyDialogue'), point=storyPoint
  if(!box || !point)return
  const row=point.dialogue[storyLine], last=storyLine===point.dialogue.length-1
  // Whoever has not read a long talk to its end is told all of it again (heard_out in dialogue.py).
  if(last&&(point.long||point.keep)&&heardOut!==point.ticket)send('heard',heardOut=point.ticket)
  // The same page drawn anew while an answer is held, for the friend has just given theirs: it stays held.
  const held=last&&picks?.box===box&&holding&&!shared(holding.at)&&{ticket:picks.ticket,cmd:picks.buttons[holding.at]?.dataset.resolve,since:holding.since,from:movedRow?.from??holding.at}
  if(picks?.box===box)picks=holding=null
  box.classList.remove('picking','many')
  box.innerHTML='<header class="storySpeaker"><canvas width="48" height="48" hidden></canvas><strong></strong><small></small></header>'+
    '<p class="storyText" aria-live="polite"></p><div class="storyChoices"></div>'
  const [speaker,title,shown]=lineSpeaker(point)
  showSpeaker(box,'strong',speaker,title,null,shown)
  box.querySelector('small').textContent=(storyLine+1)+' / '+point.dialogue.length
  sayLine(box,box.querySelector('p'),row.text,storyLine===opened)
  if(!quiet)beep('talk',0,0,{voice:talkVoice(row.speaker&&speaker,map.formNames||map.names)})
  box.querySelector('p').onclick=last?()=>pressedEarly():advanceStory
  const choices=box.querySelector('.storyChoices')
  if(!last){
    const next=document.createElement('button')
    next.id='storyNext';next.className='gold';next.textContent=tr('继续 ›');next.onclick=advanceStory
    choices.append(next)
  }else{
    // Pause briefly when there is a choice; repeated presses restart it, so only a deliberate press
    // chooses, never the one that showed the line.
    const several=point.buttons.length>1
    // A chat that could go on for ever ends with A; pressing on would never leave it.
    const only=point.buttons.length===1&&point.buttons[0][0]==='more'
    for(const [cmd,label] of only?[['dismiss',tr('就聊到这儿')],...point.buttons]:point.buttons){
      const button=document.createElement('button')
      const place=state.scene.trip?.spots?.find(s=>s.id===point.id), grade=cmd==='coop'?place?.coopDifficulty:cmd==='fight'?place?.difficulty:null
      button.textContent=label+(DIFFICULTY_LABEL[grade]?' · '+DIFFICULTY_LABEL[grade]:'')
      if(grade)button.dataset.difficulty=grade
      if(point.shut?.[cmd]){button.textContent=label+' · '+point.shut[cmd];button.dataset.shut='';button.setAttribute('aria-disabled','true')}
      button.dataset.resolve=cmd
      if(!choices.childElementCount)button.className='gold'
      button.onclick=()=>{if('shut' in button.dataset||pressedEarly(several?null:button.onclick))return;if(several&&performance.now()<choiceFrom){choiceFrom=performance.now()+CHOICE_HOLD;return}chooseStory(point,cmd);talkDone(point.id,cmd)}
      choices.append(button)
    }
    if(!choices.childElementCount){
      const button=document.createElement('button')
      button.className='gold';button.textContent=tr('继续');button.dataset.resolve='dismiss';button.onclick=()=>{if(pressedEarly(button.onclick))return;chooseStory(point,'dismiss');talkDone(point.id,'dismiss')}
      choices.append(button)
    }
  }
  // The quiet at the end of a story: nothing to choose, the box goes by itself. A key still closes it.
  box.classList.toggle('hushed',!!(last&&point.hush))
  clearTimeout(quietEnd)
  if(last&&point.hush)quietEnd=setTimeout(()=>{if(storyPoint?.ticket===point.ticket){chooseStory(point,'dismiss');talkDone(point.id,'dismiss')}},lineLeft()+point.hush*1000*(language===SOURCE?1:1.5)) // from when the line is complete; other languages are longer
  const back=document.createElement('button')
  back.id='storyBack';back.className='storyBack talkBack';back.textContent=tr('返回');back.onclick=()=>{if(!pressedEarly(back.onclick))chooseStory(point,'dismiss')}
  // Words of the story go on to their last line; only then, and in small talk, one can leave (dialogue.py: unheard).
  if(point.keep&&!last){ back.hidden=true; back.onclick=()=>{} }
  choices.append(back)
  if(last)offerChoices(box,[...choices.querySelectorAll('[data-resolve]')],{joint:point.joint,own:point.own,leave:()=>{
    chooseStory(point,'dismiss')
    if(point.joint)talkDone(point.id,'dismiss')
  }})
  if(last&&picks?.box===box)picks.ticket=point.ticket
  // More answers than keys: the cursor is there from the start, so nobody has to guess which one is meant.
  if(box.classList.contains('many')&&!pad.fingers())pad.mark(choices.querySelector('button'))
  const at=held&&held.ticket===point.ticket&&picks?.box===box?picks.buttons.findIndex(b=>b.dataset.resolve===held.cmd):-1
  if(at>=0&&!shared(at)&&!picks.rows[at][2]){
    showLine() // read already: the line does not come once more before the answer counts
    lineUntil=choiceFrom=performance.now()
    holding={at,since:held.since}
    movedRow=held.from!==at&&!pointed?{from:held.from,at}:null
    armed=true
  }
}
let quietEnd=0
let heardOut=null // ticket of the open long talk whose last page was reported
export function updateStory(point) {
  const box=$('storyDialogue')
  if(!box)return
  if(!point?.dialogue?.length||point.ticket===answered&&performance.now()<answeredUntil){reading=null;if(storyPoint)closeStory();return}
  const resumed=!storyPoint&&readOn(reading,point)
  if(resumed){storyPoint=resumed.point;storyLine=resumed.line}
  reading=null
  if(!resumed && storyPoint?.ticket===point.ticket && JSON.stringify(storyPoint)===JSON.stringify(point))return
  if(storyPoint?.ticket!==point.ticket){
    leaveOff()
    storyLine=opened=goOn(point)
    openedAt=performance.now()
    heardOut=null
  }
  // The dialogue changed (the partner has just decided for both, for example): go back to the first
  // changed line instead of skipping it.
  if(storyPoint?.ticket===point.ticket){
    const line=r=>r&&r.speaker+'\n'+r.text, changed=point.dialogue.findIndex((r,i)=>line(r)!==line(storyPoint.dialogue[i]))
    if(changed>=0){storyLine=Math.min(storyLine,changed);heardOut=null}
  }
  storyPoint=point
  storyLine=Math.min(storyLine,point.dialogue.length-1)
  box.hidden=false
  showPhoto(point)
  $('ui').classList.add('story-talking')
  paintStory(!!resumed)
}
const ARROW={ w:'up', a:'left', s:'down', d:'right', arrowup:'up', arrowleft:'left', arrowdown:'down', arrowright:'right' }
export function storyKey(key) {
  if(!storyActive())return false
  const box=$('storyDialogue'), buttons=[...box.querySelectorAll('button')]
  if(key==='escape')$('storyBack').click()
  else if(key==='enter'||key===' '||key==='e'){
    const current=box.contains(document.activeElement)?document.activeElement:null
    const next=box.querySelector('#storyNext')
    if(next)next.click()
    else if(current?.tagName==='BUTTON')current.click()
    else if(buttons.length===2)buttons[0].click()
    else buttons[0]?.focus()
  }else if(ARROW[key]){
    // As in the menus: to the answer that lies in this direction, and at once, also when no cursor was there.
    const list=pad.candidates(box), at=pad.marked(), from=box.contains(at)?at:box.contains(document.activeElement)?document.activeElement:pad.preferred(list)
    const next=from&&pad.step(list,from,ARROW[key])
    if(next||from)pad.mark(next||from)
  }
  return true
}

// The "continue" that A should press now. Not when the player moved the cursor to another button,
// unless merged: the shared box does not show this cursor.
export function talkNext() {
  const root=storyActive()?$('storyDialogue'):$('fieldSheet')?.open&&sheetTalk?.box.isConnected?sheetTalk.box:null
  const next=root?.querySelector('#storyNext'), at=pad.marked()
  return !next||next.hidden||!together&&at&&at!==next&&root.contains(at)?null:next
}
let spokenBy={who:null,since:0}
// Who says the line on screen, for the exclamation mark on the map; spot is where they talk. who is
// empty for players and narration. null without a dialogue.
export function talkNow() {
  const now=speakingNow()
  if(!now)spokenBy={who:null,since:0}   // finished: hop again next time
  return now
}
function speakingNow() {
  let who='', spot='', title='', shown='', line=0, act
  if(storyActive()&&storyPoint){
    [who,title,shown]=lineSpeaker(storyPoint)
    spot=storyPoint.id
    line=storyLine
    act=storyPoint.dialogue[storyLine]?.act
  }else{
    const t=sheetTalk
    if(!t||!$('fieldSheet')?.open||!t.box.isConnected)return null
    who=t.speakers[t.at]
  }
  const now=whoIs(who,title,null,shown||who), talking=now.kind==='player'||now.kind==='person'
  // since: when this person started speaking, for the small hop on the map (hop in speakers.js);
  // comparable across pages.
  if(spokenBy.who!==who)spokenBy={who,since:performance.timeOrigin+performance.now()}
  // line: number of the line on screen, for gestures that belong to it (tide.js).
  return {spot,line,who:now.kind==='person'?who:'',seat:now.seat,color:talking?now.color:'',since:spokenBy.since,...act&&{act}}
}
