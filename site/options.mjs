// Parse only the demo's literal words and quotes. No shell evaluation, glob
// expansion, command substitution, redirection or environment access.
export const demoError = 'Unknown demo command. Type help for the list.'
// @big_o {"function":"options.words","id":"words","n":"input characters","work":"character visits","model":"O(n)"}
export function words(line) {
  if (line.length > 256 || /[\x00-\x1f\x7f;|`&<>]/.test(line)) return null
  const args = []
  let word = '', quote = '', escape = false
  for (const c of line) {
    if (escape) { word += c; escape = false }
    else if (c === '\\' && quote !== "'") escape = true
    else if (quote) { if (c === quote) quote = ''; else word += c }
    else if (c === '"' || c === "'") quote = c
    else if (c === ' ') { if (word) args.push(word); word = '' }
    else word += c
  }
  if (quote || escape) return null
  if (word) args.push(word)
  return args
}

const flags = new Map([
  ['--force','f'], ['--interactive','i'], ['--recursive','r'], ['--verbose','v'],
  ['--about','a'], ['--help','h'], ['--test','test'],
  ['--preserve-root','root'], ['--preserve-root=all','root'], ['--one-file-system','mount']
])

// @big_o {"function":"options.parseOptions","id":"options","n":"input characters","work":"tokens and flags inspected","model":"O(n)"}
export function parseOptions(args) {
  const opts = {operands:[], offset:1}
  if (/^--log(?:=|$)/.test(args[0])) {
    if (args.length !== 1) return {error:'--log does not accept operands'}
    if (args[0] === '--log') return {log:Infinity}
    if (!/^--log=[1-9]\d*$/.test(args[0])) return {error:'--log=N needs a positive whole number'}
    return {log:Number(args[0].slice(6))}
  }
  let i = 0
  while (i < args.length) {
    const arg = args[i]
    if (arg === '--') { i++; break }
    if (!arg.startsWith('-') || arg === '-') break
    i++
    if (/^--undo(?:-picker)?(?:=|$)/.test(arg)) {
      if (opts.undo) return {error:'--undo and --undo-picker are mutually exclusive'}
      opts.undo = true
      opts.picker = arg.startsWith('--undo-picker')
      const offset = arg.includes('=') ? arg.slice(arg.indexOf('=') + 1) :
        (/^-\d+$/.test(args[i]) ? args[i++] : '')
      if (offset && (!/^-\d+$/.test(offset) || Number(offset) >= 0))
        return {error:'Invalid undo offset: ' + offset}
      if (offset) opts.offset = -Number(offset)
      continue
    }
    if (arg === '--no-preserve-root') return {error:"--no-preserve-root is not supported: '/' is never removed"}
    const options = arg.startsWith('--') ? [flags.get(arg)] : arg.slice(1)
    for (const flag of options) {
      if (!flag || !['f','i','r','R','v','a','h','test','root','mount'].includes(flag))
        return {error:'Invalid option: ' + (flag ? '-' + flag : arg)}
      if (['a','h','test'].includes(flag)) return {mode:flag}
      opts[flag === 'R' ? 'r' : flag] = true
    }
  }
  opts.operands = args.slice(i)
  if (opts.undo && opts.operands.length) return {error:'Error: undo options do not accept file operands'}
  return opts
}
