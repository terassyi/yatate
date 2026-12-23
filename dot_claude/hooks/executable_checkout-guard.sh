#!/usr/bin/env bash
# PreToolUse (Bash / run_command) hook for Claude Code and Antigravity CLI (agy):
# stop git commands that change the state of a main checkout (one that is not a linked
# worktree). Work on a branch happens in a herdr worktree, so the main checkouts stay
# as the person left them. Repositories under /tmp (scratch and test repositories) are
# not guarded.
set -u
input=$(cat)
is_agy=0
if jq -e '.toolCall != null' <<<"$input" >/dev/null 2>&1; then
  is_agy=1
  cmd=$(jq -r '.toolCall.args.CommandLine // empty' <<<"$input")
else
  cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
fi
cwd=$(jq -r '.cwd // empty' <<<"$input")

allow() {
  if [ "$is_agy" = 1 ]; then
    echo '{"decision":"allow"}'
  fi
  exit 0
}

deny() {
  if [ "$is_agy" = 1 ]; then
    jq -n --arg r "$1" '{decision: "deny", reason: $r}'
    exit 0
  fi
  echo "$1" >&2
  exit 2
}

[ -n "$cmd" ] || allow

# Subcommands that change the state. stash is allowed with list and show.
changing='switch|checkout|commit|rebase|reset|merge|pull|cherry-pick|revert|stash|restore|am|clean'
# Global options of git: -C/-c <value>, --git-dir/--work-tree/--namespace <value>, --<name>[=<value>], -p/-P.
# A value may be quoted.
q='"[^"]*"|'\''[^'\'']*'\''|[^[:space:];&|`)]+'
gopt='[[:space:]]+(-[Cc][[:space:]]+('"$q"')|--(git-dir|work-tree|namespace)([[:space:]]+|=)('"$q"')|--[a-z][a-z-]*(=('"$q"'))?|-[pP])'
# The subcommand matches as a whole word (merge-base, checkout-index and the like are not matched).
re='(^|[;&|(`[:space:]])git(('"$gopt"')*)[[:space:]]+('"$changing"')($|[^-[:alnum:]])([[:space:]]*([a-z]+))?'

# Strip quotes and expand ~.
unq() {
  local v=$1
  v=${v#[\"\']}
  v=${v%[\"\']}
  echo "${v/#\~/$HOME}"
}

rest=$cmd
while [[ $rest =~ $re ]]; do
  opts=${BASH_REMATCH[2]}
  sub=${BASH_REMATCH[-4]}
  next=${BASH_REMATCH[-1]}
  rest=${rest#*"${BASH_REMATCH[0]}"}
  [ "$sub" = stash ] && [[ $next =~ ^(list|show)$ ]] && continue

  # The target directory: follow each -C (a relative one from the previous place). Pass --git-dir on.
  dir=$cwd
  gitdir=""
  while [[ $opts =~ ^$gopt ]]; do
    tok=${BASH_REMATCH[0]}
    opts=${opts#"$tok"}
    if [[ $tok =~ ^[[:space:]]+-C[[:space:]]+(.*)$ ]]; then
      d=$(unq "${BASH_REMATCH[1]}")
      [[ $d == /* ]] || d=$dir/$d
      dir=$d
    elif [[ $tok =~ ^[[:space:]]+--git-dir([[:space:]]+|=)(.*)$ ]]; then
      gitdir=$(unq "${BASH_REMATCH[2]}")
    fi
  done
  gargs=(-C "$dir")
  [ -n "$gitdir" ] && gargs+=(--git-dir="$gitdir")

  mapfile -t d < <(timeout 5 git "${gargs[@]}" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null)
  [ "${#d[@]}" = 2 ] || continue
  [[ ${d[1]} == /tmp/* ]] && continue
  if [ "${d[0]}" = "${d[1]}" ]; then
    deny "checkout-guard: ${dir} is a main checkout. Do not change its state with git ${sub}; work in a herdr worktree instead."
  fi
done
allow
