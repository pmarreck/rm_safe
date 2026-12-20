import {trashRoot} from './files.mjs'

const directories = {
  files: 'The actual files go here. A directory keeps its name and contents together.',
  info: 'One .trashinfo file per top-level item records its original path and deletion time.',
  'rm-safe-log': 'rm-safe keeps a separate log for undo. Each fragment records one action.',
}
const fieldNames = ['Time (UTC)', 'User', 'Action', 'Source', 'Destination', 'Details']

export function inspector(container) {
  const tree = container.querySelector('#entries')
  const title = container.querySelector('#path')
  const content = container.querySelector('#bytes')
  const description = container.querySelector('#description')
  const fields = container.querySelector('#fields')
  const count = container.querySelector('#count')
  let selected = trashRoot + '/info'
  let previous

  // @big_o {"function":"inspector.update","id":"tree","n":"virtual files and directories","work":"rows rendered","model":"O(n)","basis":"fixed path depth and history cap"}
  return function update(model, choice) {
    const nodes = model.snapshot()
    const event = model.latest
    if (choice) selected = choice
    else if (event !== previous) {
      if (event?.action === 'TRASH_MANUAL')
        selected = trashRoot + '/info/' + event.target.split('/').pop() + '.trashinfo'
      else selected = event?.path ?? trashRoot + '/info'
    }
    previous = event
    if (!nodes.has(selected)) selected = trashRoot + '/info'
    count.textContent = model.count + (model.count === 1 ? ' item' : ' items')
    const rows = []
    for (const [key,data] of nodes) {
      if (!key.startsWith(trashRoot + '/')) continue
      const relative = key.slice(trashRoot.length + 1)
      const parts = relative.split('/')
      const button = document.createElement('button')
      button.type = 'button'
      button.className = data === null ? 'directory' : 'file'
      button.textContent = parts.at(-1) + (data === null ? '/' : '')
      if (relative.startsWith('rm-safe-log/') && data !== null) {
        const [stamp,,action] = data.split('\t')
        button.textContent = stamp.slice(11,19) + ' ' + action
      }
      button.title = key
      button.setAttribute('aria-pressed', key === selected)
      button.style.paddingLeft = (10 + 15 * (parts.length - 1)) + 'px'
      button.dataset.path = key
      button.onclick = () => {
        update(model,key)
        tree.querySelector('[aria-pressed=true]').focus({preventScroll:true})
      }
      rows.push(button)
    }
    tree.replaceChildren(...rows)
    const active = tree.querySelector('[aria-pressed=true]')
    tree.scrollTop = Math.max(0, active.offsetTop - tree.clientHeight / 2)
    const data = nodes.get(selected)
    const relative = selected.slice(trashRoot.length + 1)
    const group = relative.split('/')[0]
    const logged = group === 'rm-safe-log'
    title.textContent = relative + (data === null ? '/' : '')
    fields.replaceChildren()
    if (data === null) {
      description.textContent = directories[group]
      const children = [...nodes.keys()].filter(key => key.startsWith(selected + '/') &&
        !key.slice(selected.length + 1).includes('/'))
      content.textContent = children.length ? children.map(key => key.split('/').pop() +
        (nodes.get(key) === null ? '/' : '')).join('\n') : '(empty)'
    } else {
      content.textContent = data
      description.textContent = logged ? 'One tab-separated rm-safe record. The fields are decoded below.' :
        group === 'info' ? 'XDG metadata. Path uses URL escaping. DeletionDate uses local time, set to UTC in this demo.' :
        'Original file contents. Undo moves this file back and removes its matching .trashinfo record.'
      if (logged) {
        const values = data.split('\t')
        fieldNames.forEach((label,i) => {
          const dt = document.createElement('dt')
          const dd = document.createElement('dd')
          dt.textContent = label
          dd.textContent = values[i] || '(empty)'
          fields.append(dt,dd)
        })
      }
    }
  }
}
