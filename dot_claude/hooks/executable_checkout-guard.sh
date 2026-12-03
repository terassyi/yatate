#!/usr/bin/env bash
# PreToolUse (Bash) hook for Claude Code: stop git commands that change the state of a main
# checkout (one that is not a linked worktree). Work on a branch happens in a herdr worktree,
# so the main checkouts stay as the person left them. Repositories under /tmp (scratch and
# test repositories) are not guarded.
set -u
input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cmd" ] || exit 0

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
    echo "checkout-guard: ${dir} is a main checkout. Do not change its state with git ${sub}; work in a herdr worktree instead." >&2
    exit 2
  fi
done
exit 0
