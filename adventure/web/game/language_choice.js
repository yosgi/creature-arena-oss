// The choice of language on the title page and in the settings. Each language is called by its own
// name, so that players find theirs in any language.
import { tr, language, languageNames, setLanguage } from '../i18n.js'

export const languageRow = () => '<div class="languages" role="group" aria-label="' + tr('语言') + '" hidden></div>'

export async function fillLanguages(root) {
  const row = root.querySelector('.languages')
  if (!row || row.childElementCount) return
  const names = await languageNames()
  if (row.childElementCount || Object.keys(names).length < 2) return
  for (const [id, name] of Object.entries(names)) {
    const button = document.createElement('button')
    button.className = 'lite'
    button.lang = id
    button.textContent = name
    button.setAttribute('aria-pressed', String(id === language))
    button.onclick = () => setLanguage(id)
    row.append(button)
  }
  row.hidden = false
}
