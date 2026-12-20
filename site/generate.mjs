import {luaProgram, runtime} from "./bundle.mjs"
import {readFileSync, writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const [out, ghostty, revision, count] = process.argv.slice(2)
// @big_o {"function":"generate.read","id":"load","n":"bytes","work":"bytes read","model":"O(n)"}
const read = path => readFileSync(path, 'utf8')
// @big_o {"function":"generate.escape","id":"escape","n":"characters","work":"characters escaped","model":"O(n)"}
const escape = s => s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
// @big_o {"function":"generate.json","id":"serialize","n":"metadata characters","work":"characters","model":"O(n)"}
const json = value => JSON.stringify(value).replaceAll('<', '\\u003c')
const md = read('README.md')
const lead = md.split('<!-- lead -->\n')[1].split('\n\n')[0]
const example = md.split('```console\n')[1].split('\n```')[0]
const warning = md.split('<!-- limits -->\n')[1].split('\n\n')[0]
const version = revision && count ? 'r' + count + '-' + revision.slice(0,6) : 'Local preview'
const meta = {schema:1, kind:'guide', title:'rm-safe', language:'en', revision:revision || null,
              version, sources:['README.md'], demo:'Lua CLI on an in-memory volume'}
const scene = read("site/scene.svg")
const [title, intro] = lead.split(" on macOS and Linux. ")
assert.ok(title.endsWith("undo") && intro)
const cli = {
  help:read('help.txt').replaceAll('/demo/.Trash','/demo/Trash').trimEnd(),
  about:read('about.txt').trimEnd()
}
assert.ok(cli.help.includes('Trash location: /demo/Trash'))
const pieces = {
  CLI:json(cli),
  WARNING:escape(md.split('**Permanent deletion.** ')[1].split('\n')[0]).replace(/`([^`]+)`/g, '<code>$1</code>'),
  TITLE:escape(title).replace('`rm`','<span>rm</span>').replace(/undo$/, '<em>undo.</em>'),
  LEAD:escape(intro).replace(/`([^`]+)`/g, '<code>$1</code>'),
  LIMITS:escape(warning).replace(/`([^`]+)`/g, '<code>$1</code>'),
  CONSOLE:escape(example), META:json(meta), VERSION:version,
  CSS:read('site/style.css'), SCENE:scene, ELM:read('elm.js'), LUA:runtime('lua/package'), SOURCE:json(luaProgram()),
  GHOSTTY:read(ghostty + '/dist/ghostty-web.umd.cjs'),
  APP:['files','options','demo','terminal','app'].map(name => read('site/' + name + '.mjs')
    .replace(/^import .*$/gm, '').replace(/^export /gm,'')).join('\n'),
  LICENSE:escape([read('LICENSE'),read('lua/package/LICENSE'),read(ghostty + '/LICENSE'), read('site/Ghostty-LICENSE')].join('\n'))
}
for (const script of [pieces.APP,pieces.GHOSTTY,pieces.ELM,pieces.LUA]) assert.doesNotMatch(script, /<\/script/i)
const used = new Set()
const html = read('site/page.html').replace(/@@([A-Z]+)@@/g, (_,key) => {
  assert.ok(Object.hasOwn(pieces,key),key)
  used.add(key)
  return pieces[key]
})
assert.equal(used.size, Object.keys(pieces).length)
for (const name of ['README.html','index.html']) writeFileSync(out + '/' + name, html)
writeFileSync('preview.svg', read('site/preview.svg').replace('@@SCENE@@',
  scene.replace(/^<svg[^>]*>/,'').replace('</svg>','')))
