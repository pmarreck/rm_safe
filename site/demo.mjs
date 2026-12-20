import {sampleFile} from './files.mjs'

export const actions = ['rm-safe draft.txt', 'rm-safe --log', 'rm-safe --undo', 'cat draft.txt']

// A fixed vocabulary, never a shell. The log view abbreviates paths and omits
// time, user and details. Like the CLI, undo targets the newest manual move.
export function createDemo() {
  const file = sampleFile('draft.txt', 'Meet at the lighthouse.')
  const log = []
  const source = '/demo/' + file.name
  const trash = '/demo/Trash/files/' + file.name
  const missing = file.name + ': No such file or directory'
  return {
    get location() { return file.location },
    // @big_o {"function":"demo.createDemo.run","id":"command","n":"input characters","work":"characters inspected","model":"O(1)","basis":"96 character limit and 8 log rows"}
    run(command) {
      switch (command.length <= 96 && command.trim()) {
        case actions[0]:
          if (file.location === 'trash') return missing
          file.moveTo('trash')
          log.unshift('TRASH_MANUAL  draft.txt -> Trash/')
          log.splice(8)
          return ''
        case actions[1]:
          return log.join('\n')
        case 'rm-safe --log=1':
          return log[0] ?? ''
        case 'rm-safe --log=1 | cut -f3':
          return log[0]?.split(' ')[0] ?? ''
        case actions[2]:
          if (!log.length) return 'rm-safe: Error: No TRASH_MANUAL entry found to undo'
          if (file.location !== 'trash') return 'rm-safe: Error: Trash path not found: ' + trash
          file.moveTo('folder')
          log.unshift('TRASH_RESTORE  Trash/draft.txt -> /demo/')
          log.splice(8)
          return 'Path ' + trash + ' restored to ' + source + ' successfully.'
        case actions[3]:
          return file.location === 'folder' ? file.contents : missing
        case 'ls':
          return file.location === 'folder' ? file.name : ''
        case 'help':
          return [...actions, "ls", "reset"].join('\n')
        default:
          return 'Unknown demo command. Type help for the list.'
      }
    }
  }
}
