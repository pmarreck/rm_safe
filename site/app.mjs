import {createDemo, actions} from './demo.mjs'
import {connect, mountTerminal} from './terminal.mjs'
import {inspector} from './inspector.mjs'

const byId = id => document.getElementById(id)
const input = byId('command')
const transcript = byId('transcript')
const buttons = Array.from(document.querySelectorAll('#actions button'))
const host = byId('tty')
const status = byId('engine')
const inspect = inspector(byId('trash'))
const choices = byId('choices')
const sample = byId('sample')
const modelFactory = () => createDemo(cliText)
let submitCommand

// @big_o {"function":"app.render","id":"view","n":"snapshot entries","work":"rows and choices","model":"O(n)"}
function render(model, action, result) {
  const away = model.location === 'trash'
  const restored = !away && result.includes('restored to /demo/draft.txt')
  const waiting = model.choices.length > 0
  const here = model.cwd === '/demo'
  const snapshot = model.snapshot()
  buttons[2].dataset.run = model.undoCommand
  byId('recover').dataset.run = model.undoCommand
  byId('recover').title = buttons[2].title = model.undoCommand
  byId('cwd').textContent = model.cwd + '/'
  byId('scene').dataset.location = model.location
  byId('message').textContent = restored ? 'Restored to /demo/' :
    away ? 'draft.txt is in the Trash.' : 'draft.txt is in /demo/.'
  buttons.forEach((button,i) => {
    button.disabled = waiting || (i === 0 && (away || !here)) ||
      (i === 2 && !model.count) || (i === 3 && !here)
  })
  const next = model.count ? (action === 0 ? 1 : 2) : (restored ? 3 : 0)
  buttons.forEach((button, i) => button.classList.toggle('next', !button.disabled && i === next))
  input.placeholder = waiting ? 'Answer or cancel' : !here ? 'cd /demo' : next === 2 ? model.undoCommand : actions[next]
  byId('tip').textContent = waiting ? 'Answer the prompt in the terminal.' : !here ?
    'Use cd /demo to return to the samples.' : [
    'Move the sample file to see where it goes.',
    'Read the log to see the move.',
    'Undo the last manual move.',
    'Read the file to check its contents.'
  ][next]
  byId('welcome').hidden = !!transcript.textContent
  choices.replaceChildren()
  if (waiting) {
    for (const value of [...model.choices,'cancel']) {
      const button = document.createElement('button')
      button.type = 'button'
      button.textContent = value
      button.onclick = () => submitCommand(value)
      choices.append(button)
    }
  }
  for (const button of document.querySelectorAll('[data-command]')) button.disabled = waiting
  if (!model.latest) sample.selectedIndex = 0
  for (const option of sample.options) option.disabled = !snapshot.has('/demo/' + option.value)
  if (!sample.value || sample.selectedOptions[0]?.disabled)
    sample.selectedIndex = Array.from(sample.options).findIndex(option => !option.disabled)
  byId('send-sample').disabled = waiting || !sample.value
  sample.disabled = waiting || !sample.value
  byId('recover').disabled = waiting || !model.count
  inspect(model, action === 1 ? model.latest?.path : undefined)
}
byId('demo').hidden = false
byId('trash').hidden = false
submitCommand = connect({input, form:byId('prompt'), transcript, reset:byId('reset'), buttons,
                         commands:actions, create:modelFactory, render})
byId('send-sample').onclick = () => submitCommand('rm-safe ' + (sample.value === 'notes' ? '-r ' : '') +
  '"/demo/' + sample.value + '"')
byId('recover').onclick = () => submitCommand(byId('recover').dataset.run)
for (const button of document.querySelectorAll('[data-command]'))
  button.onclick = () => submitCommand(button.dataset.command)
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
