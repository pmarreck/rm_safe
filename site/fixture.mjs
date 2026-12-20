// Run only inside the Nix check, where TMPDIR is private and disposable.
// Never interpret README text as executable input.
import {execFileSync} from 'node:child_process'
import {mkdtempSync, readFileSync, writeFileSync, existsSync, realpathSync, symlinkSync, mkdirSync} from 'node:fs'
import assert from 'node:assert/strict'
import {createDemo} from './demo.mjs'

assert.ok(process.env.NIX_BUILD_TOP && process.getuid() !== 0)
const root = realpathSync(mkdtempSync(process.env.NIX_BUILD_TOP + '/demo-'))
const file = root + '/draft.txt'
const trash = root + (process.platform === 'darwin' ? '/.Trash' : '/Trash')
const cli = realpathSync('bin/rm-safe')
const readme = readFileSync('README.md', 'utf8')
const example = readme.split('```console\n')[1].split('\n```')[0]
mkdirSync(root + '/bin')
// Both desktop helpers decline so the real manual backend runs.
for (const helper of ['gio','trash-put']) symlinkSync(execFileSync('bash',['-c','type -P false'],{encoding:'utf8'}).trim(), root + '/bin/' + helper)
const options = {
  cwd:root, encoding:'utf8', env:{
    PATH:root + '/bin:' + process.env.PATH, HOME:root, XDG_DATA_HOME:root,
    RM_SAFE_TEMP_DIRS:root + '/temp', RM_SAFE_RETENTION_DAYS:'0',
    RM_SAFE_MOUNTS_FILE:'/dev/null', RM_SAFE_VOLUMES_DIR:'/dev/null/none'
  }
}
writeFileSync(file,'Meet at the lighthouse.\n',{flag:'wx'})
assert.equal(execFileSync(cli,['draft.txt'],options),'')
assert.equal(existsSync(file),false)
const model = createDemo()
model.run('rm-safe draft.txt')
const payload = trash + '/files/draft.txt'
const metadata = trash + '/info/draft.txt.trashinfo'
assert.equal(readFileSync(payload,'utf8'), model.run('cat Trash/files/draft.txt') + '\n')
const nativeInfo = readFileSync(metadata,'utf8')
const localDate = nativeInfo.match(/\nDeletionDate=(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)\n$/)[1]
assert.equal(nativeInfo.replace(encodeURI(root),'/demo').replace(localDate,'2026-06-15T12:00:00'),
  model.run('cat Trash/info/draft.txt.trashinfo') + '\n')
const action = execFileSync(cli,['--log=1'],options).split('\t')[2]
assert.equal(action,'TRASH_MANUAL')
const restore = execFileSync('bash',['-c','exec "$1" --undo 2>&1','fixture',cli],options)
  .replace(trash, '/demo/Trash').replace(root, '/demo')
const contents = readFileSync(file,'utf8')
assert.ok(!existsSync(payload) && !existsSync(metadata))
model.run('rm-safe --undo')
const actions = text => text.trimEnd().split('\n').map(line => line.split('\t')[2])
assert.deepEqual(actions(execFileSync(cli,['--log=2'],options)), actions(model.run('rm-safe --log=2')))
assert.equal(example, [
  '$ rm-safe draft.txt', '$ rm-safe --log=1 | cut -f3', action,
  '$ rm-safe --undo', restore.trimEnd(), '$ cat draft.txt', contents.trimEnd()
].join('\n'))
console.log('Verified README output against native rm-safe with normalized fixture paths')
