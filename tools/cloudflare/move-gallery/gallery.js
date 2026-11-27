const pokemon = document.querySelector('#pokemon');
const moves = document.querySelector('#move');
const image = document.querySelector('#clip');
const play = document.querySelector('#play');
const previous = document.querySelector('#previous');
const next = document.querySelector('#next');
const loadError = document.querySelector('#clip-error');
const breakdown = document.querySelector('#move-breakdown');
const damageFacts = document.querySelector('#damage-facts');
const visualFacts = document.querySelector('#visual-facts');
const damageNote = document.querySelector('#damage-note');
const query = new URLSearchParams(location.search);
const english = query.get('lang') === 'en';
const nameKey = english ? 'english' : 'name';
const kinds = english ? {ultimate: 'Ultimate', skill: 'Skill', basic: 'Basic attack', adventure: 'Adventure skill'}
                      : {ultimate: '大招', skill: '常规技能', basic: '普攻', adventure: '冒险技能'};
let forms;
let effects = {};
let selectedKind;
let playing = !matchMedia('(prefers-reduced-motion: reduce)').matches;

function showFacts(list, facts) {
  const items = document.createDocumentFragment();
  for (const [label, value] of facts) {
    const row = document.createElement('div');
    const term = document.createElement('dt');
    const detail = document.createElement('dd');
    term.textContent = label;
    detail.textContent = value;
    row.append(term, detail);
    items.append(row);
  }
  list.replaceChildren(items);
}

function showClip() {
  const form = forms[pokemon.selectedIndex];
  const move = form.moves[moves.selectedIndex];
  selectedKind = move.kind;
  const effect = effects[form.id]?.[move.effect_id ?? move.id];
  document.querySelector('#move-effect').textContent = effect?.[nameKey] ?? '';
  const details = effect?.details?.[nameKey];
  breakdown.hidden = !details;
  showFacts(damageFacts, details?.damage ?? []);
  showFacts(visualFacts, details?.visuals ?? []);
  damageNote.hidden = !details?.show_formula_note;
  document.querySelector('#move-name').textContent = move[nameKey];
  document.querySelector('#count').textContent = `${pokemon.selectedIndex + 1} / ${forms.length}`;
  image.alt = english ? `${form.english} uses ${move.english}` : `${form.name}使用「${move.name}」`;
  loadError.hidden = true;
  image.src = playing ? move.animation : move.still;
  play.textContent = english ? (playing ? 'Stop animation' : 'Play animation') : (playing ? '停止播放' : '播放动图');
  previous.disabled = pokemon.selectedIndex === 0;
  next.disabled = pokemon.selectedIndex === forms.length - 1;

  const url = new URL(location.href);
  url.searchParams.set('pokemon', form.id);
  url.searchParams.set('move', move.id);
  history.replaceState(null, '', url);
}

function selectMoves(preferred) {
  const entries = forms[pokemon.selectedIndex].moves;
  moves.replaceChildren(...entries.map(move => {
    const kind = kinds[move.kind] ?? (english ? 'Move' : '招式');
    const example = move.example?.[nameKey];
    return new Option([move[nameKey], kind, example].filter(Boolean).join(' · '), move.id);
  }));
  moves.value = preferred ?? entries.find(move => move.kind === selectedKind)?.id ?? '';
  if (moves.selectedIndex === -1) moves.selectedIndex = 0;
  showClip();
}

function changeForm(delta) {
  const index = pokemon.selectedIndex + delta;
  if (index < 0 || index >= forms.length) return;
  pokemon.selectedIndex = index;
  selectMoves();
}

pokemon.addEventListener('change', () => selectMoves());
moves.addEventListener('change', showClip);
play.addEventListener('click', () => {
  playing = !playing;
  showClip();
});
image.addEventListener('error', () => { loadError.hidden = false; });
previous.addEventListener('click', () => changeForm(-1));
next.addEventListener('click', () => changeForm(1));
window.addEventListener('keydown', event => {
  if (!forms || event.target.closest?.('select, button, summary, a') || event.altKey || event.ctrlKey || event.metaKey) return;
  if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
    event.preventDefault();
    changeForm(event.key === 'ArrowLeft' ? -1 : 1);
  }
});

async function start() {
  const status = document.querySelector('#status');
  if (english) {
    document.documentElement.lang = 'en';
    document.title = 'Move Gallery · Creature Arena';
    document.querySelector('.paging').setAttribute('aria-label', 'Switch Pokémon');
    for (const label of document.querySelectorAll('[data-english]')) label.textContent = label.dataset.english;
  }
  try {
    const [response, effectResponse] = await Promise.all([fetch('moves.json'), fetch('effects.json')]);
    if (effectResponse.ok) effects = await effectResponse.json();
    if (!response.ok) throw new Error('Missing move gallery');
    forms = (await response.json()).filter(form => form.moves.length);
    if (!forms.length) throw new Error('Empty move gallery');
    pokemon.replaceChildren(...forms.map(form => new Option(`${String(form.dex).padStart(3, '0')} · ${form[nameKey]}`, form.id)));
    pokemon.value = query.get('pokemon') ?? '';
    if (pokemon.selectedIndex === -1) pokemon.selectedIndex = 0;
    selectMoves(query.get('move'));
    status.hidden = true;
    document.querySelector('#viewer').hidden = false;
  } catch {
    forms = null;
    status.textContent = english ? 'The move gallery could not load. Refresh to try again.' : '招式图鉴加载失败，请刷新页面重试。';
  }
}

start();
