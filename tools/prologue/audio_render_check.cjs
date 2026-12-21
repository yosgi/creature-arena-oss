// 程序化音频的离线渲染检查（web/audio.js）：每种剧情情绪、每张环境声床、每个新音效都用 OfflineAudioContext
// 渲染几秒，断言不是静音、没有 NaN、峰值不超过 1。node 没有 Web Audio，所以借 Chromium 跑。
// 用法：先在 web/ 目录起一个静态服务器，再 node tools/prologue/audio_render_check.cjs http://127.0.0.1:8908
const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const url = process.argv[2] || 'http://127.0.0.1:8908'
;(async () => {
  const browser = await chromium.launch({ channel: 'chrome' })
  try {
    const p = await browser.newPage()
    p.on('pageerror', (err) => { console.error(err); process.exitCode = 1 })
    await p.goto(url + '/audio_demo.html')
    const out = await p.evaluate(async () => {
      const m = await import('./audio.js')
      const sr = 44100
      async function render(seconds, setup) {
        const ctx = new OfflineAudioContext(2, Math.floor(sr * seconds), sr)
        const a = m.createAudio({ context: ctx, prefix: 'render.' + Math.random() + '.' })
        await a.unlock()
        setup(a)
        const buf = await ctx.startRendering()
        let peak = 0, sum = 0, nan = 0, n = 0
        for (let c = 0; c < buf.numberOfChannels; c++) {
          const d = buf.getChannelData(c)
          for (let i = 0; i < d.length; i++) {
            const x = d[i]
            if (!Number.isFinite(x)) { nan++; continue }
            const ax = Math.abs(x); if (ax > peak) peak = ax
            sum += x * x; n++
          }
        }
        a.destroy()
        return { peak, rms: Math.sqrt(sum / Math.max(1, n)), nan }
      }
      const rows = {}
      for (const mood of m.MOODS) rows['mood:' + mood] = await render(5, a => { a.music({ mode: 'field', region: 3, story: mood }); a._pump(5) })
      for (const [name, scene] of [['waves', { mode: 'field', region: 'sea' }], ['wind', { mode: 'field', region: 'mountain' }],
        ['birds', { mode: 'field', region: 'forest' }], ['crickets', { mode: 'field', region: 'meadow', night: true }],
        ['drips', { mode: 'field', region: 'cave' }], ['storm', { mode: 'field', region: 'town', rain: 'storm' }]]) {
        // 只听环境层：音乐音量调到 0
        rows['bed:' + name] = await render(4, a => { a.setVolumes({ music: 0 }); a.music(scene); a._pump(4) })
      }
      for (const cue of m.NEW_CUES.concat(['talk', 'step'])) {
        const o = cue === 'bossIntro' ? { chapter: 3, kind: 'boss' } : cue === 'talk' ? { voice: 'creature' } : cue === 'step' ? { surface: 'bridge' } : {}
        rows['cue:' + cue] = await render(cue === 'badge' || cue === 'legendIntro' ? 3.5 : 2.5, a => a.play(cue, o))
      }
      for (let ch = 0; ch <= 5; ch++) rows['sting:' + ch] = await render(2.5, a => a.play('bossIntro', { chapter: ch, kind: ch % 2 ? 'gym' : 'boss' }))
      return rows
    })
    for (const [k, r] of Object.entries(out)) {
      console.log(k.padEnd(18), 'peak', r.peak.toFixed(3), 'rms', r.rms.toFixed(4))
      assert.equal(r.nan, 0, k + ' has NaN')
      assert.ok(r.peak <= 1, k + ' clips')
      // 很短的提示音（对话哔声、存档）本来就轻：峰值门槛放低，但绝不能是全零
      assert.ok(r.rms > 0.0002 && r.peak > 0.003, k + ' is silent')
    }
    console.log('audio render ok:', Object.keys(out).length, 'renders')
  } finally {
    await browser.close()
  }
})().catch((err) => { console.error(err); process.exit(1) })
