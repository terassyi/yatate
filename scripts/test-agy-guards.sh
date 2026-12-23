#!/bin/bash
# Tests for Antigravity CLI (agy) configuration and guards:
# - dot_gemini/antigravity-cli/modify_private_settings.json (~/.gemini/antigravity-cli/settings.json)
# - dot_gemini/config/modify_hooks.json (~/.gemini/config/hooks.json)
# - dot_gemini/config/rules/reply-japanese.md (~/.gemini/config/rules/reply-japanese.md)
# - agy PreToolUse JSON contract on checkout-guard.sh and herdr-guard.sh
# - repository workspace guard in .agents/hooks.json and .agents/hooks/yatate-guard.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# checkout-guard leaves repositories under /tmp alone, so guarded ones live under $HOME.
TMP="$(mktemp -d "$HOME/.agy-guards-test.XXXXXX")"
TMP_SCRATCH="$(mktemp -d)"
trap 'rm -rf "$TMP" "$TMP_SCRATCH"' EXIT

fails=0
pass() { echo "ok   $1"; }
fail() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

printf '[data]\nprofile = "test"\n' >"$TMP/chezmoi.toml"

# --- ~/.gemini/antigravity-cli/settings.json -----------------------------------
mkdir -p "$TMP/home/.gemini/antigravity-cli" "$TMP/home/.gemini/config"
printf '{"model":"Gemini 4","colorScheme":"tokyo night","permissions":{"allow":["command(ls)"]}}' \
    >"$TMP/home/.gemini/antigravity-cli/settings.json"
settings=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/home/.gemini/antigravity-cli/settings.json" 2>/dev/null || true)

check_json() {
    local label=$1 payload=$2 filter=$3
    if [ -n "$payload" ] && jq -e "$filter" <<<"$payload" >/dev/null 2>&1; then
        pass "$label"
    else
        fail "$label"
    fi
}

check_json "agy settings: keys agy wrote are kept" "$settings" \
    '.model == "Gemini 4" and .colorScheme == "tokyo night" and (.permissions.allow | index("command(ls)")) != null'
check_json "agy settings: every permission rule matches agy schema pattern" "$settings" \
    '[.permissions.allow[], .permissions.ask[], .permissions.deny[]] | all(test("^(command|read_file|write_file|read_url|execute_url|mcp|unsandboxed)\\(.*\\)$"))'
check_json "agy settings: removing a herdr worktree is allowed once, but --force asks" "$settings" \
    '(.permissions.allow | map(select(. == "command(herdr worktree remove)")) | length == 1)
      and ([.permissions.ask[] | select(IN(
        "command(herdr worktree remove --force)",
        "command(regex:herdr worktree remove .+ --force)",
        "command(regex:herdr worktree remove .+ .+ --force)",
        "command(regex:herdr worktree remove .+ .+ .+ --force)"))] | length == 4)'
check_json "agy settings: fetch and branch -d are allowed, not asked" "$settings" \
    '([.permissions.allow[] | select(IN(
        "command(git fetch)", "command(regex:git -C .+ fetch)",
        "command(git branch -d)", "command(regex:git -C .+ branch -d)"))] | length == 4)
      and ([.permissions.ask[] | select(test("fetch|branch -d"))] | length == 0)'
check_json "agy settings: push, clean, reset --hard, branch -D, gh pr merge and sudo are denied" "$settings" \
    '[.permissions.deny[] | select(IN(
        "command(git push)", "command(regex:git -C .+ push)",
        "command(git clean)", "command(regex:git -C .+ clean)",
        "command(git reset --hard)", "command(regex:git -C .+ reset --hard)",
        "command(git branch -D)", "command(regex:git -C .+ branch -D)",
        "command(gh pr merge)", "command(sudo)"))] | length == 10'
check_json "agy settings: rebase, cherry-pick, stash, reset, worktree remove and rm ask" "$settings" \
    '[.permissions.ask[] | select(IN(
        "command(git rebase)", "command(regex:git -C .+ rebase)",
        "command(git cherry-pick)", "command(regex:git -C .+ cherry-pick)",
        "command(git stash)", "command(regex:git -C .+ stash)",
        "command(git reset)", "command(regex:git -C .+ reset)",
        "command(git worktree remove)", "command(regex:git -C .+ worktree remove)",
        "command(rm)"))] | length == 11'

