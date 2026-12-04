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
check "settings: fetch and branch -d are allowed, not asked" \
    '([.permissions.allow[] | select(IN("Bash(git fetch:*)", "Bash(git -C * fetch*)",
      "Bash(git branch -d:*)", "Bash(git -C * branch -d*)"))] | length == 4)
      and ([.permissions.ask[] | select(test("fetch|branch -d"))] | length == 0)'
check "settings: push, clean, reset --hard, branch -D and sudo are denied" \
    '[.permissions.deny[] | select(IN("Bash(git push:*)", "Bash(git -C * push*)", "Bash(git clean:*)",
      "Bash(git reset --hard:*)", "Bash(git branch -D:*)", "Bash(sudo:*)"))] | length == 6'
check "settings: rebase, stash, reset and rm ask" \
    '[.permissions.ask[] | select(IN("Bash(git rebase:*)", "Bash(git -C * stash*)", "Bash(git reset:*)", "Bash(rm:*)"))] | length == 4'
check "settings: the checkout and herdr guards run before Bash" \
    '.hooks.PreToolUse == [{"matcher": "Bash", "hooks": [
      {"type": "command", "command": "~/.claude/hooks/checkout-guard.sh", "timeout": 10},
      {"type": "command", "command": "~/.claude/hooks/herdr-guard.sh", "timeout": 10}]}]'
managed=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty managed)
for h in checkout-guard herdr-guard; do
    if grep -qx ".claude/hooks/$h.sh" <<<"$managed"; then
        pass "settings: $h.sh is deployed there"
    else
        fail "settings: $h.sh is deployed there"
    fi
done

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

# --- herdr guard ---------------------------------------------------------------
HHOOK="$TMP/herdr-guard.sh"
install -m 755 "$ROOT/dot_claude/hooks/executable_herdr-guard.sh" "$HHOOK"
repo "$TMP/two"
repo "$TMP/other"
repo "$TMP/none"
# A fake herdr that reports these workspaces:
#   wS   the session's workspace, of $M
#   wT   the workspace of a worktree of $M
#   wA, wB  two workspaces of $TMP/two, known by the directory of their first pane
#   wO   the one workspace of $TMP/other
mkdir -p "$TMP/bin"
jq -n --arg m "$M" --arg o "$TMP/other" '{result: {workspaces: [
    {workspace_id: "wS", worktree: {repo_root: $m, is_linked_worktree: false}},
    {workspace_id: "wT", worktree: {repo_root: $m, is_linked_worktree: true}},
    {workspace_id: "wA"}, {workspace_id: "wB"},
    {workspace_id: "wO", worktree: {repo_root: $o, is_linked_worktree: false}}]}}' >"$TMP/workspaces.json"
jq -n --arg t "$TMP/two" '{result: {panes: [{workspace_id: "wA", cwd: $t}, {workspace_id: "wB", cwd: $t}]}}' >"$TMP/panes.json"
cat >"$TMP/bin/herdr" <<EOF
#!/bin/sh
case "\$1 \$2" in
"workspace list") cat "$TMP/workspaces.json" ;;
"pane list") cat "$TMP/panes.json" ;;
*) exit 1 ;;
esac
EOF
chmod 755 "$TMP/bin/herdr"

# hexpect <0|2|ask> <command> [env]: run the herdr guard inside herdr, as session wS.
hexpect() {
    local want=$1 cmd=$2 env=${3:-HERDR_ENV=1} out got
    # Pass the input from a file: outside herdr the hook exits before reading it.
    jq -n --arg c "$cmd" '{tool_name: "Bash", tool_input: {command: $c}}' >"$TMP/input.json"
    set +e
    out=$(env PATH="$TMP/bin:$PATH" HERDR_WORKSPACE_ID=wS "$env" timeout 10 "$HHOOK" <"$TMP/input.json" 2>/dev/null)
    got=$?
    set -e
    [ "$got" = 0 ] && jq -e '.hookSpecificOutput.permissionDecision == "ask"' <<<"$out" >/dev/null 2>&1 && got=ask
    if [ "$got" = "$want" ]; then pass "herdr: [$got] $cmd"; else fail "herdr: [$got, want $want] $cmd"; fi
}
hexpect 2 "git -C $M worktree add ../x"
hexpect 0 "git -C $M worktree add ../x" HERDR_ENV=0
hexpect 2 "herdr workspace create --label x"
hexpect ask "herdr workspace create --cwd $TMP/other --label x"
hexpect 0 "herdr workspace create --cwd $TMP/plain --label x"
hexpect 0 "herdr worktree create --workspace \$HERDR_WORKSPACE_ID --branch b --no-focus"
hexpect 0 "herdr worktree create --workspace wO --branch b --no-focus"
hexpect 2 "herdr worktree create --workspace wT --branch b --no-focus"
hexpect ask "herdr worktree create --workspace wA --branch b --no-focus"
hexpect 2 "herdr worktree create --workspace wX --branch b --no-focus"
hexpect 2 "herdr worktree create --branch b --no-focus"
hexpect 2 "herdr worktree create --cwd $TMP/other --branch b --no-focus"
hexpect 0 "herdr worktree create --cwd $TMP/none --branch b --no-focus"
hexpect 0 "herdr worktree remove --workspace wT"

echo
if [ "$fails" -gt 0 ]; then
    echo "$fails failed"
    exit 1
fi
echo "all passed"
