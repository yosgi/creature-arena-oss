// Per-tab journal for mobile browser reloads. Never stores room links or tokens.
(() => {
  const build = ARENA_BUILD_ID;
  const tabKey = 'creature-arena-diag-tab';
  let tabId;
  try {
    tabId = sessionStorage.getItem(tabKey);
    if (!tabId) {
      tabId = Math.random().toString(36).slice(2);
      sessionStorage.setItem(tabKey, tabId);
    }
  } catch (_) {
    tabId = 'fallback';
  }
  const journalKey = 'creature-arena-diag-journal-' + tabId;
  const sessionKey = 'creature-arena-diag-session-' + tabId;
  const read = (key, fallback) => {
    try { return JSON.parse(localStorage.getItem(key) || 'null') ?? fallback; }
    catch (_) { return fallback; }
  };
  const write = (key, value) => {
    try { localStorage.setItem(key, JSON.stringify(value)); } catch (_) {}
  };
  let journal = read(journalKey, []);
  if (!Array.isArray(journal)) journal = [];
  const safe = value => String(value).replace(/https?:\/\/\S+/gi, '[url]')
    .replace(/\/join\/[a-f0-9]{16,128}/gi, '/join/[token]').slice(0, 240);
  const record = (kind, detail = '') => {
    journal.push({ time: Date.now(), kind: safe(kind).slice(0, 48), detail: safe(detail) });
    journal = journal.slice(-160);
    write(journalKey, journal);
  };
  let memory = null;
  const captureMemory = (result) => {
    try {
      const exports = (result.instance || result).exports;
      for (const key in exports) {
        if (exports[key] instanceof WebAssembly.Memory) memory = exports[key];
      }
    } catch (_) {}
    return result;
  };
  const instantiate = WebAssembly.instantiate.bind(WebAssembly);
  WebAssembly.instantiate = (...args) => instantiate(...args).then(captureMemory);
  if (WebAssembly.instantiateStreaming) {
    const streaming = WebAssembly.instantiateStreaming.bind(WebAssembly);
    WebAssembly.instantiateStreaming = (...args) => streaming(...args).then(captureMemory);
  }
  const mb = (bytes) => Math.round(bytes / 1048576);
  const wasmMB = () => memory ? mb(memory.buffer.byteLength) : 0;
  const jsMB = () => performance.memory ? mb(performance.memory.usedJSHeapSize) : null;
  const engineMetrics = () => window.__creatureArenaEngineMetrics || {};
  const previous = read(sessionKey, null);
  const now = Date.now();
  if (previous && !previous.ended) {
    const state = previous.visible && now - previous.beat < 15000 ? 'foreground' :
      previous.visible ? 'unknown' : 'background';
    record('previous-session-interrupted', `${state}; build ${previous.build}; ` +
      `ran ${Math.max(0, Math.round((previous.beat - previous.start) / 1000))}s; ` +
      `wasm peak ${previous.wasmPeak || 0} MB; JS peak ${previous.jsPeak || 'n/a'} MB; ` +
      `GPU texture peak ${previous.texturePeak || 'n/a'} MB; FPS min ${previous.fpsMin || 'n/a'}`);
  } else if (previous && previous.ended) {
    record('previous-session-ended', previous.ended);
  }
  const canvas = document.getElementById('canvas');
  const viewport = () => {
    const v = window.visualViewport;
    const r = canvas.getBoundingClientRect();
    return `visual ${Math.round(v?.width || innerWidth)}x${Math.round(v?.height || innerHeight)}` +
      ` at ${Math.round(v?.offsetLeft || 0)},${Math.round(v?.offsetTop || 0)}; ` +
      `layout ${innerWidth}x${innerHeight}; canvas CSS ${Math.round(r.width)}x${Math.round(r.height)}` +
      ` at ${Math.round(r.left)},${Math.round(r.top)}; backing ${canvas.width}x${canvas.height}; DPR ${devicePixelRatio}`;
  };
  const session = { build, start: now, beat: now, visible: document.visibilityState === 'visible',
    ended: '', wasmPeak: 0, jsPeak: 0, texturePeak: 0, fpsMin: 0, canvas: '' };
  const show = new URLSearchParams(location.search).get('diag') === '1';
  let panel = null;
  if (show) {
    panel = document.createElement('pre');
    panel.style.cssText = 'position:fixed;z-index:99999;left:0;right:0;bottom:0;max-height:38vh;overflow:auto;' +
      'margin:0;padding:8px 10px calc(8px + env(safe-area-inset-bottom));color:#c9faff;' +
      'background:#07121eea;font:11px/1.4 monospace;white-space:pre-wrap;pointer-events:none';
    document.body.appendChild(panel);
  }
  const beat = () => {
    session.beat = Date.now();
    session.visible = document.visibilityState === 'visible';
    session.wasmPeak = Math.max(session.wasmPeak, wasmMB());
    const js = jsMB();
    if (js !== null) session.jsPeak = Math.max(session.jsPeak, js);
    const engine = engineMetrics();
    if (engine.textureMB > 0) session.texturePeak = Math.max(session.texturePeak, engine.textureMB);
    if (session.visible && engine.fps > 0) session.fpsMin = session.fpsMin ? Math.min(session.fpsMin, engine.fps) : engine.fps;
    session.canvas = `${canvas.width}x${canvas.height}`;
    write(sessionKey, session);
    if (panel) {
      const lines = journal.slice(-8).map(e => `${new Date(e.time).toLocaleTimeString()} ${e.kind} ${e.detail}`);
      panel.textContent = `build ${build.slice(0, 8)} | canvas ${session.canvas}\n` +
        `wasm ${wasmMB()} MB (peak ${session.wasmPeak}) | JS ${js ?? 'n/a'} MB (peak ${session.jsPeak || 'n/a'})\n` +
        `GPU tex ${engine.textureMB || 'n/a'} MB (peak ${session.texturePeak || 'n/a'}) | ` +
        `FPS ${engine.fps || 'n/a'} (min ${session.fpsMin || 'n/a'}) | draw ${engine.drawCalls || 'n/a'}\n` + lines.join('\n');
    }
  };
  window.__creatureArenaDiagnostics = () => ({ session: { ...session }, journal: journal.slice() });
  window.__creatureArenaLog = (kind, detail) => {
    // Preserve per-match memory checkpoints so the next report can distinguish
    // accumulation across matches from a spike inside one battle.
    if (kind === 'battle-start' || kind === 'battle-result' || kind === 'screen') {
      const engine = engineMetrics();
      detail = `${detail}; wasm ${wasmMB()} MB; GPU tex ${engine.textureMB ?? 'n/a'} MB`;
    }
    record(kind, detail);
  };
  window.__creatureArenaDiagnosticText = () => {
    const engine = engineMetrics();
    return [`Pokémon Rumblefield diagnostic log`, `Build: ${build}`,
      `Session: ${new Date(session.start).toISOString()}, ${session.visible ? 'foreground' : 'background'}`,
      `Viewport: ${viewport()}`,
      `Memory: wasm ${wasmMB()} MB (peak ${session.wasmPeak}); JS ${jsMB() ?? 'n/a'} MB (peak ${session.jsPeak || 'n/a'}); GPU textures peak ${session.texturePeak || 'n/a'} MB`,
      `Render: FPS ${engine.fps || 'n/a'} (min ${session.fpsMin || 'n/a'}); draw calls ${engine.drawCalls || 'n/a'}`,
      ...journal.map(e => `${new Date(e.time).toISOString()} ${e.kind} ${e.detail}`)].join('\n');
  };
  record('load', performance.getEntriesByType('navigation')[0]?.type || 'unknown');
  let lastViewport = '';
  let viewportTimer = 0;
  const recordViewport = () => {
    clearTimeout(viewportTimer);
    viewportTimer = setTimeout(() => {
      const current = viewport();
      if (current !== lastViewport) { record('viewport', current); lastViewport = current; }
    }, 350);
  };
  recordViewport();
  window.addEventListener('resize', recordViewport);
  window.addEventListener('orientationchange', recordViewport);
  window.visualViewport?.addEventListener('resize', recordViewport);
  window.visualViewport?.addEventListener('scroll', recordViewport);
  beat();
  setInterval(beat, 5000);
  const end = (reason) => { if (!session.ended) session.ended = reason; beat(); };
  window.addEventListener('pagehide', () => { record('pagehide'); end('pagehide'); });
  window.addEventListener('beforeunload', () => end('beforeunload'));
  window.addEventListener('pageshow', event => { if (event.persisted) { session.ended = ''; record('pageshow', 'bfcache'); beat(); } });
  document.addEventListener('visibilitychange', () => { record('visibility', document.visibilityState); beat(); });
  window.addEventListener('error', event => record('error', event.message || 'unknown'));
  window.addEventListener('unhandledrejection', event => record('rejection', String(event.reason)));
  canvas.addEventListener('webglcontextlost', () => record('webglcontextlost', `wasm ${wasmMB()} MB`));
})();
