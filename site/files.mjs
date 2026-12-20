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

// Browser filesystem adapter for the Lua CLI. The native CLI decides what
// to write, which entry to restore and whether an operation succeeds.
export function volume() {
  const nodes = new Map([
    ['/demo',null], ['/demo/draft.txt','Meet at the lighthouse.'],
    ['/demo/field notes.txt','High tide at noon.'],
    ['/demo/notes',null], ['/demo/notes/todo.txt','Photograph the lighthouse.'],
    [trashRoot,null], [filesRoot,null], [infoRoot,null], [logRoot,null]
  ])
  const events = [], active = new Map()
  let serial = 0
  const clock = () => Date.UTC(2026,5,15,12,0,serial)
  return {
    nodes, events, active, cwd:'/demo',
    get length() { return events.length },
    line: n => events[n].text,
    exists: path => nodes.has(path),
    directory: path => nodes.get(path) === null,
    date: () => new Date(clock()).toISOString().slice(0,19),
    fragment(source) {
      const day = logRoot + '/days/' + this.date().slice(0,10)
      nodes.set(logRoot + '/days',null)
      nodes.set(day,null)
      return day + '/' + clock() + '000000-0001-42-' + source.replaceAll('/', '⁄').slice(0,160)
    },
    remove: path => nodes.delete(path),
    rename(from,to) {
      if (nodes.has(to)) return 'exists'
      if (!nodes.has(from)) return 'missing'
      for (const [key,value] of [...nodes]) {
        if (key !== from && !key.startsWith(from + '/')) continue
        nodes.set(to + key.slice(from.length),value)
        nodes.delete(key)
      }
      return 'ok'
    },
    create(path,bytes,logged) {
      if (nodes.has(path)) return false
      const text = bytes.replace(/\n$/,'')
      nodes.set(path,text)
      if (!logged) return true
      serial++
      const [,,action,source,target] = text.split('\t')
      const event = {action,source,target,path,text}
      events.unshift(event)
      if (action === 'TRASH_MANUAL') active.set(target,event)
      if (action === 'TRASH_RESTORE') active.delete(source)
      // Keep every move needed for undo, even across many failed commands.
      if (events.length > 8) {
        const index = events.findLastIndex(row => active.get(row.target) !== row)
        nodes.delete(events.splice(index,1)[0].path)
      }
      return true
    },
    snapshot() {
      // Parent-first directory order. Newest log fragments first.
      const ordered = [...nodes].sort(([a],[b]) => {
        const sameDay = a.startsWith(logRoot + '/days/') && a.slice(0,a.lastIndexOf('/')) === b.slice(0,b.lastIndexOf('/'))
        return (a < b ? -1 : 1) * (sameDay ? -1 : 1)
      })
      return new Map(ordered)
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
