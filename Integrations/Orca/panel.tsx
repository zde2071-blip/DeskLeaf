import { atom, Button, env, Heading, on, plugin, read, Row, Select, set, Stack, Text, type PanelContext } from 'orca'

type Page = { id: string; name: string; group: string; current: boolean }
type State = { id: string; name: string; scene: string; pages: Page[]; error: string }
const view = atom<State | null>(null)
const busy = atom(false)
const warning = atom('')
const t = (zh: string, en: string) => env.locale.toLowerCase().startsWith('zh') ? zh : en
let generation = 0

async function refresh() {
  const revision = ++generation
  try {
    const result = await plugin.request('deskleaf.read') as State
    if (revision !== generation) return
    set(view, result)
    set(warning, result.error)
  } catch (error) {
    if (revision === generation) set(warning, (error as Error).message)
  }
}

export function setup(ctx: PanelContext) {
  let last = ''
  ctx.subscriptions.push(on('workspace.changed', ({ context }) => {
    const id = context?.workspaceId ?? ''
    if (last === id) return
    last = id
    set(view, null)
    void refresh()
  }))
  ctx.subscriptions.push(plugin.on('deskleaf.changed', () => void refresh()))
  void refresh()
}

async function perform(method: string, id: string, scene?: string) {
  if (read(busy)) return
  set(busy, true)
  try {
    await plugin.request(method, scene === undefined ? { id } : { id, scene }, { timeoutMs: 50000 })
    await refresh()
  } catch (error) {
    set(warning, (error as Error).message)
  } finally {
    set(busy, false)
  }
}

export default function Panel() {
  const state = read(view)
  const problem = read(warning)
  const waiting = read(busy)
  const linked = state?.pages.find(p => p.id === state.scene)
  const options = [{ value: 'none', label: t('不自动切换', 'Automatic switching off') }]
  if (state?.scene && !linked) options.push({ value: state.scene, label: t('关联场景不可用', 'Linked scene unavailable') })
  for (const page of state?.pages ?? []) {
    options.push({ value: page.id, label: (page.group ? page.group + ' / ' : '') + page.name })
  }

  return (
    <Stack gap="md">
      <Row justify="between">
        <Heading>{state?.name || (state ? t('请选择工作区', 'Select a workspace') : 'DeskLeaf')}</Heading>
        <Button size="sm" variant="ghost" icon="refresh" disabled={waiting} onPress={refresh}>{t('刷新', 'Refresh')}</Button>
      </Row>
      {state?.id ? <Stack gap="sm">
        <Select label={t('进入这个工作区时', 'When entering this workspace')}
          value={state.scene || 'none'} options={options} disabled={waiting}
          onChange={value => perform('deskleaf.link', state.id, value === 'none' ? '' : value)} />
        {linked ? <Button disabled={waiting} onPress={() => perform('deskleaf.restore', state.id)}>
          {t('立即切换到', 'Switch to ') + '「' + linked.name + '」'}
        </Button> : null}
        <Text muted size="sm">{state.pages.length ?
          t('选择后自动保存。切换时保留 Orca 窗口。', 'Saved automatically. Orca stays visible when switching.') :
          t('在一页的菜单栏中创建场景，再点刷新。', 'Create a scene in the DeskLeaf menu, then refresh.')}</Text>
      </Stack> : null}
      {problem ? <Text tone="warning">{problem}</Text> : null}
    </Stack>
  )
}
