// Dialogue: the story box, conversations in the sheet, and reading together in couch play, where
// the host shows one box for both seats (talk.js).
import { tr, idOf, language, SOURCE } from '../i18n.js'
import { map, art } from '../world.js'
import * as pad from '../pad.js'
import { talkVoice } from '../story_music.js'
import { $, send, beep, state, DIFFICULTY_LABEL } from './context.js'
import { fillIcons } from './creature_card.js'
import { reveal, dim } from '../reveal.js'
import { pledgeChoices, paintPledges } from '../pledge.js'
import { forgetSpeaker, whoIs, speakerNow, showSpeaker, talkFace } from './speaker.js'

let storyPoint=null, storyLine=0
// What was being read (dialogue and line) before the page was rebuilt, to continue there.
let reading=null
export function forgetStory() {
  reading=null
  storyPoint=null
  storyLine=0
}
// The page is rebuilt: remember what was being read.
export function keepReading() {
  if(storyPoint)reading={point:storyPoint,line:storyLine}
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
// When the last page shows two or more choices, a confirm within this time (ms) does not count and
// restarts it.
const CHOICE_HOLD=450
// A new line stays until there was time to read it (reveal.js): no paging, choosing or leaving.
let lineUntil=0
export const lineHeld=()=>performance.now()<lineUntil
// Holding A reads on by itself, a moment after each line may be left.
export const readsOn=()=>performance.now()>lineUntil+600
// Deciding together (pledge.js): what this trainer holds, and the state of both from the server.
let holding=null, sentHold=0, pledges=null, pledgesAt=0, armed=false
export const jointNow=()=>storyActive()&&storyPoint?.joint&&storyLine===storyPoint.dialogue.length-1?storyPoint.joint:null
export function holdChoice(cmd) {
  const joint=jointNow()
  if(!joint||lineHeld()&&cmd)return
  const now=performance.now()
  if(cmd===holding&&(!cmd||now-sentHold<450))return
  if(cmd&&cmd!==holding)beep('click')
  holding=cmd
  sentHold=now
  send('pledge',[storyPoint.ticket,cmd])
}
// Buttons of a controller or keyboard: a and b held, x and y just pressed. A press still held from
// turning the page does not count.
export function jointKeys({a,b,x,y}) {
  const joint=jointNow()
  if(!joint)return false
  if(!a&&!b)armed=true
  if(x&&!lineHeld()){leaveJoint();return true}
  const more=storyPoint.buttons.find(([cmd])=>!joint.cmds.includes(cmd))
  if(y&&more&&!lineHeld()){const point=storyPoint;chooseStory(point,more[0]);talkDone(point.id,more[0]);return true}
  holdChoice(armed&&a!==b?joint.cmds[a?0:1]:null)
  return true
}
function leaveJoint() {
  const point=storyPoint
  holding=null
  chooseStory(point,'dismiss')
  talkDone(point.id,'dismiss')
}
const trainers=()=>[0,1].map(n=>state.scene.players?.[n]?.name||(n+1)+'P')
export function updatePledges(next) {
  pledges=next||[null,null]
  pledgesAt=performance.now()
}
export const pledgeState=()=>({pledges:pledges||[null,null],age:(performance.now()-pledgesAt)/1000,names:trainers()})
globalThis.requestAnimationFrame?.(function draw(){
  const joint=jointNow()
  if(joint){const p=pledgeState();paintPledges($('storyDialogue'),joint,p.pledges,p.age,p.names)}
  requestAnimationFrame(draw)
})
function sayLine(box,el,text) {
  const hold=reveal(el,text)
  lineUntil=performance.now()+hold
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
    later.onclick=()=>{ if(!lineHeld())sheet.close() }
    options.append(later)
  }
  let at=0
  const paint=()=>{
    if(sheetTalk?.box===box)sheetTalk.at=at
    showSpeaker(box,'h3',pages[at][2],who,form,pages[at][0])
    sayLine(box,box.querySelector('.storyLine'),pages[at][1])
    box.querySelector('.storyCount').textContent=pages.length>1?(at+1)+' / '+pages.length:''
    next.textContent=at<pages.length-1||choices.length?tr('继续　›'):endLabel||tr('结束对话')
  }
  const advance=()=>{
    if(at<pages.length-1){at++;paint();return true}
    if(!choices.length||next.hidden)return false
    next.hidden=true
    options.hidden=false
    if(back&&options.querySelector('.talkBack'))back.hidden=true
    pad.clear()
    openAt=performance.now()+CHOICE_HOLD
    // Keep a cursor when "continue" disappears, so the arrow keys can choose at once (a controller
    // finds one itself).
    if(!document.documentElement.dataset.couch)options.querySelector('button')?.focus({preventScroll:true})
    return true
  }
  next.onclick=()=>{ if(lineHeld())return; if(!advance()){ sheet.close(); talkDone(id,'dismiss') } }
  // Clicking the text also turns the page, as in story dialogue.
  box.querySelector('.storyLine').onclick=()=>{ if(!lineHeld()&&at<pages.length-1)advance() }
  const back=box.querySelector('.padOnly')
  if(back)back.onclick=()=>{ if(!lineHeld())sheet.close() }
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
export function storyActive() {
  return !!$('storyDialogue') && !$('storyDialogue').hidden
}
function closeStory() {
  storyPoint=null
  storyLine=0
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
  closeStory()
  send(command==='dismiss'?'dismiss':'resolve',command==='dismiss'?undefined:[point.ticket,command])
}
// The dialogue being read here, or null if there is none or something covers it.
export function talkInfo() {
  const sheet=$('fieldSheet')
  if(storyActive()&&storyPoint) {
    const box=$('storyDialogue'), last=storyPoint.dialogue.length-1
    if(!storyRows.has(storyPoint))storyRows.set(storyPoint,storyPoint.dialogue.map(r=>(r.speaker||storyPoint.title)+'\n'+r.text))
    return {id:storyPoint.id,joint:storyLine===last?storyPoint.joint:null,buttons:storyPoint.buttons,keys:{a:pad.pledgeKey('A'),b:pad.pledgeKey('B'),x:pad.pledgeKey('X'),y:pad.pledgeKey('Y')},mirror:!!storyPoint.mirror,rows:storyRows.get(storyPoint),stage:storyLine,ends:JSON.stringify(storyPoint.buttons),
      ...talkButtons(storyLine===last?box:null),face:talkFace(box),speaker:speakerNow(...lineSpeaker(storyPoint))}
  }
  const t=sheetTalk
  if(!t||!sheet?.open||!t.box.isConnected)return null
  const options=t.box.querySelector('.storyChoices'), open=!options.hidden
  return {id:t.id,rows:t.rows,stage:t.at+open,ends:t.ends,...talkButtons(open?options:null),face:talkFace(t.box),speaker:speakerNow(t.speakers[t.at],t.title,t.rows[t.at].split('\n')[0])}
}
const storyRows=new WeakMap()
function talkButtons(root) {
  const buttons=root?[...root.querySelectorAll('button')]:[]
  const at=pad.marked()
  // pad: a controller is in use here; back: index of the button for B; onBack: the cursor is on it.
  return {choices:buttons.map(b=>b.textContent),cmds:buttons.map(b=>b.dataset.resolve||''),focus:buttons.indexOf(at),
    pad:document.documentElement.hasAttribute('data-gamepad'),back:buttons.findIndex(b=>b.matches('.talkBack')),onBack:!!at?.matches('.talkBack')}
}
// The host says whether the dialogues are merged; while they are, hide this page's box. It
// reappears a little late, so that a closing box does not flash.
export function talkTogether(picked) {
  together=picked
  if(picked)document.body.dataset.talk='shared'
  else if(document.body.dataset.talk&&(talkInfo()||performance.now()>heldUntil))delete document.body.dataset.talk
}
export const talkHeld=()=>performance.now()<heldUntil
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
  else (storyActive()?root:root?.querySelector('.storyChoices'))?.querySelectorAll('button')[i]?.click()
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
  else{
    art.dragonPhoto(card.firstChild,state.scene.trip.dragonPhoto)
    beep('pageTurn')
  }
}
function advanceStory() {
  if(!storyPoint || lineHeld() || storyLine>=storyPoint.dialogue.length-1)return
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
  box.innerHTML='<header class="storySpeaker"><canvas width="48" height="48" hidden></canvas><strong></strong><small></small></header>'+
    '<p class="storyText" aria-live="polite"></p><div class="storyChoices"></div>'
  const [speaker,title,shown]=lineSpeaker(point)
  showSpeaker(box,'strong',speaker,title,null,shown)
  box.querySelector('small').textContent=(storyLine+1)+' / '+point.dialogue.length
  sayLine(box,box.querySelector('p'),row.text)
  if(!quiet)beep('talk',0,0,{voice:talkVoice(row.speaker&&speaker,map.formNames||map.names)})
  box.querySelector('p').onclick=last?null:advanceStory
  const choices=box.querySelector('.storyChoices')
  if(!last){
    const next=document.createElement('button')
    next.id='storyNext';next.className='gold';next.textContent=tr('继续 ›');next.onclick=advanceStory
    choices.append(next)
  }else if(point.joint){
    armed=false
    holding=null
    const labels=Object.fromEntries(point.buttons), key=k=>pad.pledgeKey(k)
    pledgeChoices(choices,point.joint,labels,trainers(),{a:key('A'),b:key('B'),x:key('X'),y:key('Y')},{
      press:holdChoice,leave:()=>{if(!lineHeld())leaveJoint()},
      rest:point.buttons.filter(([cmd])=>!point.joint.cmds.includes(cmd)).slice(0,1),
      pick:cmd=>{if(!lineHeld()){chooseStory(point,cmd);talkDone(point.id,cmd)}}})
    return
  }else{
    // Pause briefly when there is a choice; repeated presses restart it, so only a deliberate press
    // chooses.
    let openAt=point.buttons.length>1?performance.now()+CHOICE_HOLD:0
    for(const [cmd,label] of point.buttons){
      const button=document.createElement('button')
      const place=state.scene.trip?.spots?.find(s=>s.id===point.id), grade=cmd==='coop'?place?.coopDifficulty:cmd==='fight'?place?.difficulty:null
      button.textContent=label+(DIFFICULTY_LABEL[grade]?' · '+DIFFICULTY_LABEL[grade]:'')
      if(grade)button.dataset.difficulty=grade
      button.dataset.resolve=cmd
      if(!choices.childElementCount)button.className='gold'
      button.onclick=()=>{if(lineHeld())return;if(performance.now()<openAt){openAt=performance.now()+CHOICE_HOLD;return}chooseStory(point,cmd);talkDone(point.id,cmd)}
      choices.append(button)
    }
    if(!choices.childElementCount){
      const button=document.createElement('button')
      button.className='gold';button.textContent=tr('继续');button.dataset.resolve='dismiss';button.onclick=()=>{if(lineHeld())return;chooseStory(point,'dismiss');talkDone(point.id,'dismiss')}
      choices.append(button)
    }
  }
  const back=document.createElement('button')
  back.id='storyBack';back.className='storyBack talkBack';back.textContent=tr('返回');back.onclick=()=>{if(!lineHeld())chooseStory(point,'dismiss')}
  choices.append(back)
}
export function updateStory(point) {
  const box=$('storyDialogue')
  if(!box)return
  if(!point?.dialogue?.length||point.ticket===answered&&performance.now()<answeredUntil){reading=null;if(storyPoint)closeStory();return}
  const resumed=!storyPoint&&readOn(reading,point)
  if(resumed){storyPoint=resumed.point;storyLine=resumed.line}
  reading=null
  if(!resumed && storyPoint?.ticket===point.ticket && JSON.stringify(storyPoint)===JSON.stringify(point))return
  if(storyPoint?.ticket!==point.ticket)storyLine=0
  // The dialogue changed (the partner has just decided for both, for example): go back to the first
  // changed line instead of skipping it.
  if(storyPoint?.ticket===point.ticket){
    const line=r=>r&&r.speaker+'\n'+r.text, changed=point.dialogue.findIndex((r,i)=>line(r)!==line(storyPoint.dialogue[i]))
    if(changed>=0)storyLine=Math.min(storyLine,changed)
  }
  storyPoint=point
  storyLine=Math.min(storyLine,point.dialogue.length-1)
  box.hidden=false
  showPhoto(point)
  $('ui').classList.add('story-talking')
  paintStory(!!resumed)
}
export function storyKey(key) {
  if(!storyActive())return false
  if(jointNow()){if(key==='escape'&&!lineHeld())leaveJoint();return true}
  const box=$('storyDialogue'), buttons=[...box.querySelectorAll('button')]
  if(key==='escape')$('storyBack').click()
  else if(key==='enter'||key===' '||key==='e'){
    const current=box.contains(document.activeElement)?document.activeElement:null
    const next=box.querySelector('#storyNext')
    if(next)next.click()
    else if(current?.tagName==='BUTTON')current.click()
    else if(buttons.length===2)buttons[0].click()
    else buttons[0]?.focus()
  }else if(['arrowleft','arrowright','arrowup','arrowdown'].includes(key)){
    const current=buttons.indexOf(document.activeElement)
    const offset=key==='arrowleft'||key==='arrowup'?-1:1
    buttons[(current<0?0:(current+offset+buttons.length)%buttons.length)]?.focus()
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
  let who='', spot='', title='', shown=''
  if(storyActive()&&storyPoint){
    [who,title,shown]=lineSpeaker(storyPoint)
    spot=storyPoint.id
  }else{
    const t=sheetTalk
    if(!t||!$('fieldSheet')?.open||!t.box.isConnected)return null
    who=t.speakers[t.at]
  }
  const now=whoIs(who,title,null,shown||who), talking=now.kind==='player'||now.kind==='person'
  // since: when this person started speaking, for the small hop on the map (hop in speakers.js);
  // comparable across pages.
  if(spokenBy.who!==who)spokenBy={who,since:performance.timeOrigin+performance.now()}
  return {spot,who:now.kind==='person'?who:'',seat:now.seat,color:talking?now.color:'',since:spokenBy.since}
}
