// The card that celebrates a new creature.
import { tr } from '../i18n.js'
import { map, art, ids } from '../world.js'
import * as pad from '../pad.js'
import { placePartnerCard } from './card_place.js'
import { portrait, beep, send, toast, state, seat } from './context.js'

let card=null, reopened=0, rewardTimer=0, rewardAt=0
export const rewardOpen=()=>!!card?.isConnected && card.classList.contains('show')
const REWARD_HOLD=700
// Whether a talk for both waits for this card (couch.js). Not for ever: one that asks who makes room stays open.
const CARD_WAIT=8000
export const cardWaits=()=>rewardOpen() && performance.now()-rewardAt<CARD_WAIT
// Whether the card can ask who makes room now: not over another dialogue.
const canAsk=()=>!!state.scene.trip?.party && !document.querySelector('#ui dialog[open]:not(#catchReward)') && (document.getElementById('storyDialogue')?.hidden ?? true)
// Somebody of the story who wants to come along while the team is full. They are asked in, and who makes room
// is chosen first; nobody is told afterwards that their new friend was put away. So the card waits for free eyes.
const asksIn=gain=>!!(gain.boxed && gain.source && !['throw','elite','fish'].includes(gain.source))
// More than one may join while there is no time for them: each has a card, one after the other.
const waiting=[]
// Which partner of the book it is about. Another may have joined since, so the last one is a guess for throws only.
const partnerOf=gain=>gain.n ?? gain.count-1
export function joinCard(gain) {
  if(!asksIn(gain) || canAsk() && !rewardOpen() && !waiting.length) return reward(gain)
  waiting.push(gain)
}
// Looked at with every state: the talk or page before it has been closed.
export function lateCard() {
  if(!waiting.length || rewardOpen() || !canAsk()) return
  const gain=waiting.shift()
  reward({...gain,boxed:!state.scene.trip.party.includes(partnerOf(gain))})
}
// force is false for the confirm key: right after the card appears that is likely a repeated throw,
// so it stays open and shows what was caught.
export function dismissReward(force=true) {
  const box=card
  if(!rewardOpen()) return false
  if(!force && performance.now()-rewardAt<REWARD_HOLD) return true
  clearTimeout(rewardTimer)
  box.classList.remove('show')
  if(box.open) box.close()
  return true
}
// Reward card for a new creature. First catch, new species, shiny and rare ones are celebrated
// more. A few seconds or the confirm key close it, and
// it blocks nothing unless the team is full and there is a choice to make. Throws (events), invitations and
// gifts (gain) all come here.
const RARITY_LABELS={normal:tr('普通伙伴'),rare:tr('稀有伙伴'),'very-rare':tr('非常稀有伙伴'),legendary:tr('传说伙伴'),mythical:tr('梦幻伙伴')}
export function reward({key,coins=0,boxed,fresh,level,shiny,count,rare,source,rarity,n}){
  let box=card
  if(!box?.isConnected){
    // A dialog, so that a choice about the team takes the controls. Without a choice it opens as
    // plain decoration and blocks nothing.
    reopened=0
    box=card=document.createElement('dialog')
    box.id='catchReward'
    box.className='catchCard'
    box.addEventListener('close',()=>{ if(reopened){ reopened--; return } clearTimeout(rewardTimer); box.classList.remove('show') })
    // A press that belongs to the throw must not answer the question.
    box.addEventListener('click',e=>{ if(performance.now()-rewardAt<REWARD_HOLD && e.target.closest('button')){ e.preventDefault(); e.stopPropagation() } },true)
    box.addEventListener('cancel',e=>{ if(performance.now()-rewardAt<REWARD_HOLD) e.preventDefault() })
    box.innerHTML='<div class="cr-burst"></div><div class="cr-rays"></div><div class="cr-card"><p class="cr-kicker"></p><div class="cr-portrait"><canvas width="48" height="48"></canvas></div><p class="cr-who"></p><h2></h2><p class="cr-line"></p><p class="cr-tags"></p><div class="cr-actions"></div></div>'
    const ui=document.getElementById('ui')
    ui.appendChild(box)
  }
  const tier=Object.hasOwn(RARITY_LABELS,rarity)?rarity:rare?'very-rare':'normal'
  const first=count===2, big=first||fresh||shiny||tier!=='normal'
  const name=map.forms?.[key]||map.names[key], asking=asksIn({boxed,source}) && canAsk()
  // With two trainers the card says whose partner it is.
  const who=state.solo?'':state.players[seat]?.name||''
  box.dataset.seat=seat
  box.querySelector('.cr-who').textContent=who
  box.classList.toggle('big',!!big)
  box.classList.toggle('boxed',!!boxed)
  box.dataset.rarity=tier
  box.classList.toggle('rare',tier!=='normal'||!!shiny)
  box.querySelector('.cr-kicker').textContent=RARITY_LABELS[tier]
  box.querySelector('h2').textContent=source&&source!=='throw'&&source!=='elite'?tr('得到了 {name}！', { name }):tr('收服了 {name}！', { name })
  box.querySelector('.cr-line').textContent='Lv.'+(level||'?')+' · '+(asking?tr('想和你一起走。队伍里已经有六位了，请谁先回去歇歇？'):boxed?tr('队伍已满 · 已自动送入电脑箱'):tr('加入了队伍'))
  box.querySelector('.cr-tags').textContent=[shiny?tr('✦ 闪光伙伴 ✦'):'',first?tr('第一个加入的新伙伴！'):'',fresh?tr('伙伴册 +1'):'',coins?tr('金币 +{coins}', { coins }):''].filter(Boolean).join('　')
  const cv=box.querySelector('canvas')
  const id=ids[key]??'wild_'+key
  // A newly encountered species may still be loading. Never retain the last
  // reward's creature or let an earlier image overwrite this one.
  box.dataset.partner=key
  cv.getContext('2d').clearRect(0,0,cv.width,cv.height)
  delete box.dataset.portraitReady
  const drawPortrait=()=>{
    if(box.dataset.partner!==key||!art.imgs[id+'Idle'])return
    portrait(cv,id,true)
    box.dataset.portraitReady='true'
  }
  if(art.imgs[id+'Idle']) drawPortrait()
  else art.loadWild([key]).then(drawPortrait).catch(()=>{})
  cv.classList.toggle('shiny',!!shiny)
  box.classList.remove('show')
  void box.offsetWidth
  box.classList.add('show')
  if(big){ beep('evolveFanfare',0,.2); navigator.vibrate?.([80,40,80,40,160]) }
  else if(source) beep('caught')
  rewardAt=performance.now()
  // The team is full: the new partner can take somebody's place right here. Not over another
  // dialogue, where the team page has to do.
  const choice=boxed && canAsk()
  actions(box,partnerOf({n,count}),name,choice,asking)
  clearTimeout(rewardTimer)
  // The close event comes later, when the next card already shows.
  if(box.open){ reopened++; box.close() }
  box.classList.add('show')
  box.style.translate=''
  if(choice) return box.showModal()
  placePartnerCard(box) // it blocks nothing, so it also hides nobody and nothing that is said
  rewardTimer=setTimeout(()=>dismissReward(),tier==='legendary'||tier==='mythical'?7000:big?5600:4400)
}

