import "./test-runtime.mjs"
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import './modes.mjs'
import {createDemo} from './demo.mjs'

const demo = createDemo()
assert.equal(demo.location, 'folder')
assert.equal(demo.run('cat draft.txt'), 'Meet at the lighthouse.')
assert.match(demo.run('rm-safe --undo'), /No TRASH_MANUAL/)
for (const cmd of ['rm -rf /', 'rm-safe ../draft.txt', 'rm-safe draft.txt; echo foo',
                   'rm-safe draft.txt\nrm-safe --undo', 'cat /etc/passwd', 'a'.repeat(1024)]) {
  assert.match(demo.run(cmd), /help/)
  assert.equal(demo.location, 'folder')
}
assert.equal(demo.run('rm-safe draft.txt'), '')
assert.equal(demo.location, 'trash')
assert.match(demo.run('cat draft.txt'), /No such file/)

assert.equal(demo.run('rm-safe --log=1 | cut -f3'), 'TRASH_MANUAL')
assert.match(demo.run('rm-safe --log'), /TRASH_MANUAL.*draft.txt/)
assert.match(demo.run('rm-safe --undo'), /restored to \/demo\/draft.txt successfully/)
assert.equal(demo.location, 'folder')
assert.equal(demo.run('cat draft.txt'), 'Meet at the lighthouse.')
assert.equal(demo.run('rm-safe --log=1 | cut -f3'), 'TRASH_RESTORE')
assert.deepEqual(demo.run('rm-safe --log').split('\n').map(line => line.split('\t')[2]), ['TRASH_RESTORE','TRASH_MANUAL'])
assert.match(demo.run('rm-safe --undo'), /Trash path not found/)
assert.equal(createDemo().run('rm-safe --log'), '')
const duplicate = createDemo()
duplicate.run('rm-safe draft.txt')
assert.match(duplicate.run('rm-safe draft.txt'), /No such file/)
assert.equal(duplicate.run('rm-safe --log=1 | cut -f3'), 'FAIL_NOEXIST')
for (let i = 0; i < 100; i++) {
  demo.run('rm-safe draft.txt')
  demo.run('rm-safe --undo')
}
assert.ok(demo.run('rm-safe --log').split('\n').length <= 8)

const page = readFileSync(process.argv[2] + '/README.html', 'utf8')
assert.equal(readFileSync(process.argv[2] + '/index.html','utf8'),page)
const footer = page.match(/<footer>([^]*?)<\/footer>/)[1]
assert.ok(footer.includes('<a href="https://usgraphics.com/products/berkeley-mono">Berkeley Mono</a> by U.S. Graphics Company'))
assert.doesNotMatch(page.match(/<style>([^]*?)<\/style>/)[1],/@font-face/i)
const example = readFileSync('README.md','utf8').split('```console\n')[1].split('\n```')[0]
assert.ok(page.includes(example))
const cli = JSON.parse(page.match(/const cliText = (.*)\n/)[1])
const cliDemo = createDemo()
assert.equal(cliDemo.run("rm-safe --help"),cli.help)
assert.equal(cliDemo.run("rm-safe --about"),cli.about)
assert.match(cliDemo.run('rm-safe --help'), /Usage:[^]*--undo-picker[^]*Trash location: \/demo\/Trash/)
assert.match(cliDemo.run('rm-safe --about'), /^rm-safe: A safer/)
assert.ok(page.includes('id="mount"'))
assert.match(page, /Elm\.Main\.init\(/)
assert.ok(page.includes('"entries"')) // Elm renders the tree. browser.mjs exercises its controls.
const replay = createDemo()
const blocks = example.split(/^\$ /m).slice(1)
assert.equal(blocks.length, 4)
for (const block of blocks) {
  const [command, ...lines] = block.trimEnd().split('\n')
  assert.equal(replay.run(command), lines.join('\n'))
}
assert.equal(replay.location, 'folder')
assert.ok(!page.includes('@@LEAD@@'))
assert.match(page, /Copyright \(c\) 2025 Coder/)
assert.match(page, /Mitchell Hashimoto, Ghostty contributors/)
console.log('Verified manual Trash demo, reset, bounded history and README replay')
