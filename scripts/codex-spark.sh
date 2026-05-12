#!/usr/bin/env bash
set -Eeuo pipefail

PROFILE_NAME="codex-spark"
MAIN_MODEL="gpt-5.5"
MAIN_REASONING="high"
SPARK_MODEL="gpt-5.3-codex-spark"
SPARK_REASONING="medium"

usage() {
  cat <<'USAGE'
Usage:
  codex-spark.sh apply [--scope project|user]
  codex-spark.sh revert [--scope project|user]
  codex-spark.sh status [--scope project|user]
  codex-spark.sh doctor [--scope project|user]

Default scope is project, which writes ./.codex/.
User scope writes ${CODEX_HOME:-$HOME/.codex}/.
USAGE
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

log() {
  printf '%s\n' "$*"
}

action="${1:-}"
[[ -n "$action" ]] || {
  usage
  exit 2
}
shift || true

scope="project"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scope)
      [[ $# -ge 2 ]] || die "--scope requires project or user"
      scope="$2"
      shift 2
      ;;
    --scope=*)
      scope="${1#--scope=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

case "$scope" in
  project)
    codex_dir="$(pwd)/.codex"
    ;;
  user)
    codex_dir="${CODEX_HOME:-$HOME/.codex}"
    ;;
  *)
    die "--scope must be project or user"
    ;;
esac

config_file="$codex_dir/config.toml"
agents_dir="$codex_dir/agents"
worker_file="$agents_dir/spark_worker.toml"
explorer_file="$agents_dir/spark_explorer.toml"
backup_dir="$codex_dir/.profile-backup/$PROFILE_NAME"

managed_config() {
  cat <<EOF
# Managed by scripts/codex-spark.sh
model = "$MAIN_MODEL"
model_reasoning_effort = "$MAIN_REASONING"

[agents]
max_threads = 6
max_depth = 1
EOF
}

managed_worker() {
  cat <<EOF
name = "spark_worker"
description = "Fast implementation subagent for scoped code changes, tests, and small fixes."

model = "$SPARK_MODEL"
model_reasoning_effort = "$SPARK_REASONING"
sandbox_mode = "workspace-write"

developer_instructions = """
You are a fast, scoped coding worker.
You are not alone in the codebase. Do not revert edits made by others.
Stay tightly focused on the delegated task and assigned files.
Prefer small, targeted edits that fit the existing project style.
Do not redesign unrelated code.
Run relevant checks when practical.
Report exactly what you changed, what you tested, and any blockers.
"""
EOF
}

managed_explorer() {
  cat <<EOF
name = "spark_explorer"
description = "Fast read-only subagent for codebase exploration and summarization."

model = "$SPARK_MODEL"
model_reasoning_effort = "$SPARK_REASONING"
sandbox_mode = "read-only"

developer_instructions = """
Explore the codebase quickly.
Find relevant files, symbols, flows, and risks.
Do not edit files.
Prefer fast search and targeted file reads over broad scans.
Return concise findings with file paths and evidence.
"""
EOF
}

relative_key() {
  local path="$1"
  case "$path" in
    "$codex_dir"/*) printf '%s' "${path#"$codex_dir"/}" ;;
    *) die "internal path is outside codex dir: $path" ;;
  esac
}

backup_once() {
  local path="$1"
  local rel backup_path marker
  rel="$(relative_key "$path")"
  backup_path="$backup_dir/$rel"
  marker="$backup_path.created"

  mkdir -p "$(dirname "$backup_path")"
  if [[ -e "$backup_path" || -e "$marker" ]]; then
    return
  fi

  if [[ -e "$path" ]]; then
    cp -p "$path" "$backup_path"
  else
    : > "$marker"
  fi
}

write_file() {
  local path="$1"
  local generator="$2"
  backup_once "$path"
  mkdir -p "$(dirname "$path")"
  "$generator" > "$path"
}

restore_one() {
  local path="$1"
  local rel backup_path marker
  rel="$(relative_key "$path")"
  backup_path="$backup_dir/$rel"
  marker="$backup_path.created"

  if [[ -e "$backup_path" ]]; then
    mkdir -p "$(dirname "$path")"
    cp -p "$backup_path" "$path"
    rm -f "$backup_path"
    log "restored $path"
  elif [[ -e "$marker" ]]; then
    rm -f "$path"
    rm -f "$marker"
    log "removed $path"
  else
    log "no backup marker for $path; leaving it unchanged"
  fi
}

validate_toml() {
  python3 - "$@" <<'PY'
import pathlib
import sys
import tomllib

for raw in sys.argv[1:]:
    path = pathlib.Path(raw)
    with path.open("rb") as fh:
        tomllib.load(fh)
    print(f"valid TOML: {path}")
PY
}

print_status() {
  log "scope: $scope"
  log "codex_dir: $codex_dir"
  for path in "$config_file" "$worker_file" "$explorer_file"; do
    if [[ -f "$path" ]]; then
      log "present: $path"
    else
      log "missing: $path"
    fi
  done
  if [[ -d "$backup_dir" ]]; then
    log "backup: $backup_dir"
  else
    log "backup: none"
  fi
}

doctor() {
  print_status

  command -v codex >/dev/null || die "codex CLI was not found on PATH"
  log "codex: $(codex --version)"

  validate_toml "$config_file" "$worker_file" "$explorer_file"

  if command -v jq >/dev/null; then
    local missing=0
    if ! codex debug models | jq -e --arg model "$MAIN_MODEL" 'any(.models[].slug; . == $model)' >/dev/null; then
      log "missing from local Codex model catalog: $MAIN_MODEL"
      missing=1
    fi
    if ! codex debug models | jq -e --arg model "$SPARK_MODEL" 'any(.models[].slug; . == $model)' >/dev/null; then
      log "missing from local Codex model catalog: $SPARK_MODEL"
      missing=1
    fi
    [[ "$missing" -eq 0 ]] || die "one or more requested models are not in the local Codex model catalog"
    log "model catalog includes: $MAIN_MODEL, $SPARK_MODEL"
  else
    log "jq not found; skipped local Codex model catalog check"
  fi
}

case "$action" in
  apply)
    mkdir -p "$agents_dir" "$backup_dir"
    write_file "$config_file" managed_config
    write_file "$worker_file" managed_worker
    write_file "$explorer_file" managed_explorer
    validate_toml "$config_file" "$worker_file" "$explorer_file"
    log "applied $PROFILE_NAME profile to $codex_dir"
    ;;
  revert)
    [[ -d "$backup_dir" ]] || die "no backup found at $backup_dir"
    restore_one "$config_file"
    restore_one "$worker_file"
    restore_one "$explorer_file"
    rmdir "$agents_dir" 2>/dev/null || true
    rmdir "$backup_dir/agents" 2>/dev/null || true
    rmdir "$backup_dir" 2>/dev/null || true
    rmdir "$codex_dir/.profile-backup" 2>/dev/null || true
    rmdir "$codex_dir" 2>/dev/null || true
    log "reverted $PROFILE_NAME profile for $codex_dir"
    ;;
  status)
    print_status
    ;;
  doctor)
    doctor
    ;;
  -h|--help)
    usage
    ;;
  *)
    usage
    exit 2
    ;;
esac
