// Top document only. The couch host forwards input to each seat itself.
(() => {
  if (location.origin !== 'http://127.0.0.1:18774' && (location.origin !== 'https://creature-arena.pages.dev' || !location.pathname.startsWith('/prologue/'))) return
  const webPads = navigator.getGamepads?.bind(navigator)
  let native = []
  const devices = () => {
    if (native.some(Boolean)) return native
    try { return Array.from(webPads?.() || []) } catch { return [] }
  }
  // Expose only normalized control state. No identifiers, messages to native,
  // or access to input while another window is in front.
  window.rumblefieldControllers = rows => {
    const old = native
    native = rows.map((row,index) => row && ({
      index, id: 'Mac Controller ' + (index+1), mapping:'standard', connected:true,
      axes:row.slice(0,4), timestamp:performance.now(),
      buttons:row.slice(4).map(value=>({value,pressed:value>0.5,touched:value>0}))
    }))
    for (let i=0;i<Math.max(old.length,native.length);i++) {
      if (!!old[i] !== !!native[i]) {
        const e = new Event(native[i] ? 'gamepadconnected' : 'gamepaddisconnected')
        Object.defineProperty(e,'gamepad',{value:native[i] || {...old[i],connected:false}})
        window.dispatchEvent(e)
      }
    }
  }
  try { Object.defineProperty(navigator,'getGamepads',{value:devices,configurable:true}) } catch {}
  if (location.pathname.endsWith('/couch.html') || new URL(location.href).searchParams.has('couch')) return

  // The original hosted build has a couch input receiver but no 1P poller.
  // Later builds export sample() from pad.js and own the complete input loop.
  async function start() {
    const pad = await import(new URL('./pad.js',location.href).href)
    if (typeof pad.sample === 'function') return
    const keys = {a:0,b:1,x:2,y:3,lb:4,rb:5,back:8,start:9,l3:10}
    let seat = null, previous = {}, direction = '', next = 0
    function release() {
      if (seat === null) return
      seat = null
      previous = {}
      direction = ''
      window.couchApi?.input({x:0,y:0,held:{},press:{},nav:''})
      pad.clear()
      document.querySelectorAll('[data-pad]').forEach(el=>delete el.dataset.pad)
      const hint = document.getElementById('padHint')
      if (hint) hint.hidden = true
    }
    addEventListener('blur', release)
    addEventListener('keydown', release, true)
    addEventListener('pointerdown', release, true)
    document.addEventListener('visibilitychange',()=>{ if (document.hidden) release() })
    function poll(now) {
      requestAnimationFrame(poll)
      if (!window.couchApi || document.hidden || !document.hasFocus()) return release()
      const pads = devices()
      if (seat !== null && !pads[seat]?.connected) release()
      const waking = seat === null
      if (waking) {
        const active = pads.find(g => g?.connected && (g.buttons.some(b=>b.pressed) || Math.hypot(g.axes[0]||0,g.axes[1]||0)>.36))
        if (!active) return
        seat = active.index
      }
      const g = pads[seat], button = n => !!g.buttons[n]?.pressed
      const dead = v => Math.abs(v)>.22 ? v : 0
      let x = dead(g.axes[0]), y = dead(g.axes[1])
      const dx = button(15)-button(14), dy = button(13)-button(12)
      if (dx || dy) { x=dx; y=dy }
      const held = {}, press = {}
      for (const [k,n] of Object.entries(keys)) {
        held[k]=button(n)
        press[k]=!waking && held[k] && !previous[k]
      }
      previous=held
      const dir = Math.max(Math.abs(x),Math.abs(y))<.55 ? '' :
        Math.abs(x)>Math.abs(y) ? (x>0?'right':'left') : (y>0?'down':'up')
      let nav=''
      if (dir!==direction) { direction=dir; nav=dir; next=now+380 }
      else if (dir && now>=next) { nav=dir; next=now+140 }
      window.couchApi.input({x,y,held,press,nav})
    }
    requestAnimationFrame(poll)
  }
  addEventListener('DOMContentLoaded',start,{once:true})
})()
