# Codex Agent Policy

Use the main Codex session as the planner, integrator, and final reviewer.

When the user explicitly asks for subagents, parallel agent work, or delegated coding, prefer these project custom agents:

- `spark_worker` for scoped implementation, fixes, tests, and small code changes.
- `spark_explorer` for read-only codebase investigation and concise summaries.

After any `spark_worker` implementation, the main session must review the worker's changed files before finalizing. Inspect the diff, run the relevant checks when practical, correct issues in the main session when needed, and report what was verified.

Do not treat a worker result as final until the main session has reviewed it.
