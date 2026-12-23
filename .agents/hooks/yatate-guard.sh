#!/usr/bin/env bash
# PreToolUse (run_command) hook for Antigravity CLI (agy) in the yatate workspace.
# Mirrors the deny rules in .claude/settings.json so risky git, gh, rm, sudo,
# nix-collect-garbage, tomei apply/init, and chezmoi apply/init commands are blocked.
set -fu

input=$(cat)
cmd=$(jq -r '.toolCall.args.CommandLine // empty' <<<"$input")

allow() {
  echo '{"decision":"allow"}'
  exit 0
}

deny() {
  jq -n --arg r "yatate-guard: $1 (.claude/settings.json / CLAUDE.md)" '{decision: "deny", reason: $r}'
  exit 0
}

[ -n "$cmd" ] || allow

# Command boundary prefix, suffix, and argument span (up to next shell separator).
B='(^|[;&|(`[:space:]])'
E='($|[;&|)`[:space:]])'
ARG='[^;&|`)]*'

# Global options of git: -C/-c <value>, --git-dir/--work-tree/--namespace <value>, --<name>[=<value>], -p/-P.
q='"[^"]*"|'\''[^'\'']*'\''|[^[:space:];&|`)]+'
gopt='[[:space:]]+(-[Cc][[:space:]]+('"$q"')|--(git-dir|work-tree|namespace)([[:space:]]+|=)('"$q"')|--[a-z][a-z-]*(=('"$q"'))?|-[pP])'
git_head="${B}git((${gopt})*)[[:space:]]+"

# 1. git push / merge / rebase
re="${git_head}(push|merge|rebase)${E}"
if [[ $cmd =~ $re ]]; then
  deny "git ${BASH_REMATCH[-2]} is denied in this repository"
fi

# 2. git reset --hard
re="${git_head}reset[[:space:]]+${ARG}--hard${E}"
if [[ $cmd =~ $re ]]; then
  deny "git reset --hard is denied in this repository"
fi

# 3. git clean -f / -fd / --force
re="${git_head}clean[[:space:]]+(${ARG})"
re_clean_f='(^|[[:space:]])(-[a-zA-Z]*f[a-zA-Z]*|--force)($|[[:space:]])'
if [[ $cmd =~ $re ]]; then
  clean_args=${BASH_REMATCH[-1]}
  if [[ $clean_args =~ $re_clean_f ]]; then
    deny "git clean -f is denied in this repository"
  fi
fi

# 4. git checkout -- .
re="${git_head}checkout[[:space:]]+--[[:space:]]+\.${E}"
if [[ $cmd =~ $re ]]; then
  deny "git checkout -- . is denied in this repository"
fi

# 5. git restore .
re="${git_head}restore[[:space:]]+\.${E}"
if [[ $cmd =~ $re ]]; then
  deny "git restore . is denied in this repository"
fi

# 6. git branch -D
re="${git_head}branch[[:space:]]+${ARG}-D${E}"
if [[ $cmd =~ $re ]]; then
  deny "git branch -D is denied in this repository"
fi

# 7. git stash drop
re="${git_head}stash[[:space:]]+drop${E}"
if [[ $cmd =~ $re ]]; then
  deny "git stash drop is denied in this repository"
fi

# 8. gh pr create / merge
re="${B}gh[[:space:]]+pr[[:space:]]+(create|merge)${E}"
if [[ $cmd =~ $re ]]; then
  deny "gh pr ${BASH_REMATCH[2]} is denied in this repository"
fi

# 9. nix-collect-garbage
re="${B}nix-collect-garbage${E}"
if [[ $cmd =~ $re ]]; then
  deny "nix-collect-garbage is denied in this repository"
fi

# 10. sudo
re="${B}sudo${E}"
if [[ $cmd =~ $re ]]; then
  deny "sudo is denied in this repository"
fi

# 11. rm -rf / -fr / -r -f / --recursive --force
re="${B}rm[[:space:]]+(${ARG})"
rest=$cmd
while [[ $rest =~ $re ]]; do
  rm_args=${BASH_REMATCH[2]}
  rest=${rest#*"${BASH_REMATCH[0]}"}
  has_r=0
  has_f=0
  for tok in $rm_args; do
    [ "$tok" = "--" ] && break
    case "$tok" in
      --recursive) has_r=1 ;;
      --force) has_f=1 ;;
      --*) ;;
      -*)
        [[ $tok == *[rR]* ]] && has_r=1
        [[ $tok == *f* ]] && has_f=1
        ;;
    esac
  done
  if [ "$has_r" = 1 ] && [ "$has_f" = 1 ]; then
    deny "rm -rf is denied in this repository"
  fi
done

# 12. tomei apply / init
re="${B}tomei[[:space:]]+(apply|init)${E}"
if [[ $cmd =~ $re ]]; then
  deny "tomei ${BASH_REMATCH[2]} is denied locally; run tests in the container (make test)"
fi

# 13. chezmoi apply / init (skip leading global flags before checking subcommand)
re="${B}chezmoi[[:space:]]+(${ARG})"
rest=$cmd
while [[ $rest =~ $re ]]; do
  cm_args=${BASH_REMATCH[2]}
  rest=${rest#*"${BASH_REMATCH[0]}"}
  skip_next=0
  for tok in $cm_args; do
    if [ "$skip_next" = 1 ]; then
      skip_next=0
      continue
    fi
    case "$tok" in
      -S | -D | -c | --source | --destination | --config | --mode | --output | --working-tree)
        skip_next=1
        ;;
      -*) ;;
      apply | init)
        deny "chezmoi ${tok} is denied locally; run tests in the container (make test)"
        ;;
      *)
        break
        ;;
    esac
  done
done

allow