# Also test when settings.json does not exist yet (empty stdin).
empty_settings=$(chezmoi --source="$ROOT" --destination="$TMP/empty-home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/empty-home/.gemini/antigravity-cli/settings.json" 2>/dev/null || true)
check_json "agy settings: renders valid JSON when file does not exist yet" "$empty_settings" \
    '(.permissions.deny | length) > 0 and (.permissions.ask | length) > 0 and (.permissions.allow | length) > 0'

# --- ~/.gemini/config/hooks.json -----------------------------------------------
printf '{"my-linter":{"PostToolUse":[{"matcher":"run_command","hooks":[{"command":"./lint.sh"}]}]}}' \
    >"$TMP/home/.gemini/config/hooks.json"
hooks=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/home/.gemini/config/hooks.json" 2>/dev/null || true)

check_json "agy hooks: other hooks are kept" "$hooks" \
    '.["my-linter"].PostToolUse[0].matcher == "run_command"'
check_json "agy hooks: checkout-guard runs before run_command" "$hooks" \
    '.["checkout-guard"].PreToolUse == [{"matcher": "run_command", "hooks": [
      {"type": "command", "command": "~/.claude/hooks/checkout-guard.sh", "timeout": 10}]}]'
check_json "agy hooks: herdr-guard runs before run_command" "$hooks" \
    '.["herdr-guard"].PreToolUse == [{"matcher": "run_command", "hooks": [
      {"type": "command", "command": "~/.claude/hooks/herdr-guard.sh", "timeout": 10}]}]'

empty_hooks=$(chezmoi --source="$ROOT" --destination="$TMP/empty-home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/empty-home/.gemini/config/hooks.json" 2>/dev/null || true)
check_json "agy hooks: renders valid JSON when file does not exist yet" "$empty_hooks" \
    '.["checkout-guard"].PreToolUse[0].matcher == "run_command" and .["herdr-guard"].PreToolUse[0].matcher == "run_command"'

# --- ~/.gemini/config/rules/reply-japanese.md & chezmoi managed ----------------
managed=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty managed)
for target in \
    ".gemini/antigravity-cli/settings.json" \
    ".gemini/config/hooks.json" \
    ".gemini/config/rules/reply-japanese.md"; do
    if grep -qx "$target" <<<"$managed"; then
        pass "managed: $target"
    else
        fail "managed: $target"
    fi
done

if grep -q '^\.agents' <<<"$managed"; then
    fail "managed: .agents/ should not be deployed to \$HOME"
else
    pass "managed: .agents/ is not deployed to \$HOME"
fi

