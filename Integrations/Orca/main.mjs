import { execFile } from 'node:child_process'
import { createHash } from 'node:crypto'
import { constants } from 'node:fs'
import { access } from 'node:fs/promises'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { promisify } from 'node:util'

const run = promisify(execFile)
const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i
const key = id => 'scene.' + createHash('sha256').update(id).digest('hex')
const changed = 'Workspace changed. Refresh and try again. / 工作区已更改，请刷新后重试。'
const unlinked = 'No linked scene. / 这个工作区还没有关联场景。'

async function installedTool() {
  if (process.platform === 'darwin') {
    for (const directory of [join(homedir(), 'Applications'), '/Applications']) {
      const tool = join(directory, 'DeskLeaf.app', 'Contents', 'Helpers', 'deskleafctl')
      if (await access(tool, constants.X_OK).then(() => true, () => false)) return tool
    }
  }
  throw new Error('Install DeskLeaf.app in Applications. / 请将 DeskLeaf.app 放入 Mac 的应用程序目录。')
}

export async function invoke(args, executable, env = process.env) {
  const tool = executable ?? await installedTool()
  try {
    const { stdout } = await run(tool, args, { timeout: 45000, maxBuffer: 512 * 1024, env })
    return JSON.parse(stdout)
  } catch (error) {
    let message
    try { message = JSON.parse(error.stdout).message } catch {}
    throw new Error(message || 'Open DeskLeaf and check its menu. / 请打开一页并检查菜单栏提示。')
  }
}

export default function activate(orca, { request = invoke, delay = 240 } = {}) {
  let last
  let serial = 0
  let timer
  let queue = Promise.resolve()
  let failure
  const context = () => orca.host.call('workspace.readContext')
  const bound = async id => {
    const value = id && await orca.storage.get(key(id))
    return typeof value === 'string' && uuid.test(value) ? value : ''
  }
  const guard = async id => {
    if (!id || (await context())?.workspaceId !== id) throw new Error(changed)
  }
  const enqueue = job => {
    const task = queue.then(job)
    queue = task.catch(() => {})
    return task
  }
  const cancel = () => {
    clearTimeout(timer)
    failure = undefined
    return ++serial
  }
  const restore = async (id, revision, manual) => {
    const scene = await bound(id)
    if (revision !== serial) return
    if (!scene) {
      if (manual) throw new Error(unlinked)
      return
    }
    await guard(id)
    if (revision !== serial) return
    const reply = await request(['switch', scene, '--from-orca'])
    if (revision === serial) {
      failure = undefined
      orca.panels.post('deskleaf.changed', {})
    }
    return reply.message
  }

  orca.events.on('workspace.changed', ({ context }) => {
    const id = context?.workspaceId ?? null
    const initial = last === undefined
    if (last === id) return
    last = id
    const revision = cancel()
    // Orca sends the current workspace on subscription, then signals terminal renames too.
    if (initial || !id) return
    timer = setTimeout(() => {
      void enqueue(() => restore(id, revision, false)).catch(error => {
        if (revision !== serial) return
        failure = { id, message: error.message }
        orca.panels.post('deskleaf.changed', {})
      })
    }, delay)
  })

  orca.panels.handle('deskleaf.read', async () => {
    const current = await context()
    const id = current?.workspaceId ?? ''
    const scene = await bound(id)
    const info = { id, name: current?.displayName || '', scene, error: failure?.id === id ? failure.message : '' }
    if (!id) return { ...info, pages: [] }
    try {
      const pages = await request(['list'])
      return { ...info, pages }
    } catch (error) {
      return { ...info, error: error.message, pages: [] }
    }
  })

  orca.panels.handle('deskleaf.link', ({ id, scene }) => enqueue(async () => {
    await guard(id)
    if (scene !== '') {
      if (typeof scene !== 'string' || !uuid.test(scene) ||
          !(await request(['list'])).some(page => page.id === scene)) {
        throw new Error('Scene unavailable. / 请重新选择场景。')
      }
      await guard(id)
    }
    cancel()
    await orca.storage.set(key(id), scene)
    orca.panels.post('deskleaf.changed', {})
    return { scene }
  }))

  async function now(id) {
    await guard(id)
    const revision = cancel()
    return enqueue(() => restore(id, revision, true))
  }
  orca.panels.handle('deskleaf.restore', ({ id }) => now(id))
  orca.commands.register('restore', async () => now((await context())?.workspaceId))
}
