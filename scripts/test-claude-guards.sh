#!/bin/bash
# Tests for the guards in ~/.claude: the keys that dot_claude/modify_settings.json sets,
# and the checkout guard hook (dot_claude/hooks/executable_checkout-guard.sh).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# The hook leaves repositories under /tmp alone, so the guarded ones live under $HOME.
TMP="$(mktemp -d "$HOME/.claude-guards-test.XXXXXX")"
TMP_SCRATCH="$(mktemp -d)"
trap 'rm -rf "$TMP" "$TMP_SCRATCH"' EXIT
# The hook as deployed.
HOOK="$TMP/checkout-guard.sh"
install -m 755 "$ROOT/dot_claude/hooks/executable_checkout-guard.sh" "$HOOK"

fails=0
pass() { echo "ok   $1"; }
fail() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

# --- settings.json -------------------------------------------------------------
mkdir -p "$TMP/home/.claude"
printf '{"theme":"dark","hooks":{"Stop":[]},"permissions":{"allow":["Bash(ls:*)"]}}' >"$TMP/home/.claude/settings.json"
printf '[data]\nprofile = "test"\n' >"$TMP/chezmoi.toml"
settings=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/home/.claude/settings.json")

check() {
    local name=$1 filter=$2
    if jq -e "$filter" <<<"$settings" >/dev/null; then pass "$name"; else fail "$name"; fi
}
check "settings: keys Claude Code wrote are kept" \
    '.theme == "dark" and .hooks.Stop == [] and (.permissions.allow | index("Bash(ls:*)")) != null'
check "settings: removing a herdr worktree is allowed once, but --force asks" \
    '(.permissions.allow | map(select(. == "Bash(herdr worktree remove:*)")) | length == 1)
      and (.permissions.ask | index("Bash(herdr worktree remove*--force*)")) != null'
check "settings: push, clean, reset --hard, branch -D and sudo are denied" \
    '[.permissions.deny[] | select(IN("Bash(git push:*)", "Bash(git -C * push*)", "Bash(git clean:*)",
      "Bash(git reset --hard:*)", "Bash(git branch -D:*)", "Bash(sudo:*)"))] | length == 6'
check "settings: rebase, stash, reset and rm ask" \
    '[.permissions.ask[] | select(IN("Bash(git rebase:*)", "Bash(git -C * stash*)", "Bash(git reset:*)", "Bash(rm:*)"))] | length == 4'
check "settings: the checkout guard runs before Bash" \
    '.hooks.PreToolUse == [{"matcher": "Bash", "hooks": [{"type": "command", "command": "~/.claude/hooks/checkout-guard.sh", "timeout": 10}]}]'
if chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty managed |
    grep -qx '.claude/hooks/checkout-guard.sh'; then
    pass "settings: the hook it names is deployed there"
else
    fail "settings: the hook it names is deployed there"
fi

# --- checkout guard ------------------------------------------------------------
repo() {
    git init -q "$1"
    git -C "$1" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
repo "$TMP/main"
git -C "$TMP/main" worktree add -q "$TMP/wt" -b topic
repo "$TMP_SCRATCH/scratch"
mkdir -p "$TMP/plain"

# expect <exit status> <cwd> <command>: run the hook on a Bash tool call.
expect() {
    local want=$1 cwd=$2 cmd=$3 got
    set +e
    jq -n --arg c "$cmd" --arg d "$cwd" '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d}' |
        timeout 10 "$HOOK" 2>/dev/null
    got=$?
    set -e
    if [ "$got" = "$want" ]; then pass "guard: [$got] $cmd"; else fail "guard: [$got, want $want] $cmd (cwd $cwd)"; fi
}
M=$TMP/main
expect 2 "$M" "git switch topic"
expect 2 "$TMP/plain" "git -C $M commit -s -m x"
expect 2 "$TMP/plain" "git -c core.pager=cat -C \"$M\" pull"
expect 2 "$TMP/plain" "echo hi; git -C $M reset HEAD"
expect 2 "$TMP/plain" "git -C $TMP -C main stash"
expect 0 "$M" "git stash list"
expect 0 "$M" "git status"
expect 0 "$M" "git merge-base HEAD HEAD"
expect 0 "$M" "git log --grep commit"
expect 0 "$TMP/plain" "git -C $TMP/wt commit -s -m x"
expect 0 "$TMP/wt" "git rebase main"
expect 0 "$TMP/plain" "git -C $TMP_SCRATCH/scratch commit -m x"
expect 0 "$TMP/plain" "git switch topic"
expect 0 "$M" ""

echo
if [ "$fails" -gt 0 ]; then
    echo "$fails failed"
    exit 1
fi
echo "all passed"
