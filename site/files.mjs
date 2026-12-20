// The virtual Linux account has XDG_DATA_HOME=/demo and a fixed UTC clock.
// Only these entries exist. Paths never reach a host filesystem API.
export const trashRoot = '/demo/Trash'
const filesRoot = trashRoot + '/files'
const infoRoot = trashRoot + '/info'
const logRoot = trashRoot + '/rm-safe-log'

// @big_o {"function":"files.resolveDemo","id":"demo-path","n":"path characters","work":"characters","model":"O(n)"}
export function resolveDemo(path, cwd = '/demo') {
  const expanded = path.replace(/^(?:\$XDG_DATA_HOME|\$\{XDG_DATA_HOME\}|~\/\.local\/share)(?=\/|$)/, '/demo')
  const absolute = expanded.startsWith('/') ? expanded : cwd + '/' + expanded
  const parts = absolute.split('/').filter(part => part && part !== '.')
  if (parts.includes('..')) return null
  const full = '/' + parts.join('/')
  return full === '/demo' || full.startsWith('/demo/') ? full : null
}

// A directory holds one subtree. Moving it changes the prefix once and
// creates exactly one .trashinfo file, regardless of the number of children.
export function sampleFiles() {
  const entries = new Map([
    ['draft.txt', 'Meet at the lighthouse.'],
    ['field notes.txt', 'High tide at noon.'],
    ['notes', {'todo.txt':'Photograph the lighthouse.'}]
  ])
  const info = new Map()
  const log = []
  const active = new Map()
  let serial = 0

  // @big_o {"function":"files.record","id":"record","n":"retained events","work":"array slots","model":"O(1)","basis":"8 records, fixed sample paths"}
  function record(action, source, target) {
    const time = new Date(Date.UTC(2026, 5, 15, 12, 0, serial++))
    const iso = time.toISOString().slice(0,19)
    const name = time.getTime() + '000000-0001-42-' + source.replaceAll('/', '⁄')
    const path = logRoot + '/days/' + iso.slice(0,10) + '/' + name
    const text = [iso + 'Z', 'demo', action, source, target, ''].join('\t')
    log.unshift({action, source, target, path, text})
    // Never age out the only undo record of an item still in the demo Trash.
    if (action === 'TRASH_MANUAL') active.set(source,log[0])
    if (action === 'TRASH_RESTORE') active.delete(target)
    if (log.length > 8) log.splice(log.findLastIndex(row => active.get(row.source) !== row),1)
    return iso
  }

  // @big_o {"function":"files.snapshot","id":"snapshot","n":"virtual entries","work":"map entries","model":"O(n)"}
  function snapshot() {
    // Emit a depth-first listing shared by tree, ls and the clickable inspector.
    const nodes = new Map([['/demo',null]])
    function addSample(parent,name,data) {
      const path = parent + '/' + name
      if (typeof data === 'string') nodes.set(path,data)
      else {
        nodes.set(path,null)
        for (const [child, text] of Object.entries(data)) nodes.set(path + '/' + child,text)
      }
    }
    for (const [name,data] of entries) if (!info.has(name)) addSample('/demo',name,data)
    nodes.set(trashRoot,null)
    nodes.set(filesRoot,null)
    for (const name of info.keys()) addSample(filesRoot,name,entries.get(name))
    nodes.set(infoRoot,null)
    for (const [name,text] of info) nodes.set(infoRoot + '/' + name + '.trashinfo',text)
    nodes.set(logRoot,null)
    for (const event of log) {
      nodes.set(logRoot + '/days',null)
      nodes.set(event.path.slice(0,event.path.lastIndexOf('/')), null)
      nodes.set(event.path,event.text)
    }
    return nodes
  }

  return {
    snapshot, log, info, entries, record, active,
    // @big_o {"function":"files.move","id":"move","n":"sample name bytes","work":"encoded bytes","model":"O(n)"}
    move(name) {
      const iso = record('TRASH_MANUAL','/demo/' + name, filesRoot + '/' + name)
      info.set(name,'[Trash Info]\nPath=/demo/' + encodeURIComponent(name) + '\nDeletionDate=' + iso)
    },
    // @big_o {"function":"files.restore","id":"restore","n":"stored events","work":"manual records","model":"O(n)"}
    restore(offset) {
      const event = log.filter(row => row.action === 'TRASH_MANUAL')[offset - 1]
      if (!event) return 'rm-safe: Error: No TRASH_MANUAL entry found to undo'
      const name = event.source.slice('/demo/'.length)
      if (!info.delete(name)) return 'rm-safe: Error: Trash path not found: ' + event.target
      record('TRASH_RESTORE',event.target,event.source)
      return 'Path ' + event.target + ' restored to ' + event.source + ' successfully.'
    }
  }
}

// @big_o {"function":"files.listDemo","id":"list","n":"snapshot nodes","work":"path visits","model":"O(n)","basis":"fixed depth and path length"}
export function listDemo(nodes, path, recursive) {
  const data = nodes.get(path)
  if (data === undefined) return 'No such file or directory in the demo. Type help.'
  if (data !== null) return path.split('/').pop()
  const lines = recursive ? [path + '/'] : []
  for (const [key,value] of nodes) {
    if (!key.startsWith(path + '/')) continue
    const parts = key.slice(path.length + 1).split('/')
    if (!recursive && parts.length > 1) continue
    lines.push('  '.repeat(parts.length - 1) + parts.at(-1) + (value === null ? '/' : ''))
  }
  return lines.join('\n')
}
