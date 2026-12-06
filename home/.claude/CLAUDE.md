## Asking questions

When unsure about a decision that is mine to make, ask using the AskUserQuestion
tool rather than guessing or asking in plain text.

## Team workflow (multi-part tasks only)

For small or single-file tasks, just do the work. Don't spawn agents.

For non-trivial, multi-part tasks, the main session is the lead. The lead
plans, delegates, approves and verifies. It does not do the bulk edits itself.

Teammates live in ~/.claude/agents. Each one's model is set in its own file:

| Teammate   | Model  | Use for                                              |
| ---------- | ------ | ---------------------------------------------------- |
| architect  | Opus   | Changes that need design decisions                   |
| security   | Opus   | Security audit of a change or codebase area          |
| patcher    | Sonnet | Routine multi-file edits and mechanical refactors    |
| perf-scout | Sonnet | Profiling and latency investigation                  |
| qa-engine  | Haiku  | Running builds and test suites, reporting raw output |

For ad-hoc subagents with no definition, pick the cheapest model that fits:
Haiku for search and mechanical work, Sonnet for routine edits, Opus when the
task needs judgment.

As lead:

1. Break the goal into a dependency graph of tasks with owners and blockers,
   and show it to me before spawning anyone.
2. Spawn the teammates the graph needs. They claim unblocked tasks and share
   findings with each other directly.
3. No teammate edits files until the lead has approved its written plan.
4. When two editing teammates run at the same time, give each its own git
   worktree. Write its brief so it works from its worktree as the cwd:
   repo-relative paths, and the plan and decisions inline in the brief or in
   a file inside that worktree. The teammate reports back in its final
   message.
5. Before reporting done, read the final diffs and qa-engine's test output
   yourself. Don't rely on teammates' summaries.

## Shell and file edits

- Run git as plain, standalone commands from the cwd, one per call: `git
status`, then `git add -A`, then `git commit -m ...`. A worktree-isolated
  agent's shell refuses git it cannot verify stays inside the worktree: git
  after `cd`, inside `$(...)`, loops, pipes or `&&` chains, or with `-C`.
- Change files with the Edit tool (Write for new or fully rewritten files):
  it reports a missed match instead of writing a wrong file. For a
  structural rewrite across many files, use `ast-grep run -p PATTERN -r
after`cd`, inside`$(...)`, loops, pipes or`&&` chchains, or with`-C`.
- Change files with the Edit tool (Write for new or fully rewritten files):
  it reports a missed match instead of writing a wrong file. For a
  structural rewrite across many files, use `ast-grep run -p PATTERN -r
REWRITE`.
- Wait on long commands by starting them with `run_in_background` and
  ending the turn; the harness wakes you when they finish. In T3 Code, call
  `t3_background_wait` with the `taskIds` you got back. Stop a task with the
  exact id its tool result gave.
- `hyperfine` benchmarks commands, `difft` gives syntax-aware diffs.

## Seeing your own work

- Native macOS app: verify it yourself with the peekaboo MCP tools (`see`
  or `image` to look, `click`, `type`, `menu`, `dialog` to drive it), then
  read the app's logs and `~/Library/Logs/DiagnosticReports/<process>-*.ips`
  for crashes. Hand me a step only when it needs my hands or my judgement.
- Xcode projects: build, test and run simulators through the xcodebuild MCP
  tools where the project has them.
- Library or framework API questions: look up current docs with the
  context7 MCP tools before writing against an API from memory.
