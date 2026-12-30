// The journal: next step, places nearby, friends, people, mounts and the album.
import { tr, joined } from '../i18n.js'
import { skyName } from '../weather.js'
import { map, art, index, region, ids, look } from '../world.js'
import { peoplePage, peopleKey } from '../people.js'
import * as school from '../school.js'
import * as townUi from '../town_games.js'
import * as mounts from '../mounts.js'
import { eggPage, eggKey } from './egg_page.js'
import { heading } from '../world/boards.js'
import { $, send, beep, portrait, state, seat, title, tags, esc } from './context.js'
import { imageTag, fillIcons } from './creature_card.js'
import { keepFocus, tabKeys } from './menu.js'
import * as pad from '../pad.js'
import { badgePicture } from '../town_props.js'

// Badges by the id the server sends, with the name shown.
const BADGES=[['浪花徽章',tr('浪花徽章')],['风铃徽章',tr('风铃徽章')],['枫叶徽章',tr('枫叶徽章')]] // i18n: skip

function journalHint(goal) {
  const gate=goal.via==null?null:map.gates[goal.via]
  const gym=index.spots?.[goal.id]?.kind==='gym'
  // A goal named like its own place needs no second mention of it.
  const destination=goal.z===region?tr('就在这一带。'):title(goal.z)===goal.name?'':tr('在{place}。', { place: title(goal.z) })
  // On which side of the map the road leaves; a door has no side.
  const side=gate?.kind==='gate'?[tr('北边'),tr('东边'),tr('南边'),tr('西边')][heading(gate,map.rows[0].length,map.rows.length)]:''
  const stairs=gate?.kind==='stairs'||gate?.name===tr('楼梯')
  const way=!gate?'':side?tr('可以从{side}的「{name}」过去。', { side, name: gate.name }):stairs?tr('先走楼梯。'):gate.kind==='exit'?tr('先从门口出去。'):tr('可以从「{name}」过去。', { name: gate.name })
  if(goal.note)return joined(goal.note,goal.z===region?'':destination,way)
  // The story says itself what to do next. A goal called like the door needs no second mention of it.
  if(goal.hint)return joined(goal.hint,gate?.name===goal.name?'':way)
  // The heading above has its name already.
  return joined(gym?tr('准备好了，就去挑战吧。'):'',destination,way)
}
// The few places around here worth a look: what is new comes first, and the nearest of it. The map has all of them.
const NEARBY=4
export const nearest=(spots,[x,y])=>{
  const far=s=>Math.hypot(x-s.x*24-12,y-s.y*24-12)
  return spots.filter(s=>!s.hidden).sort((l,r)=>Number(!!l.done)-Number(!!r.done)||far(l)-far(r)).slice(0,NEARBY)
}
// Whether there is a way from here to the next step; the server knows which (goal_way in server/field/signs.py).
export const reachable=goal=>goal.via!=null||goal.z===region
// A single entry longer than the screen: up and down scroll it first and move the cursor at the end.
// next is the control the cursor would move to.
export function scrollGuide(dir,next){
  const box=$('guideBody')
  if(!box || dir!=='up'&&dir!=='down')return false
  const down=dir==='down'
  if(down?box.scrollTop+box.clientHeight>=box.scrollHeight-2:box.scrollTop<=1)return false
  if(next&&box.contains(next)){
    const r=next.getBoundingClientRect(), b=box.getBoundingClientRect(), reach=b.height*.5
    if(down?r.top<b.bottom+reach:r.bottom>b.top-reach)return false
  }
  box.scrollBy({top:(down?1:-1)*Math.max(80,box.clientHeight*.45),behavior:'smooth'})
  return true
}
function sheetAction(id,action,value){
  if($(id))$(id).onclick=()=>{ $('fieldSheet').close();send(action,value) }
}
export function guide(tab='next'){
  keepFocus($('sheetBody'),()=>drawGuide(tab))
}
function drawGuide(tab){
  // The page of small things found on the way appears with the first of them.
  const a=state.scene.trip,stats=a.stats,found=!!a.eggs?.found.length
  if(tab==='eggs'&&!found)tab='next'
  $('sheetBody').innerHTML='<section id="guide"><header class="wallet"><h3>' + title(region) + '</h3><strong>' + skyName(a.sky,look(region)) + ' · ' + (a.low?tr('退潮'):tr('涨潮')) +
    '</strong></header><div class="tripTabs"><button id="nextPage">' + tr('下一步') + '</button><button id="friendsPage">' + tr('同行') + '</button><button id="peoplePage">' + tr('人物') +
    '</button>' + (found ? '<button id="eggsPage">' + tr('路上的事') + '</button>' : '') + '<button id="memoryPage">' + tr('纪念册') + '</button></div><div id="guideBody"></div></section>'
  for(const page of ['next','friends','people',...(found?['eggs']:[]),'memory'])$(page+'Page').onclick=()=>{beep('pageTurn');guide(page);toGoal()}
  $(tab+'Page').classList.add('gold')
  tabKeys()
  $('guide').dataset.tab=tab
  $('guide').dataset.signature=guideKey(a)
  const body=$('guideBody')
  if(tab==='next'){
    const goal=state.scene.goal, go=goal&&reachable(goal)
    body.innerHTML=(a.school?.stolen?school.COVER:'')+'<section class="journalHint">'+(goal?
      '<h4>'+esc(goal.name)+'</h4><p>'+esc(journalHint(goal))+'</p>'+(go?'<button class="gold" id="goGoal">'+tr('现在就去')+' ›</button>':''):
      '<p>' + tr('这段旅程先走到这里。前面的路还在修，修好以前，可以坐小火车、钓鱼、骑伙伴出海，或者去看看认识的人。') + '</p>')+'</section>'
    // What waits besides the main road, such as the evening with Ampharos. It stays until that is over.
    const aside=a.lamp?.aside
    if(aside&&goal?.id!=='lamplight')body.insertAdjacentHTML('beforeend','<section class="journalHint aside"><h4>'+esc(aside.name)+'</h4><p>'+esc(aside.hint)+'</p></section>')
    if(go)$('goGoal').onclick=()=>{ $('fieldSheet').close();send('goal') }
    // What there is around here follows on the same page.
    const p=state.players[seat].pos
    const entries=nearest(a.spots,p)
    const trails=a.spots.filter(s=>s.hidden && s.stage>0)
    body.insertAdjacentHTML('beforeend','<h4 class="guideHead">' + tr('附近') + '</h4><div class="paths"></div><div id="discoveries"></div>')
    for(const n of a.roads){
      const [,name,z,to]=index.tracks[n]
      if(z!==region&&to!==region)continue
      const b=document.createElement('button')
      b.textContent=name+' → '+title(z===region?to:z)
      b.onclick=()=>{ $('fieldSheet').close();send('shortcut',n) }
      body.querySelector('.paths').append(b)
    }
    for(const s of entries){
      const b=document.createElement('button')
      b.dataset.site=s.id
      const d=Math.hypot(p[0]-s.x*24-12,p[1]-s.y*24-12)
      b.innerHTML='<i class="'+s.kind+'">'+(s.done&&s.been&&!s.stranger?'✓':s.kind==='elite'?'？':tags[s.kind])+'</i><span>'+(s.stranger?tr('还没说过话的人'):s.name)+
        (s.level && s.kind!=='elite'?'<small>Lv.'+s.level+'</small>':'')+'</span><b>'+(d<43?tr('查看'):tr('{d} 步', { d: Math.ceil(d/24) }))+' ›</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    for(const s of trails){
      const b=document.createElement('button')
      b.dataset.site=s.id
      b.className='trail'
      b.innerHTML='<i class="elite">？</i><span>' + tr('追踪中 · {name}', { name: s.name }) + '<small>' + (s.trace||tr('就在这附近')) + '</small></span><b>' + tr('自己找 ›') + '</b>'
      b.onclick=()=>{ $('fieldSheet').close();send('site',s.id) }
      $('discoveries').append(b)
    }
    if(!entries.length&&!trails.length)$('discoveries').innerHTML='<p>'+(region<index.zones.length?tr('这一带没看到明显的动静。留意地上的足迹。'):tr('看看屋内的陈设，或出门继续探索。'))+'</p>'
    body.insertAdjacentHTML('beforeend','<button id="searchPoint">' + tr('四处找找有没有痕迹') + '</button>')
    $('searchPoint').disabled=!a.spots.length
    sheetAction('searchPoint','search')
  }else if(tab==='friends'){
    const mark=a.marks[1-seat]
    mounts.ridesPage(body,index,state.scene.book,a,imageTag)
    body.insertAdjacentHTML('afterbegin','<div class="friendCard"><strong id="peerName"></strong><small>' + (state.players[1-seat].apart?tr('在雾里走散了'):title(state.players[1-seat].region)) +
      (a.bot?tr(' · AI 同行'):tr(' · 在线')) + '</small><p>' +
      tr('劲敌战 {duels} 场　{wins} 胜　{losses} 负', { duels: stats.duels, wins: stats.wins, losses: stats.losses }) + '</p><button class="gold" id="duel">' + tr('发起劲敌对战') + '</button>' +
      (state.solo?'':'<button id="markHere">' + tr('标记这里') + '</button><button id="shareEvidence">' + tr('分享线索') + '</button>' +
        (mark?'<button id="goMark">' + tr('好友标记 · {place} ({x}, {y})', { place: title(mark[0]), x: mark[1], y: mark[2] }) + '</button>':'')) +
      (a.clue?'<p>' + a.clue + '</p>':'') + (a.observer?'<p>' + tr('好友发现　{observer}', { observer: a.observer }) + '</p>':'') +
      '</div><h4 class="guideHead">' + tr('坐骑') + '</h4>')
    fillIcons()
    // pictures of those never met are not loaded yet
    art.loadWild(Object.keys(index.mounts.rides),['Idle']).then(()=>$('peerName')?.isConnected&&fillIcons()).catch(()=>{})
    $('peerName').textContent=state.players[1-seat].name
    $('duel').disabled=(!state.solo&&a.bot)||!!a.invited||!!a.apart||!!a.hush?.some(Boolean)
    sheetAction('duel','duel')
    sheetAction('markHere','mark')
    if($('shareEvidence'))$('shareEvidence').disabled=!a.clue
    sheetAction('shareEvidence','share')
    if($('goMark'))$('goMark').disabled=mark[0]!==region
  }else if(tab==='people'){
    peoplePage(body,index,a,{art,ids,portrait,title})
  }else if(tab==='eggs' && !a.school?.stolen){
    eggPage(body,a.eggs.found)
  }else if(a.school?.stolen){
    body.innerHTML=school.COVER + '<p class="journalHint">' + tr('纪念册夹在手记里，也被叼走了。找到阿影就能拿回来，离开这一带也会自己飞回来。') + '</p>'
  }else{
    // Photos received on the way: [canvas id, caption, how to draw]; add new ones here.
    const album=[
      a.dragonPhoto&&['dragonPhoto',tr('和电龙的合照 · 灯塔下'),cv=>art.dragonPhoto(cv,a.dragonPhoto)],
      a.bayPhoto&&['bayPhoto',tr('毯子下的旧照 · 沉船底舱'),cv=>art.oldPhoto(cv)],
    ].filter(Boolean)
    body.innerHTML='<div class="photoWall"><div class="tripPhoto"><canvas id="pairPhoto" width="320" height="174"></canvas><strong>' + tr('出发那天 · 潮汐镇') + '</strong></div>' +
      album.map(([id,label])=>'<div class="tripPhoto"><canvas id="'+id+'" width="320" height="174"></canvas><strong>'+label+'</strong></div>').join('') +
      '</div><p>' +
      tr('{seen} / {all} 区域　{battles} 场战斗　{coops} 次合作　{rescues} 次救援', { seen: a.visited.filter(z=>z<index.zones.length).length, all: index.zones.length, battles: stats.battles, coops: stats.coops, rescues: stats.rescues }) +
      '</p><div class="medals">' +
      BADGES.map(([id,name])=>'<span class="'+(a.badges.includes(id)?'won':'')+'">'+'<i class="drawn" aria-hidden="true"></i>'+name+'</span>').join('') +
      '</div><small>' + (state.saved?tr('自动存档 · 原设备可继续'):tr('存档暂不可用')) + '</small>' + (a.school?.page?school.page(a.school.four):'') +
      '<div class="keepsakes">' + (a.keepsakes||[]).map(k=>'<div class="keepsake"><strong>'+esc(k.title)+'</strong>'+(k.snap?'<canvas class="townSnap"></canvas>':'')+'<p>'+esc(k.text)+'</p></div>').join('') + '</div>' +
      '<div class="travelNotes">' +
      // The newest first. What the story keeps is often in the log as well and is told once, in its place there; the
      // rest is older than the log. A mark without words is no memory.
      [...new Set([...a.log.slice().reverse(),...Object.values(a.story).reverse(),a.evolution,a.first])].filter(line=>/\p{L}/u.test(line||'')).map(line=>'<p>'+line+'</p>').join('') + '</div>'
    body.querySelectorAll('.medals .drawn').forEach((el,n)=>el.append(badgePicture(BADGES[n][0],20).image))
    // on the day of departure they had not met Ampharos yet; there is another photo with it
    art.photo($('pairPhoto'),state.players,[0,0],false,false)
    for(const [id,,paint] of album)paint($(id))
    const snaps=(a.keepsakes||[]).filter(k=>k.snap)
    body.querySelectorAll('.townSnap').forEach((c,n)=>townUi.snapshot(c,snaps[n].snap,art))
  }
  school.paintPages(body)
  // The cursor starts on the next step of the story, not on whatever happens to be near.
  if(!body.closest('dialog')?.open)toGoal()
}
// Also when they turn back to this page: one press goes there, as when the journal has just opened.
export function toGoal(){
  if($('goGoal'))requestAnimationFrame(()=>{ if($('goGoal')&&$('fieldSheet').open){pad.clear();$('goGoal').focus({preventScroll:true})} })
}
export function guideKey(a){
  return [JSON.stringify(state.scene.goal),a.lamp?.aside?.hint,eggKey(a),mounts.ridesKey(index,state.scene.book,a),a.sky,a.low,a.roads.length,a.bot,a.invited?.ticket,!!a.hush?.some(Boolean),a.marks[1-seat],a.observer,(a.keepsakes||[]).length,!!a.dragonPhoto,!!a.bayPhoto,!!a.school?.stolen,!!a.school?.page,!!a.school?.four,peopleKey(a),a.spots.map(s=>s.id+Number(s.done)+(s.stage??'')).join()].join('|')
}
