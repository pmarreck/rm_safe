import {createDemo, actions} from './demo.mjs'
import {connect, mountTerminal} from './terminal.mjs'

const byId = id => document.getElementById(id)
const input = byId('command')
const transcript = byId('transcript')
const buttons = Array.from(document.querySelectorAll('#actions button'))
const host = byId('tty')
const status = byId('engine')
function render(model, action, result) {
  const away = model.location === 'trash'
  const restored = !away && action === 2 && result.startsWith('Path ')
  byId('scene').dataset.location = model.location
  byId('message').textContent = restored ? 'Restored to /demo/' :
    away ? 'draft.txt is in the Trash.' : 'draft.txt is in /demo/.'
  buttons[0].disabled = away
  buttons[2].disabled = !away
  const next = away ? (action === 0 ? 1 : 2) : (restored ? 3 : 0)
  buttons.forEach((button, i) => button.classList.toggle('next', i === next))
  input.placeholder = actions[next]
  byId('tip').textContent = [
    'Move the sample file to see where it goes.',
    'Read the log to see the move.',
    'Undo the last manual move.',
    'Read the file to check its contents.'
  ][next]
  byId('welcome').hidden = !!transcript.textContent
}
byId('demo').hidden = false
connect({input, form:byId('prompt'), transcript, reset:byId('reset'), buttons,
         commands:actions, create:createDemo, render})
window.runtime = mountTerminal({host, transcript, input, status}).catch(() => {
  host.hidden = true
  transcript.className = ''
  status.hidden = true
})

function revealRuntime() {
  if (location.hash === '#runtime') byId('runtime').open = true
}
window.addEventListener('hashchange', revealRuntime)
revealRuntime()
