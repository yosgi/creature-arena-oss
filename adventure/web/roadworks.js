// Roadworks: exits that are not open yet get a wooden barrier, a sign and a slowly pulsing lamp.
// The server decides which ones (regions.ROADWORKS).
const BOX=24, wood='#b9824c', dark='#6d4527', edge='#2c1a1e', cream='#fff0c4', red='#e06a4c'
function trestle(c,x,y) {
  c.fillStyle='#0003'; c.fillRect(x-12,y+5,24,3)
  c.fillStyle=edge
  c.fillRect(x-10,y-9,4,16); c.fillRect(x+6,y-9,4,16)
  c.fillStyle=dark
  c.fillRect(x-9,y-8,2,14); c.fillRect(x+7,y-8,2,14)
  for(const v of [-9,-2]) {
    c.fillStyle=edge; c.fillRect(x-13,y+v-1,26,6)
    c.fillStyle=cream; c.fillRect(x-12,y+v,24,4)
    c.fillStyle=red
    for(let u=-12;u<12;u+=8) c.fillRect(x+u,y+v,4,4)
  }
}
// One cell of a barrier that runs away from the viewer, across a road to the east or west.
function rail(c,x,y,end) {
  c.fillStyle='#0003'; c.fillRect(x-1,y+3,11,BOX)
  c.fillStyle=edge; c.fillRect(x-5,y-7,10,BOX+(end?4:0))
  for(let n=0;n<4;n++) { c.fillStyle=n%2?red:cream; c.fillRect(x-4,y-6+n*6,8,6) }
  c.fillStyle='#fff6'; c.fillRect(x-4,y-6,2,BOX)
  c.fillStyle='#0002'; c.fillRect(x+2,y-6,2,BOX)
  if(end) for(const v of [18,24]) { c.fillStyle=edge; c.fillRect(x-5,y+v-1,10,6); c.fillStyle=v>20?cream:red; c.fillRect(x-4,y+v,8,4) }
  c.fillStyle=edge; c.fillRect(x-5,y+(end?29:9),3,5); c.fillRect(x+2,y+(end?29:9),3,5)
}
export function roadworks(c,objects,gate,t) {
  if(!gate) return
  const x=gate.x*BOX+12, y=gate.y*BOX+12
  // The cells it closes (world/regions.py `fence`): a line across the road.
  const line=gate.fence||[[gate.x-1,gate.y],[gate.x,gate.y],[gate.x+1,gate.y]], [first,last]=[line[0],line.at(-1)]
  const across=first[0]===last[0]&&line.length>1, inner=gate.x>32?-1:1
  if(across) for(const [i,[,b]] of line.entries()) objects.push([b*BOX+20,()=>rail(c,x,b*BOX,i===line.length-1)])
  else for(const [a] of line) objects.push([y+8,()=>trestle(c,a*BOX+12,y)])
  // The sign stands beside the barrier; across a road to the east or west behind it, where it hides nobody.
  const u=across?x-inner*26:last[0]*BOX+27, v=across?first[1]*BOX+12:y+(gate.y<=10?14:-10)
  objects.push([v+9,()=>{
    c.fillStyle='#0003'; c.fillRect(u-7,v+6,14,3)
    c.fillStyle=edge; c.fillRect(u-3,v-8,6,16)
    c.fillStyle=dark; c.fillRect(u-2,v-8,4,15)
    c.fillStyle=edge; c.fillRect(u-13,v-22,26,16)
    c.fillStyle=wood; c.fillRect(u-12,v-21,24,14)
    c.fillStyle='#d6a468'; c.fillRect(u-12,v-21,24,2)
    // A small shovel and a piece of road, understandable without words.
    c.fillStyle=cream; c.fillRect(u-8,v-17,2,6); c.fillRect(u-9,v-12,4,3)
    c.fillStyle=edge; c.fillRect(u-2,v-16,10,6)
    c.fillStyle=cream; c.fillRect(u,v-13,2,1); c.fillRect(u+4,v-13,2,1)
    const lit=.5+.5*Math.sin(t*2.2)
    c.fillStyle=edge; c.fillRect(u-3,v-27,6,6)
    c.fillStyle=lit>.45?'#ffd76a':'#a8742f'; c.fillRect(u-2,v-26,4,4)
    if(lit>.45){ c.globalAlpha=.16*lit; c.beginPath(); c.arc(u,v-24,11,0,7); c.fill(); c.globalAlpha=1 }
  }])
}
