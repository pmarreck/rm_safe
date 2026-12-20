import {sampleFiles, resolveDemo, listDemo, trashRoot} from './files.mjs'
import {words, parseOptions, demoError} from './options.mjs'

export const actions = ['rm-safe draft.txt', 'rm-safe --log', 'rm-safe --undo', 'cat draft.txt']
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
rm-safe --test    Check a new simulation
reset             Start over`

// The running demo is untouched even if a self-check fails.
function checkDemo() {
  const test = sampleFiles()
  test.move('draft.txt')
  const checks = [
    test.snapshot().get(trashRoot + '/files/draft.txt') === 'Meet at the lighthouse.',
    test.info.get('draft.txt')?.includes('Path=/demo/draft.txt\n')
  ]
  test.restore(1)
  checks.push(!test.info.size && test.snapshot().has('/demo/draft.txt'))
  return 'Demo checks (move, metadata, undo): ' + checks.filter(Boolean).length + ' passed, ' +
    checks.filter(value => !value).length + ' failed.\nRun ./test in the repo for the native suite.'
}

export function createDemo(cli = {help:guide, about:'rm-safe · interactive demo'}) {
  const fs = sampleFiles()
  let cwd = '/demo'
  let pending = null
  const moves = () => fs.log.filter(row => row.action === 'TRASH_MANUAL')
  const missing = name => "rm-safe: '" + name + "': No such file or directory"

  // @big_o {"function":"demo.moveBatch","id":"batch","n":"operand characters","work":"operand visits","model":"O(n)","basis":"bounded virtual entries and history"}
  function moveBatch(opts, start = 0, answer) {
    const lines = []
    for (let i = start; i < opts.operands.length; i++) {
      const raw = opts.operands[i]
      const source = resolveDemo(raw, cwd)
      const name = source.slice('/demo/'.length)
      if (!fs.entries.has(name) || fs.info.has(name)) {
        if (!opts.f) {
          lines.push(missing(raw))
          fs.record('FAIL_NOEXIST',raw,'N/A')
        }
        continue
      }
      if (typeof fs.entries.get(name) !== 'string' && !opts.r) {
        lines.push("rm-safe: '" + raw + "': Is a directory (use -r)")
        fs.record('FAIL_ISDIR',source,'N/A')
        continue
      }
      if (opts.v && answer === undefined) lines.push('rm-safe: Processing: ' + raw + ' -> ' + source)
      if (opts.i && !opts.f) {
        if (answer === undefined) {
          pending = {opts, index:i, choices:['y','n']}
          lines.push("rm-safe: Remove '" + raw + "'? (y/n)")
          break
        }
        const yes = answer
        answer = undefined
        if (!yes) {
          fs.record('SKIP_INTERACTIVE',source,'N/A')
          lines.push('Kept ' + raw)
          continue
        }
      }
      fs.move(name)
      if (opts.v) lines.push("rm-safe: Moved '" + raw + "' to trash as '" + name + "'")
    }
    return lines.join('\n')
  }

  // @big_o {"function":"demo.answerPrompt","id":"answer","n":"command characters","work":"characters checked","model":"O(n)","basis":"bounded pending batch"}
  function answerPrompt(command) {
    const prompt = pending
    if (command === 'cancel' || command === 'q') {
      pending = null
      return 'Canceled.'
    }
    if (prompt.opts) {
      if (!/^(y|yes|n|no)$/i.test(command)) return 'Answer y or n, or type cancel.'
      pending = null
      return moveBatch(prompt.opts, prompt.index, /^y/i.test(command))
    }
    if (!prompt.choices.includes(command)) return 'Choose a listed number or type cancel.'
    pending = null
    return fs.restore(Number(command))
  }

  // @big_o {"function":"demo.run","id":"command","n":"input characters","work":"token and virtual entry visits","model":"O(n)","basis":"fixed virtual files and at most 8 events"}
  function run(raw) {
    if (raw.length > 256) return demoError
    const command = raw.trim()
    if (pending) return answerPrompt(command)
    if (command === 'help') return guide
    if (command === 'rm-safe --log=1 | cut -f3') return fs.log[0]?.action ?? ''
    const args = words(command)
    if (!args?.length) return demoError
    const program = args.shift()
    if (program === 'pwd' && !args.length) return cwd
    if (['ls','tree','cat','cd'].includes(program)) {
      let recursive = program === 'tree'
      if (program === 'ls' && /^-[alR]+$/.test(args[0])) recursive = args.shift().includes('R')
      if (args.length > 1) return demoError
      const path = resolveDemo(args[0] ?? (program === 'cd' ? '/demo' : '.'),cwd)
      if (!path) return demoError
      const nodes = fs.snapshot()
      if (program === 'cd') {
        if (nodes.get(path) !== null) return 'Not a sample directory.'
        cwd = path
        return ''
      }
      if (program === 'cat') {
        if (!nodes.has(path)) return 'cat: ' + args[0] + ': No such file or directory'
        return nodes.get(path) ?? 'cat: Is a directory'
      }
      return listDemo(nodes,path,recursive)
    }
    if (!['rm-safe','rm-safe.bash','rm'].includes(program)) return demoError
    const opts = parseOptions(args)
    if (opts.error) return 'rm-safe: ' + opts.error
    if (opts.mode === 'h') return cli.help
    if (opts.mode === 'a') return cli.about
    if (opts.mode === 'test') return checkDemo()
    if (opts.log) return fs.log.slice(0,opts.log).map(row => row.text).join('\n')
    if (opts.undo) {
      const items = moves()
      if (!opts.picker || opts.offset !== 1 || !items.length) return fs.restore(opts.offset)
      pending = {choices: items.map((_,i) => String(i + 1))}
      return ['Choose a manual move by number, or type cancel.',
        ...items.map((row,i) => (i + 1) + '  ' + row.source + (fs.active.get(row.source) === row ? '' : ' (restored)'))].join('\n')
    }
    if (!opts.operands.length) return "rm-safe: missing operand\nTry 'rm-safe --help' for more information."
    // Reject the entire line before any change if a target escapes the sample
    // list. Even a path inside Trash is read-only in this simulation.
    for (const operand of opts.operands) {
      const full = resolveDemo(operand,cwd)
      if (!full || !/^\/demo\/[^/]+$/.test(full) || full === trashRoot) return demoError
    }
    return moveBatch(opts)
  }
  return {
    run, snapshot:fs.snapshot,
    get location() { return fs.info.has('draft.txt') ? 'trash' : 'folder' },
    get cwd() { return cwd },
    get choices() { return pending?.choices ?? [] },
    get undoCommand() {
      const index = moves().findIndex(row => fs.active.get(row.source) === row)
      return index <= 0 ? 'rm-safe --undo' : 'rm-safe --undo -' + (index + 1)
    },
    get count() { return fs.info.size },
    get latest() { return fs.log[0] }
  }
}
