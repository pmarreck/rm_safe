// Output-only renderer. No terminal owns the form field or its caret.
class RmOutput extends HTMLElement {
  static observedAttributes = ['data-text','hidden']
  connectedCallback() {
    // Elm has not finished mounting when connectedCallback fires. Even
    // the no-WASM fallback must publish its result after initialization.
    this.ready = Promise.resolve().then(() => this.open()).catch(() => this.notify(false))
  }

  notify(available) {
    queueMicrotask(() => {
      if (this.isConnected) this.dispatchEvent(new CustomEvent('renderer',{detail:available}))
    })
  }

  async open() {
    if (typeof WebAssembly === 'undefined') return this.notify(false)
    await Promise.all([GhosttyWeb.init(),document.fonts.ready])
    if (!this.isConnected) return
    const terminal = new GhosttyWeb.Terminal({
      cols:48, rows:7, fontSize:14, fontFamily:getComputedStyle(this).fontFamily,
      disableStdin:true, cursorBlink:false, scrollback:0,
      theme:{background:'#193549',foreground:'#ffffff',cursor:'#193549'}
    })
    // Ghostty Web 0.4 requests focus immediately and again after mount.
    terminal.focus = () => {}
    terminal.open(this)
    this.terminal = terminal
    const keyboard = this.querySelector('textarea')
    if (keyboard) keyboard.tabIndex = -1
    this.resize = new ResizeObserver(() => this.paint())
    this.resize.observe(this.parentElement)
    this.notify(true)
    this.paint()
  }

  attributeChangedCallback() { this.paint() }

  paint() {
    if (!this.terminal || !this.isConnected) return
    const width = this.parentElement.clientWidth
    const cols = Math.max(16,Math.floor(width / 9.4))
    const rows = Math.max(1,Math.floor(this.parentElement.clientHeight / 19))
    const lines = (this.dataset.text || '').split('\n')
    const needed = lines.reduce((n,line) => n + Math.max(1,Math.ceil(line.length/cols)),0)
    // Report capacity, never truncate the command when the viewport shrinks.
    if (this.fits !== (needed <= rows)) {
      this.fits = needed <= rows
      this.notify(this.fits)
    }
    if (this.hidden) return
    if (cols !== this.terminal.cols || rows !== this.terminal.rows) this.terminal.resize(cols,rows)
    this.terminal.write('\x1b[?25l\x1b[2J\x1b[H' +
      lines.join('\r\n').replace(/[^ -~\r\n]/g,' ').replace(/^\$ /gm,'\x1b[33m$ \x1b[0m'))
  }

  disconnectedCallback() {
    this.resize?.disconnect()
    this.terminal?.dispose()
    this.terminal = null
  }
}
customElements.define('rm-output',RmOutput)
