import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as pause } from 'node:timers/promises'
import activate from './main.mjs'

const page = { id: '89541311-0ebb-4a66-a04f-ddcf9dc53604', name: 'Study' }

test('one binding cannot switch a renamed or superseded workspace', async () => {
  const handlers = {}
  let current = { workspaceId: 'a' }
  const switches = []
  const register = (key, fn) => { handlers[key] = fn }
  activate({
    host: { call: async () => current },
    storage: new Map(),
    panels: { handle: register, post() {} },
    commands: { register },
    events: { on: register }
  }, { delay: 0, request: async args => {
    if (args[0] === 'list') return [page]
    switches.push(args)
    return { message: 'ok' }
  } })
  const visit = (id, displayName) => {
    current = { workspaceId: id, displayName }
    handlers['workspace.changed']({ context: current })
  }
  await handlers['deskleaf.link']({ id: 'a', scene: page.id })
  visit('a', 'Study')
  visit('a', 'Renamed')
  await pause(5)
  visit('b')
  await assert.rejects(handlers['deskleaf.link']({ id: 'a', scene: '' }))
  await assert.rejects(handlers['deskleaf.link']({ id: 'b', scene: '--help' }))
  visit('a')
  visit('b')
  await pause(5)
  assert.deepEqual(switches, [])
  visit('a')
  await pause(5)
  assert.deepEqual(switches, [['switch', page.id, '--from-orca']])
  await handlers['deskleaf.link']({ id: 'a', scene: '' })
  await assert.rejects(handlers.restore())
  assert.equal(switches.length, 1)
})
