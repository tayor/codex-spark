# codex-spark

`codex-spark` is a project-scoped Codex CLI setup for using GPT-5.5 as the main
driver and GPT-5.3 Codex Spark as delegated worker agents.

## What It Does

- Main Codex session: `gpt-5.5` with `high` reasoning.
- Coding worker subagent: `spark_worker`, pinned to `gpt-5.3-codex-spark`.
- Read-only explorer subagent: `spark_explorer`, pinned to `gpt-5.3-codex-spark`.
- Project policy: the main session reviews worker output, corrects issues, and only then finalizes.

The setup is intentionally local to this project unless you explicitly choose
`--scope user`.

## Files

- `.codex/config.toml`: default model and agent settings for this project.
- `.codex/agents/spark_worker.toml`: writable Spark implementation worker.
- `.codex/agents/spark_explorer.toml`: read-only Spark exploration worker.
- `AGENTS.md`: project instruction that makes the main session the reviewer and integrator.
- `scripts/codex-spark.sh`: helper script to apply, verify, or revert the profile.

## Current Project Setup

The profile is already applied in this repository. To re-apply it:

```bash
./scripts/codex-spark.sh apply
```

Check what is installed:

```bash
./scripts/codex-spark.sh status
```

Run the full local validation:

```bash
./scripts/codex-spark.sh doctor
```

`doctor` validates the TOML files, checks that `codex` is available, and checks
that the local Codex model catalog includes both `gpt-5.5` and
`gpt-5.3-codex-spark`.

## Revert

```bash
./scripts/codex-spark.sh revert
```

The script backs up any existing files before overwriting them. If a managed
file did not exist before `apply`, `revert` removes it. If it did exist,
`revert` restores the original copy from `.codex/.profile-backup/codex-spark/`.

## Copy To Another Repo

To use this setup in another repository without making it global, copy both
`.codex/` and `AGENTS.md`:

```bash
cp -R /path/to/codex-spark/.codex /path/to/new-repo/
cp /path/to/codex-spark/AGENTS.md /path/to/new-repo/
```

Then start Codex from that repository:

```bash
cd /path/to/new-repo
codex
```

Copying only `.codex/` sets the models and custom subagents. Copying
`AGENTS.md` is what makes the review rule explicit: Spark workers can implement,
but the main GPT-5.5 session must review and correct their work before the final
answer.

## Optional User-Wide Install

This has not been applied globally. To make it global later, run:

```bash
./scripts/codex-spark.sh apply --scope user
```

That writes to `${CODEX_HOME:-$HOME/.codex}` instead of the current repo.

Revert the user-wide setup with:

```bash
./scripts/codex-spark.sh revert --scope user
```

## How To Prompt It

Codex only spawns subagents when explicitly asked. For implementation work:

```text
Use gpt-5.5 high as the main reviewer. Spawn spark_worker for the scoped implementation, wait for it, then review and correct its diff before finalizing.
```

For read-only investigation:

```text
Spawn spark_explorer to inspect the relevant files and summarize the risks. Do not edit files. The main agent should decide the implementation after reviewing the findings.
```

For parallel work:

```text
Use the main agent for planning and final review. Spawn spark_explorer for routing analysis and spark_worker for the scoped test update. Wait for both, then consolidate and verify before finalizing.
```

## Expected Responsibility Split

- Main GPT-5.5 session: planning, architecture decisions, integration, review, corrections, final answer.
- `spark_worker`: fast scoped code edits, tests, and small fixes.
- `spark_explorer`: read-only search, file tracing, and risk summaries.

Do not treat worker output as final until the main session has inspected the diff
and run relevant checks when practical.

## Verification From A Fresh Repo

After copying `.codex/`, run:

```bash
python3 - <<'PY'
import pathlib, tomllib
for path in [
    ".codex/config.toml",
    ".codex/agents/spark_worker.toml",
    ".codex/agents/spark_explorer.toml",
]:
    with pathlib.Path(path).open("rb") as fh:
        print(path, tomllib.load(fh))
PY
```

If you also copied the script, run:

```bash
./scripts/codex-spark.sh doctor
```

## Notes And Gotchas

- Project `.codex/` config applies only when Codex is started from that project
  and the project config is trusted by the CLI.
- CLI flags and `/model` can override the active main model for the current run.
  The `spark_worker` file still pins the worker model unless you edit that file.
- The exact model IDs must be available to your account and visible in
  `codex debug models`.
- In live testing, full-history forked agents could not override inherited agent
  type/model/reasoning. Use a self-contained subagent brief when spawning custom
  agents, which is what normal `spark_worker` and `spark_explorer` prompts do.
