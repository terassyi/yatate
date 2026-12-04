#!/usr/bin/env bash
# PreToolUse (Bash) hook for Claude Code: keep the herdr rules in ~/.claude/rules/herdr.md.
# Commands that break them exit 2. Binding a worktree to a repository that has two or more
# workspaces, and creating a workspace for a repository that already has one, ask the person.
# The hook does nothing outside herdr (HERDR_ENV is not 1).
set -u
[ "${HERDR_ENV:-}" = 1 ] || exit 0
cmd=$(jq -r '.tool_input.command // empty')
[ -n "$cmd" ] || exit 0

deny() {
  echo "herdr-guard: $1 (~/.claude/rules/herdr.md)" >&2
  exit 2
}
ask() {
  jq -n --arg r "herdr-guard: $1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
  exit 0
}

# The main checkout of the repository that holds a path.
repo_of() {
  local d
  d=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  echo "${d%/.git}"
}

# One line per workspace: "ID linked repo". Use the worktree record when there is one,
# else the repository of the directory of the workspace's first pane.
workspace_repos() {
  local panes id repo linked cwd
  panes=$(herdr pane list 2>/dev/null) || return 1
  herdr workspace list 2>/dev/null |
    jq -r '.result.workspaces[] | "\(.workspace_id) \(.worktree.is_linked_worktree // false) \(.worktree.repo_root // "-")"' |
    while read -r id linked repo; do
      if [ "$repo" = - ]; then
        cwd=$(jq -r --arg w "$id" '[.result.panes[] | select(.workspace_id == $w)][0].cwd // empty' <<<"$panes")
        [ -n "$cwd" ] && repo=$(repo_of "$cwd") || repo=""
      fi
      [ -n "$repo" ] && echo "$id $linked $repo"
    done
}

# The IDs of the workspaces of a repository (not of its worktrees).
workspaces_of_repo() {
  workspace_repos | while read -r id linked repo; do
    [ "$repo" = "$1" ] && [ "$linked" = false ] && echo "$id"
  done
}

# The value of an option, with quotes removed and $HERDR_WORKSPACE_ID and ~ expanded.
opt() {
  local re="--$1([[:space:]]+|=)(\"[^\"]*\"|'[^']*'|[^[:space:];&|]+)" v
  [[ $cmd =~ $re ]] || return 1
  v=${BASH_REMATCH[2]}
  v=${v#[\"\']}
  v=${v%[\"\']}
  # shellcheck disable=SC2016 # compare with the text before expansion
  case "$v" in
    '$HERDR_WORKSPACE_ID' | '${HERDR_WORKSPACE_ID}') v=${HERDR_WORKSPACE_ID:-} ;;
    '~'*) v=$HOME${v#\~} ;;
  esac
  echo "$v"
}

re_add='(^|[;&|(`[:space:]])git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+worktree[[:space:]]+add'
if [[ $cmd =~ $re_add ]]; then
  deny "do not use git worktree add. Create worktrees with herdr worktree create"
fi

if [[ $cmd =~ herdr[[:space:]]+workspace[[:space:]]+create ]]; then
  path=$(opt cwd) || deny "run herdr workspace create with --cwd <directory>"
  repo=$(repo_of "$path") || exit 0
  ids=$(workspaces_of_repo "$repo" | tr '\n' ' ')
  [ -z "$ids" ] || ask "$repo already has a workspace (${ids% }). Check that a new one is wanted"
  exit 0
fi

[[ $cmd =~ herdr[[:space:]]+worktree[[:space:]]+([a-z]+) ]] || exit 0
sub=${BASH_REMATCH[1]}

if path=$(opt cwd); then
  repo=$(repo_of "$path") || deny "--cwd $path is not a repository"
  ids=$(workspaces_of_repo "$repo" | tr '\n' ' ')
  [ -z "$ids" ] || deny "$repo has a workspace (${ids% }). Bind with --workspace <ID>, not --cwd. If there are two or more, ask the person"
  exit 0
fi

case "$sub" in
  create | open) ;;
  *) exit 0 ;;
esac

ws=$(opt workspace) || deny "give herdr worktree $sub --workspace <ID> (a workspace of the repository). Use --cwd only for a repository with no workspace"
[ "$ws" = "${HERDR_WORKSPACE_ID:-}" ] && exit 0

line=$(workspace_repos | while read -r id linked repo; do [ "$id" = "$ws" ] && echo "$linked $repo"; done)
[ -n "$line" ] || deny "workspace $ws is not found, or its repository is unknown"
read -r linked repo <<<"$line"
[ "$linked" = false ] || deny "$ws is the workspace of a worktree. Give a workspace of the repository"
ids=$(workspaces_of_repo "$repo" | tr '\n' ' ')
if [ "$(wc -w <<<"$ids")" -gt 1 ]; then
  ask "$repo has two or more workspaces (${ids% }). Confirm binding to $ws"
fi
exit 0
