export const meta = {
  name: 'brain-hand-loop',
  description: 'Safe Brain/Hand coding loop: Brain plans one task, Hand executes+tests+commits, hard stop conditions enforced',
  whenToUse: 'Run an autonomous-but-fenced coding loop on a single goal. Pass the goal as args (a string).',
  phases: [
    { title: 'Plan', detail: 'Brain inspects the repo read-only and picks the single next task', model: 'opus' },
    { title: 'Execute', detail: 'Hand performs one task, runs tests/lint, commits on green', model: 'sonnet' },
  ],
}

// ---- The governor: every limit that keeps this loop from running away ----
const MAX_LOOPS = 5            // stop after this many iterations
const MAX_TEST_FAILURES = 2    // stop once tests have failed this many times
const MAX_DIFF_LINES = 220     // stop if a single task's diff exceeds this (integration steps run larger than pure helpers)

const goal =
  (typeof args === 'string' && args.trim()) ? args.trim()
  : (args && args.goal) ? String(args.goal)
  : 'NO GOAL PROVIDED — pass the coding goal as the workflow args (a string).'

const BRAIN_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['next_task', 'done', 'reason'],
  properties: {
    next_task: { type: 'string', description: 'The single smallest next task for the Hand. Empty when done.' },
    done: { type: 'boolean', description: 'True only if the goal is already fully met.' },
    reason: { type: 'string', description: 'One line: why this task, or why done.' },
  },
}

const HAND_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['summary', 'tests_passed', 'lint_passed', 'lines_changed', 'committed', 'unclear'],
  properties: {
    summary: { type: 'string', description: 'What was actually done.' },
    tests_passed: { type: 'boolean' },
    lint_passed: { type: 'boolean' },
    lines_changed: { type: 'integer', description: "Hand-written lines changed (insertions+deletions) for this task's commit, EXCLUDING generated files. Must be the output of .claude/hooks/changed-lines.sh — do NOT hand-count." },
    committed: { type: 'boolean' },
    unclear: { type: 'boolean', description: 'True if the Hand stopped because the task was ambiguous.' },
    question: { type: 'string', description: 'If unclear, the question for a human.' },
  },
}

const history = []
function stop(reason) {
  log(`STOP: ${reason} — handing control back to the human.`)
  return { stopped: true, reason, loops: history.filter(h => h.role === 'hand').length, history }
}

let testFailures = 0
let lastReport = null

for (let i = 1; i <= MAX_LOOPS; i++) {
  log(`---- Loop ${i}/${MAX_LOOPS} ----`)

  const plan = await agent(
    `GOAL: ${goal}\n\n` +
    (lastReport
      ? `The Hand's last report:\n${JSON.stringify(lastReport, null, 2)}\n\n`
      : `This is the first loop. The repo should be in a clean git state on a feature branch.\n\n`) +
    `Inspect the repo READ-ONLY and decide the SINGLE smallest next task — or whether the goal is already done.`,
    { agentType: 'brain', schema: BRAIN_SCHEMA, phase: 'Plan', label: `brain:loop${i}` }
  )
  if (!plan) return stop('Brain failed to return a plan')
  history.push({ loop: i, role: 'brain', plan })

  if (plan.done) {
    log(`Brain says the goal is met: ${plan.reason}`)
    return { stopped: false, done: true, loops: i - 1, history }
  }

  const report = await agent(
    `Perform EXACTLY this one task and nothing more:\n\n${plan.next_task}\n\n` +
    `Then run tests + lint, commit on success, and report honestly.`,
    { agentType: 'hand', schema: HAND_SCHEMA, phase: 'Execute', label: `hand:loop${i}` }
  )
  if (!report) return stop('Hand failed to return a report')
  history.push({ loop: i, role: 'hand', report })
  lastReport = report

  // ---- Hard stop conditions, checked after every Hand turn ----
  if (report.unclear) return stop(`Hand is unclear: ${report.question || '(no question given)'}`)
  if (report.lines_changed > MAX_DIFF_LINES)
    return stop(`diff too large (${report.lines_changed} > ${MAX_DIFF_LINES} lines)`)
  if (!report.tests_passed) {
    testFailures++
    log(`tests failed (${testFailures}/${MAX_TEST_FAILURES})`)
    if (testFailures >= MAX_TEST_FAILURES) return stop(`tests failed ${testFailures} times`)
  } else {
    testFailures = 0
  }
  if (!report.committed)
    log(`note: loop ${i} produced no commit — the Brain must account for a dirty tree next turn.`)
}

return stop(`reached MAX_LOOPS (${MAX_LOOPS})`)