const button=(text,click,gold)=>{
  const b=document.createElement('button')
  b.type='button'
  b.textContent=text
  if(gold) b.className='gold'
  b.onclick=click
  return b
}
function actions(box,n,name,choice,asking=false) {
  const row=box.querySelector('.cr-actions')
  box.classList.remove('choosing')
  if(asking) {
    const later=button(tr('先让它歇着'),()=>{ dismissReward(); toast(tr('{name}先去歇着了。想它的时候，在队伍里叫一声就来。', { name })) })
    return row.replaceChildren(button(tr('选一位'),()=>choose(box,n,name),true),later)
  }
  const ok=button(tr('好'),()=>dismissReward(),true)
  if(!choice) ok.dataset.pad=pad.keyName('A')
  row.replaceChildren(ok,...(choice?[button(tr('加入队伍'),()=>choose(box,n,name))]:[]))
}
// Pick who makes room. The replaced partner goes to the box; the server checks the team again.
function choose(box,n,name) {
  const {party}=state.scene.trip, book=state.scene.book, row=box.querySelector('.cr-actions')
  box.classList.add('choosing')
  const ask=document.createElement('p')
  ask.textContent=tr('让{name}换下谁？', { name })
  const list=party.filter(k=>book[k]).map(k=>{
    const mon=book[k], b=button('',()=>{
      send('team',['replace',n,k,state.scene.trip.party.slice()])
      dismissReward()
      toast(tr('{name}加入队伍，{old}去电脑箱休息了。', { name, old:map.forms[mon.form] }))
    })
    b.className='cr-mon'
    b.innerHTML='<canvas width="48" height="48"></canvas><b></b><small></small>'
    b.querySelector('b').textContent=map.forms[mon.form]
    b.querySelector('small').textContent='Lv.'+mon.level
    portrait(b.firstChild,ids[mon.form],true)
    return b
  })
  const back=button(tr('先不换'),()=>dismissReward())
  back.dataset.back=''
  row.replaceChildren(ask,...list,back)
  ;(list[0]||back).focus({preventScroll:true})
}
