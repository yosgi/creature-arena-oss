// The team page: team and box, swapping, details, and releasing creatures after a quote from the
// server.
import { tr, joined, listing } from '../i18n.js'
import { map, art, index, ids } from '../world.js'
import * as pad from '../pad.js'
import * as mounts from '../mounts.js'
import { $, portrait, send, toast, evolve, beep, state, seat, title, esc } from './context.js'
import { elements, typeBadges, imageTag, fillIcons, statRow } from './creature_card.js'
import { openMenu, tabKeys } from './menu.js'
import { storyActive } from './dialogue.js'

export function openBook() {
  if(state.scene.trip)return showCrew()
  const dialog=$('fieldSheet'), book=state.scene.book, slot=state.players[seat].slot
  $('sheetBody').innerHTML='<h3>' + tr('同行伙伴　{count}', { count: book.filter(m=>!m.released).length }) + '</h3><section id="wildList"></section>'
  const list=$('wildList')
  book.forEach(({form:key,level,area:z,xp,floor,next,released},i)=>{
    if(released)return
    const exp=next ? (xp-floor)+' / '+(next-floor)+' EXP' : tr('满级')
    const b = document.createElement('button')
    b.innerHTML='<canvas width="48" height="48"></canvas><span>'+map.forms[key]+'　Lv.'+level+typeBadges(key)+
      '<small>'+(i ? map.zones[z] : tr('初始伙伴'))+' · '+exp+'</small>'+statRow({form:key,level})+
      '<progress max="'+(next ? next-floor : 1)+'" value="'+(next ? xp-floor : 1)+'"></progress></span><b>'+(slot===i?tr('随行中'):tr('随行'))+'</b>'
    if (art.imgs[ids[key]+'Idle']) portrait(b.firstChild,ids[key],true)
    b.disabled=slot===i
    b.onclick=()=>{send('lead',i); dialog.close()}
    list.appendChild(b)
  })
}
// Team panel: tapping a creature opens a small menu (view, swap, set as follower, store or add).
// group is the page; menu the creature with an open menu; crewView the one with details; pick waits
// for the second creature of a swap or replacement: {kind:'swap' 'replace', from}.
let group='team', menu=-1, crewView=-1, pick=null, crewBusy=0, crewFocus='', crewPad=false, crewShown=''
// Releasing: bulk is the Set of selected indices in the box's bulk mode, else null. ask is the
// confirmation {ids, step}, where step 2 asks again for shiny or high-level ones. The server quotes
// the experience (trip.quote). askNonce starts at a random number, so that after a reload it cannot
// match an old quote the server still holds. freed is the release sent and not answered yet; said
// is the sentence above the list afterwards.
let freed=null, said=''
export let bulk=null, ask=null, askNonce=Math.floor(Math.random()*2147483646)
// Do not redraw the panel before this moment while the mouse holds a row: replacing the button
// between press and release would lose the click.
let crewHold=0
export function dropCrewHold() { crewHold=0 }
export function crewSync(){
  const a=state?.scene?.trip
  if(a && freed && !($('fieldSheet')?.open && $('crew'))) lateFreed(a.released)
  if(a?.grown) grown(a.grown)
  if(!a || !$('fieldSheet')?.open || !$('crew') || $('crew').dataset.key===crewKey(a,state.scene.book))return
  if(performance.now()<crewHold)return
  crewBusy=0
  crewFreed(a.released)
  partyPage()
}
// A story lets a partner grow: {id, growth} for a while. Shown once, as soon as nothing else is on the screen.
const shownGrown=new Set()
function grown(done){
  const key=seat+':'+done.id
  if(shownGrown.has(key) || state.scene.kind!=='field' || document.querySelector('dialog[open]') || storyActive())return
  shownGrown.add(key)
  evolve(done)
}
// The panel was closed before the result arrived: still tell it, and show evolutions. Waits while
// something else is going on.
function lateFreed(done){
  if(!done || done.id===freed.was || done.ids.join()!==freed.ids.join())return
  if(state.scene.kind!=='field' || document.querySelector('dialog[open]') || storyActive())return
  freed=null
  toast(freedLine(done,k=>map.forms[k]))
  if(done.growth.some(r=>r.evolved))evolve(done)
}
// The result of a release: stay in the box, tell who grew, and allow the next batch. Only for this
// page's own request.
function crewFreed(done){
  if(!freed || !done || done.id===freed.was || done.ids.join()!==freed.ids.join())return
  const multi=freed.multi
  freed=null
  said=freedLine(done,k=>map.forms[k])
  beep(done.growth.some(r=>r.levelled)?'levelUp':'confirm')
  if(multi){
    const {party,locked={}}=state.scene.trip, next=state.scene.book.findIndex((m,n)=>!m.released&&!party.includes(n)&&!locked[n])
    bulk=next<0?null:new Set()
    crewFocus=next<0?'':'mon'+next
  }
  if(!done.growth.some(r=>r.evolved))return
  // Someone evolves: put the panel away to watch, then return to the same place in the box.
  const back=group
  setTimeout(()=>{
    if(state.scene.kind!=='field')return
    $('fieldSheet').close()
    evolve(done).then(()=>{
      if(state?.scene?.kind!=='field' || state.scene.trip===undefined || document.querySelector('dialog[open]') || storyActive())return
      const line=said
      openMenu('team')
      group=back
      said=line
      if(multi&&back==='box'&&state.scene.book.some((m,n)=>!m.released&&!state.scene.trip.party.includes(n)&&!state.scene.trip.locked?.[n]))bulk=new Set()
      partyPage()
    })
  },0)
}
// The sentence shown after a release.
export function freedLine(done,name){
  const up=done.growth.filter(r=>r.levelled).map(r=>tr('{name} 升到 Lv.{level}', { name: name(r.form), level: r.level }))
  const gained=Math.max(0,...done.growth.map(r=>r.gained))
  return joined(tr('{count} 只伙伴回到了原野。', { count: done.ids.length }),
    up.length?tr('{names}！', { names: listing(up) }):gained?tr('队伍各得 {gained} 点经验。', { gained }):tr('队伍已到等级上限，没有获得经验。'))
}
// "Select duplicates": of each species (team included) keep the strongest and select the rest.
// Shiny, high-level and locked ones are never selected automatically and are kept first.
export function duplicates(book,box,team,locked,rules){
  const keep=new Map(), rank=n=>{const m=book[n];return [team.includes(n)||!!locked[n]?1:0,m.shiny?1:0,m.level,m.xp||0]}
  const better=(a,b)=>{const x=rank(a),y=rank(b);for(let k=0;k<x.length;k++)if(x[k]!==y[k])return x[k]>y[k];return false}
  for(const n of [...team,...box]){const f=book[n].form;if(!keep.has(f)||better(n,keep.get(f)))keep.set(f,n)}
  // Never select one with a higher level than the one kept (team members and shiny ones are kept
  // first and may be lower), since a release cannot be undone.
  return box.filter(n=>keep.get(book[n].form)!==n && book[n].level<=book[keep.get(book[n].form)].level && !locked[n] && !precious(book[n],rules)).sort((a,b)=>book[a].level-book[b].level).slice(0,rules.max||12)
}
export function crewPress(e){
  // Tapping a row while choosing the second creature sends an action and may be redrawn; otherwise
  // it only changes the menu or selection on this page.
  if(pick || !e.target.closest?.('#crew .monRow'))return
  crewHold=performance.now()+4000
  const end=()=>{
    removeEventListener('pointerup',end,true)
    removeEventListener('pointercancel',end,true)
    // The click follows the release; catch up on the skipped redraw after it.
    crewHold=performance.now()+50
    setTimeout(crewSync,60)
  }
  addEventListener('pointerup',end,true)
  addEventListener('pointercancel',end,true)
}
// Whether a quote belongs to this confirmation: nonce and list of indices must both match; the
// server returns the list unchanged.
export function quoteMatches(q,want){
  return !!q && !!want && q.nonce===want.nonce && Array.isArray(q.ids) && q.ids.length===want.ids.length &&
    q.ids.every((n,k)=>n===want.ids[k])
}
// For tests: the current quote number.
export function askNonceNow(){ return askNonce }
function memberInfo(n){
  const m=state.scene.book[n], k=m.form
  const [type,moves,ult,,,,secondary]=index.catalog[k]
  const status=[type,secondary].filter(Boolean).map(v=>elements[v]||v).join(' / ')
  const list=moves.join('　·　')
  return '<section class="memberDetail"><strong>'+map.forms[k]+'</strong><small>'+
    [status,n===0?tr('最初的伙伴'):title(m.area),m.nature,m.size?tr('{count}% 体型', { count: Math.round(m.size*100) }):'',index.skills[k]].filter(Boolean).join(' · ')+
    '</small>'+mounts.rideLine(index,m)+statRow(m)+'<p>'+list+'</p><b>'+(ult?tr('绝招　{ult}', { ult }):tr('最终进化后解锁绝招'))+'</b></section>'
}
// Signature of the team panel: redraw only when the team's order or a creature (evolution, level,
// new catch) changed.
function crewKey(trip,book){
  return trip.party.join(',')+'|'+book.map(m=>m.form+':'+m.level+':'+m.xp+':'+(m.walked||0)+':'+(m.shiny?1:0)+(m.released?':r':'')).join(',')+
    '|'+JSON.stringify(trip.quote||null)+'|'+(trip.released?.id||'')+'|'+Object.keys(trip.locked||{}).join(',')
}
// Sends one change with the team as seen at that moment. The server applies it only if the team is
// unchanged, so repeated taps and resends take effect once. Buttons stay locked until the reply, or
// 1.5 s if it was refused.
function crewAct(op,...ids){
  if(performance.now()<crewBusy)return
  send('team',[op,...ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  menu=-1
  pick=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet').open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
// Releasing asks for a quote first, which changes nothing on the server, and sends release after
// the confirmation; both include the team as seen.
function askRelease(ids){
  // Every quote gets a new number, and the confirmation accepts only that one.
  askNonce=(askNonce+1)%2147483647
  ask={ids:ids.slice(),step:1,nonce:askNonce}
  menu=-1
  send('team',['quote',ask.ids,state.scene.trip.party.slice(),ask.nonce])
  crewFocus='askCancel'
  partyPage()
}
function releaseGo(){
  if(!ask||performance.now()<crewBusy)return
  send('team',['release',ask.ids,state.scene.trip.party.slice()])
  crewBusy=performance.now()+1500
  freed={ids:ask.ids,multi:!!bulk,was:state.scene.trip.released?.id}
  ask=null
  bulk=null
  partyPage()
  setTimeout(()=>{ if($('fieldSheet')?.open && $('crew') && crewBusy && performance.now()>=crewBusy){crewBusy=0;partyPage()} },1550)
}
function precious(m,rules){
  return !!m.shiny||m.level>=(rules.confirmLevel||15)
}
function releasePage(a,busy){
  const book=a.book, rules=a.trip.releaseRules||{}, q=a.trip.quote
  const ready=quoteMatches(q,ask)
  const mons=ask.ids.map(n=>book[n])
  const rare=mons.filter(m=>precious(m,rules))
  const shiny=rare.some(m=>m.shiny)&&tr('异色伙伴')
  const strong=rare.some(m=>m.level>=(rules.confirmLevel||15))&&tr('Lv.{level} 以上的伙伴', { level: rules.confirmLevel||15 })
  let gain='<p class="askWait">' + tr('正在估算队伍能拿到的经验…') + '</p>'
  if(ready&&q.error)gain='<p class="askWarn">'+esc(q.error)+'</p>'
  else if(ready)gain='<p>' + tr('留在队伍里的伙伴会获得经验：') + '</p><ul class="askGain">' +
    q.growth.map(r=>'<li>'+map.forms[r.old]+
      '<span>'+(r.levelled?'Lv.'+r.prior+' → <b>Lv.'+r.level+'</b>':'Lv.'+r.level)+'</span><b>'+(r.gained>0?'+'+r.gained+' EXP':r.capped?tr('已到上限'):'+0 EXP')+
      '</b>'+(r.evolved?'<em>' + tr('要进化了！') + '</em>':'')+'</li>').join('') +
    '</ul>' + (q.coins?'<small class="wallet">' + tr('金币 +{coins}', { coins: q.coins }) + '</small>':'') +
    (q.capHint?'<p class="capHint">'+q.capHint+'</p>':'')
  $('wildList').innerHTML='<section id="releaseAsk"><h4>' + (mons.length>1?tr('放生 {count} 只伙伴？', { count: mons.length }):tr('放生 {name}？', { name: map.forms[mons[0].form] })) +
    '</h4><div class="askMons">' +
    mons.map(m=>'<span>'+imageTag(m.form,m.shiny)+'<small>'+(m.shiny?'✦ ':'')+map.forms[m.form]+' Lv.'+m.level+'</small>'+mounts.rideBadge(index,m)+'</span>').join('') +
    '</div><p>' + tr('放生后它们会回到原野，不能再找回来。图鉴里的收服记录会留着。') + '</p>' + gain +
    (ask.step===2?'<p class="askWarn">' +
      tr('其中有{names}。真的要放生吗？再按一次「确定放生」。', { names: shiny&&strong?tr('{one}和{two}', { one: shiny, two: strong }):shiny||strong }) +
      '</p>':'') +
    '<div class="crewKeys"><button id="askGo" data-key="askGo" class="gold">' + (ask.step===2?tr('确定放生'):tr('放生')) +
    '</button><button id="askCancel" data-key="askCancel">' + tr('取消') + '</button></div></section>'
  $('askGo').disabled=busy||!ready||!!q.error
  $('askGo').onclick=()=>{
    if(ask.step===1&&rare.length){ask.step=2;crewFocus='askCancel';return partyPage()}
    releaseGo()
  }
  $('askCancel').onclick=()=>{
    const first=ask.ids[0]
    ask=null
    crewFocus=bulk?'bulkGo':'mon'+first
    partyPage()
  }
}
const BULK_TIP=tr('点一下勾选，再点一下取消')
function bulkStart(first){
  bulk=new Set(first===undefined?[]:[first])
  said=''
  menu=crewView=-1
}
// Selecting one in bulk mode changes only its row and the count, not the list, so page, focus and
// the next click are unaffected.
function bulkToggle(btn,n){
  const a=state.scene, why=a.trip.locked?.[n], max=a.trip.releaseRules?.max||12
  said=''
  let note=BULK_TIP
  if(why)note=crewName(n)+'：'+why
  else if(bulk.has(n))bulk.delete(n)
  else if(bulk.size<max)bulk.add(n)
  else note=tr('一次最多放生 {max} 只，先取消一只再选', { max })
  const on=bulk.has(n)
  btn.classList.toggle('chosen',on)
  if(!why){
    btn.setAttribute('aria-pressed',on)
    btn.querySelector('.tick').textContent=on?'✓':''
  }
  // The hint is inside the panel: a toast would be covered by the dialog.
  $('bulkNote').textContent=note
  $('bulkNote').classList.toggle('warn',note!==BULK_TIP)
  $('bulkCount').textContent=bulk.size
  $('bulkGo').disabled=performance.now()<crewBusy||!bulk.size
  $('bulkGo').classList.toggle('gold',bulk.size>0)
  if($('fieldSheet').querySelector('.pad-focus'))pad.mark(btn)
  else btn.focus({preventScroll:true})
}
function crewName(n){
  const m=state.scene.book[n]
  return map.forms[m.form]
}
function partyPage(){
  const a=state.scene,team=a.trip.party,book=a.book
  const busy=performance.now()<crewBusy
  // The server's state changed: close menus and selections whose creature has left the page.
  if(pick && (pick.kind==='swap'?!team.includes(pick.from)||team.length<2:team.includes(pick.from)||book[pick.from]===undefined))pick=null
  const shown=pick?'team':group
  // Released creatures stay in the book, so indices do not move, but appear in no list.
  const box=book.map((m,i)=>i).filter(i=>!team.includes(i)&&!book[i].released)
  const locked=a.trip.locked||{}, rules=a.trip.releaseRules||{max:12}
  if(ask && ask.ids.some(n=>!book[n]||book[n].released))ask=null
  if(bulk && (shown!=='box'||pick)){bulk=null}
  if(bulk)for(const n of [...bulk])if(!box.includes(n)||locked[n])bulk.delete(n)
  const list=shown==='team'?team:box
  if(!list.includes(menu))menu=-1
  if(crewView>=0 && !book[crewView])crewView=-1
  // Remember the focus (activeElement or the controller's highlight) and restore it after
  // redrawing.
  const sheet=$('fieldSheet'), old=sheet.querySelector('.pad-focus[data-key]')||(sheet.contains(document.activeElement)?document.activeElement:null)
  const focusKey=crewFocus||old?.dataset?.key||''
  const usePad=crewPad||!!sheet.querySelector('.pad-focus')
  // A different page (or "replace" switching to the team) starts at the top; the same page keeps
  // its scroll position.
  const scroll=crewShown===shown?$('wildList')?.scrollTop||0:0
  crewShown=shown
  const gone=book.filter(m=>m.released).length
  $('sheetBody').innerHTML='<section id="crew" class="' + (ask?'asking':shown+(crewView>=0?' viewing':menu>=0?' choosing':'')) + '"><header class="wallet"><h3>' + tr('同行伙伴') +
    '</h3><strong>' + tr('收服 {count}', { count: book.length-1 }) + (gone?' · '+tr('放生 {gone}', { gone }):'') +
    '</strong></header><div class="tripTabs"><button id="teamTab" data-key="teamTab">' + tr('队伍 {count}/6', { count: team.length }) +
    '</button><button id="boxTab" data-key="boxTab">' + tr('电脑箱 {count}', { count: box.length }) +
    '</button></div><div id="pickHint"></div><div id="wildList"></div><div id="profile"></div></section>'
  $(shown==='team'?'teamTab':'boxTab').classList.add('gold')
  for(const [id,to] of [['teamTab','team'],['boxTab','box']])$(id).onclick=()=>{group=to;menu=crewView=-1;pick=null;bulk=ask=null;said='';partyPage()}
  tabKeys()
  if(pick){
    $('pickHint').innerHTML='<p>' +
      (pick.kind==='swap'?tr('和{name}换位：选另一只伙伴', { name: '<b>' + crewName(pick.from) + '</b>' }):
      tr('队伍满了，让{name}换下谁？被换下的会回到电脑箱', { name: '<b>' + crewName(pick.from) + '</b>' })) +
      '</p><button id="cancelPick" data-key="cancelPick">' + tr('取消') + '</button>'
    $('cancelPick').onclick=()=>{
      crewFocus='mon'+pick.from
      if(pick.kind==='replace')group='box'
      menu=pick.from
      pick=null
      partyPage()
    }
  }
  if(ask){
    releasePage(a,busy)
    return crewFinish(a,book,busy,focusKey,usePad)
  }
  // "Bulk release" in the box: tap to select, confirm once.
  if(shown==='box'&&!pick&&box.length){
    const free=box.filter(n=>!locked[n])
    if(bulk){
      const twins=duplicates(book,box,team,locked,rules)
      $('pickHint').innerHTML='<p>' + tr('已选') + ' <b id="bulkCount">' + bulk.size + '</b> / ' + Math.min(rules.max||12,free.length) + '<small id="bulkNote" role="status">' +
        (said||BULK_TIP) + '</small></p><button id="bulkTwins" data-key="bulkTwins">' + tr('选重复的') + '</button><button id="bulkGo" data-key="bulkGo"' +
        (bulk.size?' class="gold"':'') + '>' + tr('放生所选') + '</button><button id="bulkCancel" data-key="bulkCancel">' + tr('取消') + '</button>'
      $('bulkTwins').disabled=busy||!twins.length
      $('bulkTwins').onclick=()=>{bulk=new Set(twins);said=tr('每种留一只；更强的、异色和高等级的没有选');partyPage()}
      $('bulkGo').disabled=busy||!bulk.size
      $('bulkGo').onclick=()=>askRelease([...bulk].sort((x,y)=>x-y))
      $('bulkCancel').onclick=()=>{bulk=null;said='';crewFocus='bulkRelease';partyPage()}
    }else{
      $('pickHint').innerHTML='<p role="status">' + (said||(free.length?'':tr('电脑箱里的伙伴都不能放生：初始、结缘和传说的伙伴会一直留着。'))) +
        '</p><button id="bulkRelease" data-key="bulkRelease" class="bulkRelease">' + tr('多选放生') + '</button>'
      $('bulkRelease').disabled=busy||!free.length
      $('bulkRelease').onclick=()=>{
        // The list stays where it is and the focus goes to the first visible creature that can be
        // released.
        const seen=$('wildList').getBoundingClientRect()
        const here=[...$('wildList').querySelectorAll('.monRow')].filter(b=>{ const r=b.getBoundingClientRect(); return pad.visible(b) && r.top>=seen.top-2 && r.bottom<=seen.bottom+2 }).map(b=>+b.dataset.mon).find(n=>!locked[n])
        bulkStart();crewFocus='mon'+(here??free[0]??'');partyPage()
      }
    }
  }
  if(!list.length)$('wildList').innerHTML='<p class="emptyBox">' + tr('队伍满员后，新伙伴会来到这里。') + '</p>'
  list.forEach(n=>{
    const m=book[n], at=team.indexOf(n), btn=document.createElement('button')
    const chosen=!!bulk?.has(n)
    btn.className='monRow'+(at>=0&&at<3?' fights':'')+(menu===n||crewView===n?' viewed':'')+(pick?.from===n?' picking':'')+(chosen?' chosen':'')+(bulk&&locked[n]?' locked':'')
    btn.dataset.key='mon'+n
    btn.dataset.mon=n
    // Those that cannot be released are not disabled, so a controller can reach them and learn why.
    if(bulk&&locked[n])btn.setAttribute('aria-disabled','true')
    else if(bulk)btn.setAttribute('aria-pressed',chosen)
    const tick=bulk?'<em class="tick">'+(locked[n]?'—':chosen?'✓':'')+'</em>':''
    const marks=(at===0?'<em class="fighter lead">' + tr('随行') + '</em>':'')+(at>=0&&at<3?'<em class="fighter">' + tr('出战') + '</em>':'')
    // Cards show only what helps to recognise and compare: name, level, types, three stats. Where
    // it was caught and its moves are under "moves".
    btn.innerHTML=imageTag(m.form,m.shiny)+'<span class="monBody"><span class="monName">'+tick+'<b>'+(m.shiny?'✦ ':'')+map.forms[m.form]+'</b><i>Lv.'+m.level+'</i>'+mounts.rideBadge(index,m)+'</span>'+
      '<span class="monMarks">'+typeBadges(m.form)+marks+'</span>'+
      (bulk&&locked[n]?'<small>'+locked[n]+'</small>':statRow(m))+
      '<progress value="'+(m.next?m.xp-m.floor:1)+'" max="'+(m.next?m.next-m.floor:1)+'"></progress></span>'
    btn.disabled=busy||pick?.kind==='swap'&&pick.from===n
    btn.onclick=()=>{
      if(bulk)return bulkToggle(btn,n)
      if(pick){
        const {kind,from}=pick
        crewFocus='mon'+from
        if(kind==='replace')group='team'
        return crewAct(kind,from,n)
      }
      said=''
      menu=menu===n?-1:n
      crewFocus=menu===n?'menu0':'mon'+n
      partyPage()
    }
    const row=document.createElement('div')
    row.className='partyLine'
    row.append(btn)
    $('wildList').append(row)
    if(menu!==n)return
    // The small menu is right below the row, so pressing down enters it.
    const items=at>=0?[
      ['view',tr('招式')],
      ['swap',tr('换位'),team.length<2],
      ['lead',at===0?tr('随行中'):tr('设为随行'),at===0],
      ['box',tr('寄存'),team.length<=1],
      ['release',tr('放生'),team.length<=1||!!locked[n]],
    ]:[
      ['view',tr('招式')],
      ['in',team.length>=6?tr('入队 · 换下谁'):tr('入队')],
      ['release',tr('放生'),!!locked[n]],
    ]
    items.push(['close',tr('取消')])
    const pop=document.createElement('div')
    pop.className='monMenu'
    items.forEach(([act,label,off],k)=>{
      const b=document.createElement('button')
      b.textContent=label
      b.dataset.act=act
      b.dataset.key=k?'act-'+act:'menu0'
      b.disabled=busy||!!off
      if(act==='box'&&off)b.title=tr('队伍里至少要留一只')
      if(act==='release'&&off)b.title=locked[n]||tr('队伍里至少要留一只')
      b.onclick=()=>{
        if(act==='close'){menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='view'){crewView=crewView===n?-1:n;menu=-1;crewFocus='mon'+n;return partyPage()}
        if(act==='swap'){pick={kind:'swap',from:n};menu=-1;crewFocus='mon'+team.find(x=>x!==n);return partyPage()}
        if(act==='in'&&team.length>=6){pick={kind:'replace',from:n};menu=-1;crewFocus='mon'+team[0];return partyPage()}
        if(act==='release')return askRelease([n])
        crewFocus='mon'+n
        // After storing or adding, the creature is on the other page; the focus goes to its
        // neighbour.
        if(act==='box'||act==='in')crewFocus='mon'+(list[list.indexOf(n)+1]??list[list.indexOf(n)-1]??n)
        if(act==='lead')return crewAct('swap',n,team[0])
        if(act==='box')return crewAct('box',n)
        if(act==='in')return crewAct('in',n)
      }
      pop.append(b)
    })
    row.after(pop)
  })
  $('wildList').scrollTop=scroll
  if(crewView>=0 && !pick){
    const at=team.indexOf(crewView)
    $('profile').innerHTML=memberInfo(crewView) + '<div class="crewKeys">' +
      (at>=0?'<button id="earlier" data-key="earlier">' + tr('上移') + '</button><button id="later" data-key="later">' + tr('下移') + '</button>':'') +
      '<button id="hideInfo" data-key="hideInfo">' + tr('关闭') + '</button></div>'
    if(at>=0){
      $('earlier').disabled=busy||at===0
      $('later').disabled=busy||at===team.length-1
      $('earlier').onclick=()=>{crewFocus='earlier';crewAct('up',crewView)}
      $('later').onclick=()=>{crewFocus='later';crewAct('down',crewView)}
    }
    $('hideInfo').onclick=()=>{crewFocus='mon'+crewView;crewView=-1;partyPage()}
  }
  crewFinish(a,book,busy,focusKey,usePad)
}
function crewFinish(a,book,busy,focusKey,usePad){
  $('crew').dataset.key=crewKey(a.trip,book)
  $('crew').dataset.busy=busy?'1':''
  fillIcons()
  const target=focusKey&&$('sheetBody').querySelector('[data-key="'+focusKey+'"]')
  if(target && !target.disabled){
    if(usePad)pad.mark(target)
    else target.focus({preventScroll:true})
    target.scrollIntoView({block:'nearest'})
    crewFocus=''
    crewPad=false
  }else if(busy && focusKey){
    // Buttons are disabled while waiting for the reply; remember the focus for the redraw.
    crewFocus=focusKey
    crewPad=usePad
  }else{
    crewFocus=''
    crewPad=false
  }
}
// Esc / B goes back one level at a time: second choice, menu, details, then the panel.
export function crewBack(){
  if(!$('crew'))return false
  if(ask){$('askCancel').click();return true}
  if(pick){$('cancelPick').click();return true}
  if(bulk){$('bulkCancel').click();return true}
  if(menu>=0){crewFocus='mon'+menu;menu=-1;partyPage();return true}
  if(crewView>=0){$('hideInfo').click();return true}
  return false
}
function showCrew(){
  group='team'
  crewShown=''
  menu=crewView=-1
  pick=null
  bulk=ask=null
  if(freed)freed.multi=false   // reopened before the result arrived: still tell it, but do not resume the selection
  said=''
  partyPage()
}
// Controller shortcuts in the box: X starts a selection at the cursor; while selecting, X picks
// duplicates and Y releases them.
export function crewShortcut(key){
  if(!$('fieldSheet')?.open || !$('crew')?.classList.contains('box'))return false
  if(bulk){const b=$(key==='x'?'bulkTwins':'bulkGo');if(b&&!b.disabled)b.click();return true}
  if(key!=='x' || !$('bulkRelease') || $('bulkRelease').disabled)return false
  const at=pad.marked()?.dataset.mon, n=at===undefined?-1:+at
  if(n<0 || state.scene.trip.locked?.[n]){$('bulkRelease').click();return true}
  bulkStart(n)
  crewFocus='mon'+n
  partyPage()
  return true
}