rule=$(chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi.toml" --no-tty \
    cat "$TMP/home/.gemini/config/rules/reply-japanese.md" 2>/dev/null || true)
if grep -q '^trigger: always_on$' <<<"$rule" && grep -q '日本語' <<<"$rule"; then
    pass "agy rule: reply-japanese.md has always_on frontmatter and Japanese instruction"
else
    fail "agy rule: reply-japanese.md has always_on frontmatter and Japanese instruction"
fi

# Verify ~/.gemini/antigravity-cli/settings.json is deployed with 0600 (private).
if [ -f "$ROOT/dot_gemini/antigravity-cli/modify_private_settings.json" ]; then
    pass "agy settings: source uses modify_private_ for 0600 mode"
else
    fail "agy settings: source uses modify_private_ for 0600 mode"
fi

# --- checkout-guard (agy PreToolUse format) ------------------------------------
HOOK="$TMP/checkout-guard.sh"
install -m 755 "$ROOT/dot_claude/hooks/executable_checkout-guard.sh" "$HOOK"
repo() {
    git init -q "$1"
    git -C "$1" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
}
repo "$TMP/main"
git -C "$TMP/main" worktree add -q "$TMP/wt" -b topic
repo "$TMP_SCRATCH/scratch"
mkdir -p "$TMP/plain"

expect_agy_hook() {
    local hook=$1 label=$2 want=$3 cwd=$4 cmd=$5 env_var=${6:-} out got dec
    set +e
    if [ -n "$env_var" ]; then
        out=$(jq -n --arg c "$cmd" --arg d "$cwd" \
            '{hookEventName: "PreToolUse", toolCall: {id: "t1", name: "run_command", args: {CommandLine: $c}}, cwd: $d}' |
            env PATH="$TMP/bin:$PATH" HERDR_WORKSPACE_ID=wS "$env_var" timeout 10 "$hook" 2>/dev/null)
    else
        out=$(jq -n --arg c "$cmd" --arg d "$cwd" \
            '{hookEventName: "PreToolUse", toolCall: {id: "t1", name: "run_command", args: {CommandLine: $c}}, cwd: $d}' |
            timeout 10 "$hook" 2>/dev/null)
    fi
    got=$?
    set -e
    dec=$(jq -r '.decision // empty' <<<"$out" 2>/dev/null || true)
    if [ "$got" = 0 ] && [ "$dec" = "$want" ]; then
        if [ "$want" = "allow" ] || jq -e '.reason | type == "string" and length > 0' <<<"$out" >/dev/null 2>&1; then
            pass "$label: [$dec] $cmd"
            return
        fi
    fi
    fail "$label: [exit=$got dec=$dec, want exit=0 dec=$want] $cmd (out=$out)"
}

M=$TMP/main
expect_agy_hook "$HOOK" "agy checkout-guard" deny "$M" "git switch topic"
expect_agy_hook "$HOOK" "agy checkout-guard" deny "$TMP/plain" "git -C $M commit -s -m x"
expect_agy_hook "$HOOK" "agy checkout-guard" deny "$TMP/plain" "git -c core.pager=cat -C \"$M\" pull"
expect_agy_hook "$HOOK" "agy checkout-guard" deny "$TMP/plain" "echo hi; git -C $M reset HEAD"
expect_agy_hook "$HOOK" "agy checkout-guard" deny "$TMP/plain" "git -C $TMP -C main stash"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$M" "git stash list"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$M" "git status"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$TMP/plain" "git -C $TMP/wt commit -s -m x"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$TMP/wt" "git rebase main"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$TMP/plain" "git -C $TMP_SCRATCH/scratch commit -m x"
expect_agy_hook "$HOOK" "agy checkout-guard" allow "$M" ""

# --- herdr-guard (agy PreToolUse format) ---------------------------------------
HHOOK="$TMP/herdr-guard.sh"
install -m 755 "$ROOT/dot_claude/hooks/executable_herdr-guard.sh" "$HHOOK"
repo "$TMP/two"
repo "$TMP/other"
repo "$TMP/none"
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

expect_agy_hook "$HHOOK" "agy herdr-guard" deny "$M" "git -C $M worktree add ../x" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "git -C $M worktree add ../x" HERDR_ENV=0
expect_agy_hook "$HHOOK" "agy herdr-guard" deny "$M" "herdr workspace create --label x" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" force_ask "$M" "herdr workspace create --cwd $TMP/other --label x" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "herdr workspace create --cwd $TMP/plain --label x" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "herdr worktree create --workspace \$HERDR_WORKSPACE_ID --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "herdr worktree create --workspace wO --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" deny "$M" "herdr worktree create --workspace wT --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" force_ask "$M" "herdr worktree create --workspace wA --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" deny "$M" "herdr worktree create --cwd $TMP/other --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "herdr worktree create --cwd $TMP/none --branch b --no-focus" HERDR_ENV=1
expect_agy_hook "$HHOOK" "agy herdr-guard" allow "$M" "herdr worktree remove --workspace wT" HERDR_ENV=1

# --- yatate workspace guard (.agents/hooks.json & .agents/hooks/yatate-guard.sh)
ws_hooks=$(cat "$ROOT/.agents/hooks.json" 2>/dev/null || true)
check_json "workspace hooks: .agents/hooks.json runs yatate-guard before run_command" "$ws_hooks" \
    '.["yatate-guard"].PreToolUse == [{"matcher": "run_command", "hooks": [
      {"type": "command", "command": "./hooks/yatate-guard.sh", "timeout": 10}]}]'

