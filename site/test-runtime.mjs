import assert from "node:assert/strict"
import {readFileSync} from 'node:fs'
import vm from 'node:vm'
import {luaProgram} from './bundle.mjs'

// Load the exact embedded Lua runtime from the built page, without any DOM.
const page = readFileSync(process.argv[2] + '/README.html','utf8')
const match = page.match(/<script id="lua-runtime">([^]*?)<\/script>/)
const context = {TextEncoder,TextDecoder,Uint8Array,console}
vm.runInNewContext(match[1],context)
const source = JSON.parse(page.match(/const luaSource = (.*)\n/)[1])
assert.equal(source,luaProgram())
globalThis.loadRmSafe = () => context.fengari.load(source,"@rm-safe")()
