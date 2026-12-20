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