YHOOK="$ROOT/.agents/hooks/yatate-guard.sh"
if [ -x "$YHOOK" ]; then
    pass "workspace hooks: .agents/hooks/yatate-guard.sh is executable"
    for cmd in \
        "git push origin main" \
        "git -C $ROOT push" \
        "git merge feature" \
        "git rebase main" \
        "git reset --hard HEAD" \
        "git clean -f" \
        "git clean -fd" \
        "git checkout -- ." \
        "git restore ." \
        "git branch -D topic" \
        "git stash drop" \
        "gh pr create --fill" \
        "gh pr merge 1" \
        "nix-collect-garbage -d" \
        "rm -rf /tmp/foo" \
        "rm -rf *" \
        "rm -fr foo" \
        "rm -r -f foo" \
        "sudo apt update" \
        "tomei apply --system ." \
        "tomei init" \
        "chezmoi apply" \
        "chezmoi --source=. apply" \
        "chezmoi -S . init" \
        "chezmoi init --source=." \
        "echo ok && git push" \
        "echo ok; chezmoi apply"; do
        expect_agy_hook "$YHOOK" "yatate-guard" deny "$ROOT" "$cmd"
    done

    for cmd in \
        "git status" \
        "git diff" \
        "git log -n 5" \
        "git branch -d topic" \
        "git checkout -b topic" \
        "git clean -n" \
        "git stash list" \
        "git stash pop" \
        "chezmoi diff --source=. --no-tty" \
        "chezmoi --source=. --destination=/tmp/x --config=/tmp/c cat /tmp/x/.config/nvim/init.lua" \
        "chezmoi --source=. --destination=/tmp/x --config=/tmp/c cat /tmp/x/.claude/settings.json" \
        "tomei validate dot_config/tomei/" \
        "tomei plan --system ." \
        "rm foo.txt" \
        "make test" \
        "bash scripts/test-agy-guards.sh" \
        ""; do
        expect_agy_hook "$YHOOK" "yatate-guard" allow "$ROOT" "$cmd"
    done
else
    fail "workspace hooks: .agents/hooks/yatate-guard.sh is executable"
fi

# --- agy AppArmor chezmoi script (.chezmoiscripts/run_onchange_after_95-agy-apparmor.sh.tmpl)
AA_TMPL="$ROOT/.chezmoiscripts/run_onchange_after_95-agy-apparmor.sh.tmpl"
if [ -f "$AA_TMPL" ]; then
    printf '[data]\nprofile = "test"\nis_linux = true\n' >"$TMP/chezmoi-linux.toml"
    printf '[data]\nprofile = "test"\nis_linux = false\n' >"$TMP/chezmoi-darwin.toml"
    aa_linux="$TMP/agy-apparmor-linux.sh"
    aa_darwin="$TMP/agy-apparmor-darwin.sh"
    if chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi-linux.toml" --no-tty \
        execute-template <"$AA_TMPL" >"$aa_linux" 2>/dev/null && bash -n "$aa_linux"; then
        pass "agy apparmor: linux template renders valid bash"
    else
        fail "agy apparmor: linux template renders valid bash"
    fi
    # shellcheck disable=SC2016 # match the literal ${AGY_BIN} placeholder in the generated script
    if grep -q 'AGY_BIN=".*\.local/bin/agy"' "$aa_linux" \
        && grep -Fq 'profile agy ${AGY_BIN} flags=(unconfined)' "$aa_linux" \
        && grep -q 'userns,' "$aa_linux" \
        && grep -q '@{exec_path} mr,' "$aa_linux" \
        && grep -q 'apparmor_parser -r' "$aa_linux"; then
        pass "agy apparmor: linux script defines unconfined agy profile with userns"
    else
        fail "agy apparmor: linux script defines unconfined agy profile with userns"
    fi
    # Guard against accidental sudo invocation during the skip test.
    printf '#!/bin/sh\nexit 99\n' >"$TMP/bin/sudo"
    chmod 755 "$TMP/bin/sudo"
    # When agy binary does not exist under destination home, the script must skip cleanly without sudo.
    if env PATH="$TMP/bin:/usr/bin:/bin" bash "$aa_linux" >/dev/null 2>&1; then
        pass "agy apparmor: skips cleanly when agy binary is not installed"
    else
        fail "agy apparmor: skips cleanly when agy binary is not installed"
    fi
    if chezmoi --source="$ROOT" --destination="$TMP/home" --config="$TMP/chezmoi-darwin.toml" --no-tty \
        execute-template <"$AA_TMPL" >"$aa_darwin" 2>/dev/null \
        && bash -n "$aa_darwin" \
        && ! grep -q 'apparmor_parser' "$aa_darwin"; then
        pass "agy apparmor: non-linux template renders no-op bash"
    else
        fail "agy apparmor: non-linux template renders no-op bash"
    fi
else
    fail "agy apparmor: .chezmoiscripts/run_onchange_after_95-agy-apparmor.sh.tmpl exists"
fi

echo
if [ "$fails" -gt 0 ]; then
    echo "$fails failed"
    exit 1
fi
echo "all passed"
