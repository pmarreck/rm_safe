import {volume, resolveDemo, listDemo, trashRoot} from './files.mjs'
import {words, demoError} from './options.mjs'

const guide = `Demo commands
rm-safe --help    Full CLI reference
ls                List sample files
rm-safe -iv draft.txt
rm-safe -r notes
rm-safe "field notes.txt"
tree Trash
cat Trash/info/draft.txt.trashinfo
rm-safe --log=2
rm-safe --undo -2
rm-safe --undo-picker
rm-safe --test    Check a fresh workspace
reset             Start over`

// This adapter provides argv, a private volume, a clock and tty I/O. The
// native parser and command loop run inside Lua, including the picker.
export function createDemo(load = globalThis.loadRmSafe) {
  const fs = volume()
  let execute = load(), output = '', code = 0, choices = [], added = 0
  fs.write = text => { output += text }
  fs.choice = value => choices.push(value)
  fs.checks = () => {
    const other = createDemo(load)
    other.run('rm-safe draft.txt')
    const checks = [
      other.run('cat Trash/files/draft.txt') === 'Meet at the lighthouse.',
      other.run('cat Trash/info/draft.txt.trashinfo').includes('Path=/demo/draft.txt\n')
    ]
    other.run('rm-safe --undo')
    checks.push(!other.count && other.location === 'folder')
    fs.write('Browser checks (move, metadata, undo): ' + checks.filter(Boolean).length +
      ' passed. Run ./test in the repo for the native suite.')
    return checks.every(Boolean)
  }

  function fail(message) { code = 1; return message }
  function invoke(args) {
    choices = []
    output = ''
    code = execute.call(fs,args)
    return output.replace(/\n$/,'')
  }

  function run(raw) {
    if (raw.length > 256) return fail(demoError)
    const command = raw.trim()
    if (choices.length) {
      if (['q','cancel'].includes(command)) {
        execute = load()
        choices = []
        code = 130
        return 'Canceled.'
      }
      const selected = /^(yes|no)$/i.test(command) ? command[0].toLowerCase() : command.toLowerCase()
      return choices.includes(selected) ? invoke(selected) : 'Choose a listed answer or type cancel.'
    }
    code = 0
    if (command === 'help') return guide
    if (command === 'rm-safe --log=1 | cut -f3') return invoke(['--log=1']).split('\t')[2] ?? ''
    const args = words(command)
    if (!args?.length) return fail(demoError)
    const program = args.shift()
    if (program === 'pwd' && !args.length) return fs.cwd
    if (['ls','tree','cat','cd'].includes(program)) {
      let recursive = program === 'tree'
      if (program === 'ls' && /^-[alR]+$/.test(args[0])) recursive = args.shift().includes('R')
      if (args.length > 1) return fail(demoError)
      const path = resolveDemo(args[0] ?? (program === 'cd' ? '/demo' : '.'),fs.cwd)
      if (!path) return fail(demoError)
      const nodes = fs.snapshot()
      if (!nodes.has(path)) return fail(program + ': ' + args[0] + ': No such file or directory')
      if (program === 'cd') {
        if (nodes.get(path) !== null) return fail('Not a sample directory.')
        fs.cwd = path
        return ''
      }
      if (program === 'cat') return nodes.get(path) ?? fail('cat: Is a directory')
      return listDemo(nodes,path,recursive)
    }
    if (!['rm-safe','rm-safe.bash','rm'].includes(program)) return fail(demoError)
    // This volume only supports top-level operands. Trash is read-only.
    for (const arg of args) {
      if (arg.startsWith('-') && !arg.includes('/')) continue
      const full = resolveDemo(arg,fs.cwd)
      if (!full || !/^\/demo\/[^/]+$/.test(full) || full === trashRoot) return fail(demoError)
    }
    return invoke(args)
  }

  return {
    run, snapshot:fs.snapshot,
    add(name,contents) {
      if (choices.length || !name || name.length > 64 || name.trim() !== name ||
          /[\\/"'|;&<>$\x00-\x1f\x60\x7f]/.test(name) || ['.','..','Trash','draft.txt','notes','field notes.txt'].includes(name) ||
          contents.length > 4096 || added >= 5 || fs.nodes.has('/demo/' + name))
        return fail('Use a new name or reset the workspace. You can add up to five files.')
      code = 0
      added++
      fs.nodes.set('/demo/' + name,contents)
      return 'Added /demo/' + name
    },
    get location() { return fs.nodes.has('/demo/draft.txt') ? 'folder' : 'trash' },
    get cwd() { return fs.cwd },
    get choices() { return choices },
    get code() { return code },
    get undoCommand() {
      const moves = fs.events.filter(row => row.action === 'TRASH_MANUAL')
      const index = moves.findIndex(row => fs.active.get(row.target) === row)
      return index <= 0 ? 'rm-safe --undo' : 'rm-safe --undo -' + (index + 1)
    },
    get count() { return fs.active.size },
    get latest() { return fs.events[0] }
  }
}
