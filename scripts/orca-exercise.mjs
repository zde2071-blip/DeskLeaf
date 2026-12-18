import assert from 'node:assert/strict'
import activate, { invoke } from '../Integrations/Orca/main.mjs'

assert.ok(process.env.DESKLEAF_TEST_HOME && process.env.ORCA_BACKGROUND_LAUNCH === '1')
const request = args => invoke(args, process.argv[2])
const handlers = new Map()
const register = handlers.set.bind(handlers)
let current = { workspaceId: 'folder-1', displayName: 'Study' }
let done
const switched = new Promise(resolve => { done = resolve })
activate({
  storage: new Map(),
  host: { call: async () => current },
  commands: { register },
  panels: { handle: register, post() {} },
  events: { on: register }
}, { request: async args => {
  const result = await request(args)
  if (args[0] === 'switch') {
    assert.equal(args[2], '--from-orca')
    done(result)
  }
  return result
} })
const read = handlers.get('deskleaf.read')
const visit = handlers.get('workspace.changed')
visit({ context: current })
const { pages } = await read()
const scene = pages.find(page => page.name === 'Study').id
await handlers.get('deskleaf.link')({ id: current.workspaceId, scene })
assert.equal((await read()).scene, scene)
current = { workspaceId: 'elsewhere' }
visit({ context: current })
assert.equal((await read()).scene, '')
current = { workspaceId: 'folder-1' }
visit({ context: current })
assert.equal((await switched).ok, true)
assert.equal((await request(['current']))[0].id, scene)
console.log('Orca worker → deskleafctl → isolated desktop passed')
