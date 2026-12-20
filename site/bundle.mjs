import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

// Select whole top-level declarations from the standalone CLI. Fail the
// build on missing/ambiguous boundaries. No input becomes source code.
export function luaProgram() {
  const src = readFileSync('bin/rm-safe','utf8')
  function unique(pattern) {
    const matches = [...src.matchAll(pattern)]
    assert.equal(matches.length,1,String(pattern))
    return matches[0][0]
  }
  const functions = names => names.split(' ').map(name =>
    unique(new RegExp('^local function ' + name + '\\([^]*?^end$', 'gm'))).join('\n')
  const constants = ['SCRIPT_VERSION','PICKER_DELIM','MAX_NAME_ATTEMPTS','TRASHINFO_MODE','FRAGMENT_MODE']
    .map(name => unique(new RegExp('^local ' + name + ' = .*$', 'gm'))).join('\n')
  const declarations = {
    COMMON: constants + '\n' + functions('trim basename dirname path_join normalize_absolute resolve_path parse_log_line url_encode_path'),
    CLI: [
      unique(/^local opts = \{[^]*?^\}$/gm),
      functions('verbose timestamp_utc init log_action reverse_log_lines manual_trash_action parse_undo_offset get_trash_manual_entry'),
      functions('restore_trash_entry undo_with_offset undo_picker trash_candidate_name reserve_trashinfo place_in_trash trash_item show_help'),
      unique(/^local args = \{\}[^]*?^if #operands == 0 then[^]*?^end$/gm),
      unique(/^init\(\)\nmaybe_start_retention\(\)[^]*?^exit_with\(exit_code\)$/gm)
    ].join('\n')
  }
  let program = readFileSync('site/workspace.lua','utf8')
  for (const [key,value] of Object.entries(declarations)) {
    const marker = '-- @' + key
    assert.equal(program.split(marker).length,2)
    program = program.replace(marker, () => value)
  }
  return program
}

// Avoid activating the library's script-tag observer.
export function runtime(dir) {
  const lib = readFileSync(dir + '/dist/fengari-web.js','utf8')
  return '(function(window,document,exports,module,define){\n' + lib + '\nreturn window.fengari\n})({})'
}
