import { tr, idOf } from './i18n.js'
import { speakerColor } from './speakers.js'
// The journal's people page: a portrait of everyone you have met, and the story with the one chosen. Fixed content is in index.people,
// what has happened in trip.people (people.py).
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
import {portrait as villager} from './valley.js'
import {described} from './shop.js'
let toldPerson=''
export const peopleKey=trip=>Object.values(trip.people||{}).join('/')
let part=0
// A story longer than its box is shown in parts.
export function fitStory(info) {
  const rows=[...info.querySelectorAll('.personLine, li')], more=info.querySelector('.storyMore')
  if(!more||!info.clientHeight)return
  const over=()=>info.scrollHeight>info.clientHeight+1
  const only=page=>rows.forEach(li=>{ li.hidden=!page.includes(li) })
  only(rows)
  more.hidden=true
  if(!over())return
  more.hidden=false
  more.textContent='1 / 1'
  const pages=[[]]
  for(const li of rows){
    only([...pages.at(-1),li])
    if(pages.at(-1).length&&over())pages.push([li])
    else pages.at(-1).push(li)
  }
  part%=pages.length
  only(pages[part])
  more.textContent=(part+1)+' / '+pages.length+' · '+tr('再选一次看后面')
}
// The room for it is known once the page is laid out (popup.js).
globalThis.addEventListener?.('prologue:page',()=>{ const info=globalThis.document?.getElementById('personInfo'); if(info)fitStory(info) })
export function peoplePage(body,index,trip,{art,ids,portrait,title}) {
  const met=Object.entries(index.people||{}).filter(([key])=>trip.people?.[key]?.length)
  body.innerHTML=met.length?'<div class="peopleGrid">'+met.map(([key,p])=>
    '<button class="personTile" data-key="person-'+esc(key)+'"><canvas width="48" height="56" data-person="'+esc(key)+'"></canvas><span>'+esc(p.name)+'</span></button>').join('')+
    '</div><article id="personInfo"></article>':
    '<p>' + tr('还没有认识谁。路上遇到的人，会记在这里。') + '</p>'
  const info=body.querySelector('#personInfo')
  if(met.length)described(body,'.personTile',el=>{
    const key=el.dataset.key.slice(7), p=index.people[key]
    if(key!==toldPerson)part=0
    toldPerson=key
    info.innerHTML='<h4><span class="speakerTag" style="--speaker:'+speakerColor(idOf(p))+'">'+esc(p.name)+'</span>'+
      '<small>'+esc(title(p.zone))+'</small></h4><p class="personLine">'+esc(p.line)+'</p><ul>'+
      trip.people[key].map(n=>'<li>'+esc(p.moments[n])+'</li>').join('')+'</ul><p class="storyMore" hidden></p>'
    fitStory(info)
  })(body.querySelector('[data-key="person-'+toldPerson+'"]')||body.querySelector('.personTile'))
  // Choosing the shown person again, or the story itself, turns to its next part.
  const next=()=>{ part++; fitStory(info) }
  for(const tile of body.querySelectorAll('.personTile'))tile.onclick=next
  if(info)info.onclick=next
  const paint=()=>{
    for(const canvas of body.querySelectorAll('[data-person]')){
      const person=index.people[canvas.dataset.person], look=person.look
      if(look[0]==='@')villager(canvas,idOf(person))      // people drawn by the story itself (valley.js)
      else if(typeof look==='string'){if(art.imgs[ids[look]+'Idle'])portrait(canvas,ids[look],true)}
      else portrait(canvas,Array.isArray(look)?art.dressed(...look):look,false)
    }
  }
  paint()
  const forms=met.map(([,p])=>p.look).filter(look=>typeof look==='string'&&look[0]!=='@'&&!art.imgs[ids[look]+'Idle'])
  if(forms.length)art.loadWild(forms,['Idle']).then(()=>body.isConnected&&paint()).catch(()=>{})
}
