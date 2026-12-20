// Keep native text editing and an accessible transcript even without a canvas.
// Only the fixed prompt receives ANSI formatting. User text stays printable.
export async function mountTerminal({host, transcript, input, status}) {
  await GhosttyWeb.init()
  const terminal = new GhosttyWeb.Terminal({
    cols: 48, rows: 6, fontSize: 14, fontFamily: '"Berkeley Mono", monospace',
    disableStdin: true, cursorBlink: false, scrollback: 0,
    theme: {background:'#193549', foreground:'#ffffff', yellow:'#ffc600',
            green:'#99d9a4', cursor:'#193549'}
  })
  host.hidden = false
  terminal.open(host)
  const keyboard = host.querySelector('textarea')
  if (keyboard) keyboard.tabIndex = -1
  const fit = () => !host.hidden && terminal.resize(Math.max(20, Math.floor(host.clientWidth / 9.4)), 6)
  fit()
  new ResizeObserver(fit).observe(host)
  host.parentElement.onclick = () => input.focus()
  // @big_o {"function":"terminal.paint","id":"transcript","n":"retained characters","work":"characters rendered","model":"O(n)"}
  const paint = () => {
    const text = transcript.textContent.replace(/^\$ /gm, '\x1b[33m$ \x1b[0m').replaceAll('\n', '\r\n')
    terminal.write('\x1b[?25l\x1b[2J\x1b[H' + text)
  }
  new MutationObserver(paint).observe(transcript, {childList:true})
  paint()
  transcript.className = 'reader'
  status.hidden = false
  status.textContent = 'Ghostty · Show text'
  status.onclick = () => {
    host.hidden = !host.hidden
    transcript.className = host.hidden ? '' : 'reader'
    status.textContent = host.hidden ? 'Show Ghostty' : 'Ghostty · Show text'
    if (host.hidden) transcript.scrollTop = transcript.scrollHeight
    else { fit(); paint() }
  }
}

export function connect({input, form, transcript, reset, buttons, commands, create, render}) {
  let model
  let lines
  function restart() {
    model = create()
    input.value = ''
    lines = []
    transcript.textContent = ''
    render(model, -1, '')
  }
  // @big_o {"function":"terminal.execute","id":"execute","n":"input characters","work":"retained lines","model":"O(1)","basis":"96 characters, last 12 lines"}
  function execute(raw) {
    input.value = ''
    const command = raw.slice(0, 97).replace(/[^ -~]/g, '?').trim()
    if (!command) return
    if (command === 'reset') return restart()
    const result = model.run(command)
    lines.push('$ ' + command)
    if (result) lines.push(...result.split('\n'))
    lines = lines.slice(-12)
    transcript.textContent = lines.join('\n')
    transcript.scrollTop = transcript.scrollHeight
    render(model, commands.indexOf(command), result)
  }
  reset.onclick = restart
  form.onsubmit = event => { event.preventDefault(); execute(input.value || input.placeholder) }
  buttons.forEach((button, i) => { button.onclick = () => execute(commands[i]) })
  restart()
  if (matchMedia('(min-width: 821px)').matches && !navigator.maxTouchPoints && !location.hash)
    input.focus({preventScroll:true})
}
