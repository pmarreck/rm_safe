// Keep native text editing and a selectable transcript even without a canvas.
// Long results open in scrollable text so the start of --help is never lost.
export async function mountTerminal({host, transcript, input, status}) {
  await GhosttyWeb.init()
  const terminal = new GhosttyWeb.Terminal({
    cols: 48, rows: 7, fontSize: 14, fontFamily: '"Berkeley Mono", monospace',
    disableStdin: true, cursorBlink: false, scrollback: 0,
    theme: {background:'#193549', foreground:'#ffffff', yellow:'#ffc600',
            green:'#99d9a4', cursor:'#193549'}
  })
  host.hidden = false
  terminal.open(host)
  const keyboard = host.querySelector('textarea')
  if (keyboard) keyboard.tabIndex = -1
  let textOnly = false
  // @big_o {"function":"terminal.paint","id":"transcript","n":"retained characters","work":"characters rendered","model":"O(n)"}
  function paint() {
    const cols = Math.max(20,Math.floor(host.parentElement.clientWidth / 9.4))
    const current = transcript.textContent.slice(Number(transcript.dataset.start))
    const rows = current.split('\n').reduce((n,line) => n + Math.max(1,Math.ceil(line.length / cols)),0)
    const long = rows > 7 || current.includes('\t') || /[^ -~\n]/.test(current)
    host.hidden = textOnly || long
    transcript.className = host.hidden ? '' : 'reader'
    status.hidden = long
    status.textContent = textOnly ? 'Show Ghostty' : 'Ghostty · Show text'
    if (host.hidden) {
      transcript.scrollTop = 0
      transcript.scrollTop = transcript.childElementCount > 1 ? transcript.lastChild.offsetTop : 0
      return
    }
    if (cols !== terminal.cols) terminal.resize(cols,7)
    const text = transcript.textContent.replace(/[^ -~\n]/g,' ').replace(/^\$ /gm, '\x1b[33m$ \x1b[0m').replaceAll('\n', '\r\n')
    terminal.write('\x1b[?25l\x1b[2J\x1b[H' + text)
  }
  new ResizeObserver(paint).observe(host.parentElement)
  host.parentElement.onclick = () => { if (!host.hidden) input.focus() }
  new MutationObserver(paint).observe(transcript, {childList:true})
  status.onclick = () => { textOnly = !textOnly; paint() }
  paint()
}

export function connect({input, form, transcript, reset, buttons, commands, create, render}) {
  let model
  function restart() {
    model = create()
    input.value = ''
    transcript.parentElement.classList.remove('expanded')
    transcript.replaceChildren()
    transcript.dataset.start = '0'
    render(model, -1, '')
  }
  // @big_o {"function":"terminal.execute","id":"execute","n":"input characters","work":"characters handled","model":"O(n)","basis":"256 character inputs, 12 bounded responses"}
  function execute(raw) {
    input.value = ''
    const command = raw.trim()
    if (!command) return
    if (command === 'reset') return restart()
    const result = model.run(command)
    transcript.parentElement.classList.toggle('expanded',result.split('\n').length > 7)
    const block = document.createElement('span')
    if (transcript.childElementCount === 12) transcript.firstChild.remove()
    transcript.dataset.start = transcript.textContent.length
    block.textContent = (transcript.childElementCount ? '\n' : '') + '$ ' + command + (result ? '\n' + result : '')
    transcript.append(block)
    transcript.scrollTop = transcript.childElementCount > 1 ? block.offsetTop : 0
    render(model, commands.indexOf(command), result)
  }
  reset.onclick = restart
  form.onsubmit = event => { event.preventDefault(); execute(input.value || (model.choices.length ? '' : input.placeholder)) }
  buttons.forEach((button, i) => { button.onclick = () => execute(button.dataset.run || commands[i]) })
  restart()
  if (matchMedia('(min-width: 821px)').matches && !navigator.maxTouchPoints && !location.hash)
    input.focus({preventScroll:true})
  return execute
}
