// Browser boundary. Elm owns controls and request lifetimes. No command is
// interpreted as JS, Lua source, HTML, a host path or a shell program.
customElements.define('rm-scene',class extends HTMLElement {
  connectedCallback() {
    this.replaceChildren(document.getElementById('art').content.cloneNode(true))
  }
})

const app = Elm.Main.init({node:document.getElementById('mount')})
let engine
function handle({serial,command,name,contents}) {
  try {
    if (command === 'reset') engine = createDemo(() => fengari.load(luaSource,'@rm-safe')())
    const output = command === 'reset' ? '' : name ? engine.add(name,contents) : engine.run(command)
    const latest = engine.latest?.path ?? ''
    const nodes = Array.from(engine.snapshot(),([path,contents]) => ({path,contents}))
    app.ports.response.send({serial,output,nodes,latest,code:engine.code,cwd:engine.cwd,
      count:engine.count,undo:engine.undoCommand,choices:engine.choices})
  } catch (error) {
    app.ports.response.send({serial,error:String(error)})
  }
}
app.ports.request.subscribe(handle)

// Native anchors own history. Open a closed disclosure on direct navigation.
function reveal() {
  if (location.hash === '#runtime') document.getElementById('runtime').open = true
}
window.addEventListener('hashchange',reveal)
reveal()
const field = document.getElementById('command')
if (!location.hash && matchMedia('(min-width:821px)').matches && !navigator.maxTouchPoints &&
    document.activeElement === document.body) field.focus({preventScroll:true})

const transcript = document.getElementById('transcript')
const entries = document.getElementById('entries')
// Local scrolling only. Do not move the document or focus when results arrive.
const scroll = new MutationObserver(() => {
  transcript.scrollTop = transcript.childElementCount > 1 ? transcript.lastChild.offsetTop : 0
  const row = entries.querySelector('[aria-pressed=true]')
  if (row) entries.scrollTop = Math.max(0,row.offsetTop - entries.clientHeight / 2)
})
scroll.observe(transcript,{childList:true,characterData:true,subtree:true,attributes:true})
scroll.observe(entries,{childList:true,subtree:true,attributeFilter:['aria-pressed']})
window.addEventListener('pagehide',event => {
  if (event.persisted) return
  scroll.disconnect()
  window.removeEventListener('hashchange',reveal)
  app.ports.request.unsubscribe(handle)
  document.getElementById('tty')?.disconnectedCallback()
})
window.runtime = document.getElementById('tty').ready
