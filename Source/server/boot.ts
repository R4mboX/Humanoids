import { accounts, setting } from './data.js'
// ExecCondition prevents an explicitly stopped world starting at boot.
const run = setting('world') && setting('requested') === 'start'
accounts.close()
process.exitCode = run ? 0 : 1
