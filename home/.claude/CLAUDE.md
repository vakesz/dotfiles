@~/.agents/AGENTS.md

# Claude Code

The import above holds the rules shared with Codex, OpenCode and Gemini. Put
rules for every tool there and Claude-only rules here.

## Asking questions

Ask with the AskUserQuestion tool, not in plain text.

## Delegating to teammates

Do the work yourself by default, multi-part or not. Delegate only when a task has
large, independent pieces, such as unrelated modules or a wide investigation, and
the gain clearly exceeds the cost of each teammate re-reading the context and
reporting back. Prefer one teammate over several when one is enough.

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

When you do delegate, the main session is the lead:

1. Break the goal into a dependency graph of tasks with owners and blockers,
   and show it to me before spawning anyone.
2. Spawn only the teammates the graph needs. They claim unblocked tasks and share
   findings with each other directly.
3. No teammate edits files until the lead has approved its written plan.
4. When two editing teammates run at the same time, give each its own git
   worktree. Write its brief so it works from its worktree as the cwd:
   repo-relative paths, and the plan and decisions inline in the brief or in
   a file inside that worktree. The teammate reports back in its final
   message.
5. Before reporting done, read the final diffs and the test output yourself.
   Don't rely on teammates' summaries.

## Shell and file edits

- Run git as plain, standalone commands from the cwd, one per call: `git
status`, then `git add -A`, then `git commit -m ...`. A worktree-isolated
  agent's shell refuses git commands it cannot verify stay inside the
  worktree: git after `cd`, inside `$(...)`, loops, pipes or `&&` chains,
  or with `-C`.
- Change files with the Edit tool (Write for new or fully rewritten files):
  it reports a missed match instead of writing a wrong file.
- Wait on long commands by starting them with `run_in_background` and
  ending the turn; the harness wakes you when they finish. In T3 Code, call
  `t3_background_wait` with the `taskIds` you got back. Stop a task with the
  exact id its tool result gave.
