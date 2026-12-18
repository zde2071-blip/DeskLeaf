import { defineCheck } from 'orca/testing'

const page = { id: '114720fc-a881-4ecb-b4d6-24f226aeee1a', name: 'Study', group: 'Personal', current: false }
const state = { id: 'folder-1', name: 'Reading', scene: page.id, error: '', pages: [page] }
export default defineCheck({
  noWorkspace: { results: { 'workspace.readContext': null } },
  linked: { requests: { 'deskleaf.read': state } },
  unavailable: { theme: 'dark', requests: { 'deskleaf.read': { ...state, pages: [], error: 'Open DeskLeaf.' } } }
})
