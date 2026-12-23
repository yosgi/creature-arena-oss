import { tr, idOf } from './i18n.js'
import { speakerColor } from './speakers.js'
// The journal's people page: a portrait of everyone you have met, and the story with the one chosen. Fixed content is in index.people,
// what has happened in trip.people (people.py).
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
import {portrait as villager} from './valley.js'
import {described} from './shop.js'
let toldPerson=''
export const peopleKey=trip=>Object.values(trip.people||{}).join('/')
export function peoplePage(body,index,trip,{art,ids,portrait,title}) {
  const met=Object.entries(index.people||{}).filter(([key])=>trip.people?.[key]?.length)
  body.innerHTML=met.length?'<div class="peopleGrid">'+met.map(([key,p])=>
    '<button class="personTile" data-key="person-'+esc(key)+'"><canvas width="48" height="56" data-person="'+esc(key)+'"></canvas><span>'+esc(p.name)+'</span></button>').join('')+
    '</div><article id="personInfo"></article>':
    '<p>' + tr('还没有认识谁。路上遇到的人，会记在这里。') + '</p>'
  if(met.length)described(body,'.personTile',el=>{
    const key=toldPerson=el.dataset.key.slice(7), p=index.people[key]
    body.querySelector('#personInfo').innerHTML='<h4><span class="speakerTag" style="--speaker:'+speakerColor(idOf(p))+'">'+esc(p.name)+'</span>'+
      '<small>'+esc(title(p.zone))+'</small></h4><p class="personLine">'+esc(p.line)+'</p><ul>'+
      trip.people[key].map(n=>'<li>'+esc(p.moments[n])+'</li>').join('')+'</ul>'
  })(body.querySelector('[data-key="person-'+toldPerson+'"]')||body.querySelector('.personTile'))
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
