// Filters of the lists, the remembered language and the comments. Every page works without it.

for (const link of document.querySelectorAll('[data-language]')) {
  link.addEventListener('click', () => {
    try { localStorage.setItem('creature-arena-language', link.dataset.language) } catch {}
  })
}

// A form with data-filter shows the entries of a list that match all of its fields: text by
// substring, the others by one of the words in the data attribute of the same name. The choice is
// kept in the address, so that a filtered list can be shared.
function filterList(form) {
  const entries = [...document.querySelector(form.dataset.filter).children]
  const none = form.parentElement.querySelector('.none'), output = form.querySelector('output')
  const wanted = new URLSearchParams(location.search)
  for (const field of form.querySelectorAll('[name]')) field.value = wanted.get(field.name) || ''

  function apply() {
    const choice = [...new FormData(form)].map(([name, value]) => [name, value.trim().toLowerCase()])
      .filter(([, value]) => value)
    let shown = 0
    for (const entry of entries) {
      const fits = choice.every(([name, value]) => name === 'text'
        ? entry.dataset.text.includes(value) : entry.dataset[name].split(' ').includes(value))
      entry.hidden = !fits
      shown += fits
    }
    output.textContent = choice.length ? form.dataset.shown.replace('{shown}', shown) : ''
    none.hidden = shown > 0
    const query = new URLSearchParams(choice).toString()
    history.replaceState(null, '', query ? '?' + query : location.pathname)
  }
  form.addEventListener('input', apply)
  form.addEventListener('submit', event => event.preventDefault())
  form.addEventListener('reset', () => setTimeout(apply)) // the fields change after this event
  apply()
}
document.querySelectorAll('form[data-filter]').forEach(filterList)

for (const button of document.querySelectorAll('[data-comments]')) {
  button.addEventListener('click', () => {
    const script = document.createElement('script')
    script.src = 'https://giscus.app/client.js'
    script.async = true
    script.crossOrigin = 'anonymous'
    for (const [name, value] of Object.entries(JSON.parse(button.dataset.comments))) {
      script.setAttribute('data-' + name, value)
    }
    button.replaceWith(script)
  })
}
