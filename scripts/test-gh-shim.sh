#!/bin/bash
# Tests for the gh shim (dot_local/share/gh-shim/bin/executable_gh).
# Fake gh and secret-tool record how they are called; git is the real one.
# shellcheck disable=SC2329 # the predicates are called through expect
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# The shim as deployed: <shim dir>/gh, first in PATH, before a wrapper and the real gh.
mkdir -p "$TMP/shim" "$TMP/aqua" "$TMP/bin" "$TMP/real" "$TMP/home" "$TMP/no-repo"
install -m 755 "$ROOT/dot_local/share/gh-shim/bin/executable_gh" "$TMP/shim/gh"
ln -s shim "$TMP/shim-link"
# A wrapper like the aqua proxy: it runs the first gh in PATH other than itself.
cat >"$TMP/aqua/gh" <<'EOF2'
#!/bin/bash
self=$(cd "$(dirname "$0")" && pwd)
IFS=:
for dir in $PATH; do
    [ "$dir" != "$self" ] && [ -x "$dir/gh" ] && exec "$dir/gh" "$@"
done
exit 127
EOF2
# The real gh prints the token it got and its arguments.
cat >"$TMP/real/gh" <<'EOF'
#!/bin/bash
echo "token=${GH_TOKEN:-<none>} args=$*"
EOF
# secret-tool: tokens live in $KEYRING/<owner>; a missing $KEYRING means a locked keyring.
cat >"$TMP/bin/secret-tool" <<'EOF'
#!/bin/bash
[ "$1" = lookup ] && [ -f "${KEYRING:-/nonexistent}/$5" ] && cat "$KEYRING/$5"
EOF
chmod +x "$TMP/real/gh" "$TMP/bin/secret-tool" "$TMP/aqua/gh"

KEYRING="$TMP/keyring"
mkdir -p "$KEYRING"
for owner in cybozu-private cybozu-go cybozu terassyi _public; do
    printf 'tok-%s' "$owner" >"$KEYRING/$owner"
done

# Repositories for owner detection from the current directory.
git init -q "$TMP/https-repo" && git -C "$TMP/https-repo" remote add origin https://github.com/cybozu-go/coil.git
git init -q "$TMP/ssh-repo" && git -C "$TMP/ssh-repo" remote add origin git@github.com:terassyi/yatate.git

# run <dir> [VAR=value...] -- <gh args...>: run the shim in <dir>, with $input on stdin.
# Sets out, err and status. The timeout stops a shim that ends up running itself.
input=''
run() {
    local dir=$1 envs=()
    shift
    while [ "$1" != -- ]; do envs+=("$1"); shift; done
    shift
    set +e
    out=$(printf '%b' "$input" | (cd "$dir" && timeout 10 env -i HOME="$TMP/home" KEYRING="$KEYRING" \
        PATH="$TMP/shim:$TMP/aqua:$TMP/bin:$TMP/real:/usr/bin:/bin" "${envs[@]}" gh "$@") 2>"$TMP/stderr")
    status=$?
    set -e
    err=$(cat "$TMP/stderr")
}

fail=0
expect() { # expect <name> <predicate...>
    local name=$1
    shift
    if "$@"; then
        echo "ok   $name"
    else
        printf 'FAIL %s\n     stdout: %s\n     stderr: %s\n     status: %s\n' "$name" "$out" "$err" "$status"
        fail=1
    fi
}
token_is() { [[ $out == "token=$1 "* ]]; }
out_is() { [ "$out" = "$1" ]; }
out_starts() { [[ $out == "$1"* ]]; }
out_lacks() { [[ $out != *"$1"* ]]; }
err_has() { [[ $err == *"$1"* ]]; }
refused() { [ "$status" -ne 0 ] && [ -z "$out" ]; }
silent() { [ "$status" -eq 0 ] && [ -z "$out" ]; }

echo "# Outside Claude Code: run the real gh as is"
run "$TMP/no-repo" -- pr view 1 -R cybozu-go/coil
expect "no token is set" token_is '<none>'
run "$TMP/no-repo" GH_TOKEN=mine -- pr view 1
expect "GH_TOKEN is kept" token_is mine

echo "# Only Claude Code gets the shim in PATH (fish function claude)"
# A fake claude prints the PATH it got; then the calling fish prints its own PATH.
mkdir -p "$TMP/claude-bin"
# shellcheck disable=SC2016 # expanded by the fake claude
printf '#!/bin/sh\necho "$PATH"\n' >"$TMP/claude-bin/claude"
chmod +x "$TMP/claude-bin/claude"
set +e
# shellcheck disable=SC2016 # expanded by fish
claude_path=$(env -i HOME="$TMP/home" PATH="$TMP/claude-bin:/usr/bin:/bin" fish --no-config -c \
    'source $argv[1]; claude; string join : $PATH' "$ROOT/dot_config/fish/functions/claude.fish")
status=$? err=''
set -e
out=$(head -n 1 <<<"$claude_path")
expect "claude runs with the shim first" out_starts "$TMP/home/.local/share/gh-shim/bin:"
out=$(tail -n 1 <<<"$claude_path")
expect "the shell that ran claude does not get the shim" out_lacks gh-shim

echo "# The shim does not run itself again"
run "$TMP/no-repo" CLAUDECODE=1 -- pr view 1 -R cybozu-go/coil
expect "a wrapper that looks up gh in PATH reaches the real gh" token_is tok-cybozu-go
run "$TMP/no-repo" PATH="$TMP/shim:$TMP/shim-link:$TMP/aqua:$TMP/bin:$TMP/real:/usr/bin:/bin" -- --version
expect "the shim reached again stops with an error" err_has "gh-shim ran itself again"

echo "# Owner from the arguments"
run "$TMP/no-repo" CLAUDECODE=1 -- pr view 1 -R cybozu-go/coil
expect "-R owner/repo" token_is tok-cybozu-go
run "$TMP/no-repo" CLAUDECODE=1 -- pr view 1 --repo=cybozu-private/neco-apps
expect "--repo=owner/repo" token_is tok-cybozu-private
run "$TMP/no-repo" CLAUDECODE=1 -- api repos/cybozu/neco-containers/pulls
expect "api repos/owner/..." token_is tok-cybozu
run "$TMP/no-repo" CLAUDECODE=1 -- api /orgs/cybozu-go/repos
expect "api /orgs/owner/..." token_is tok-cybozu-go
run "$TMP/no-repo" CLAUDECODE=1 -- pr view https://github.com/terassyi/tomei/pull/1
expect "github.com URL" token_is tok-terassyi
run "$TMP/no-repo" CLAUDECODE=1 -- search prs --owner cybozu-private DSR
expect "search --owner" token_is tok-cybozu-private
run "$TMP/no-repo" CLAUDECODE=1 -- search issues "repo:cybozu-go/coil egress"
expect "search repo: qualifier" token_is tok-cybozu-go
run "$TMP/no-repo" CLAUDECODE=1 -- issue create --body "see user:someone" -R terassyi/tomei
expect "qualifiers in a body are not owners" token_is tok-terassyi
run "$TMP/no-repo" CLAUDECODE=1 -- pr comment 1 --body https://github.com/cilium/cilium/pull/1 -R terassyi/tomei
expect "URLs in a body are not owners" token_is tok-terassyi
run "$TMP/no-repo" CLAUDECODE=1 -- api repos/cybozu/x/pulls --jq '.[] | select(.user.login == "y")'
expect "values of --jq are skipped" token_is tok-cybozu
run "$TMP/https-repo" CLAUDECODE=1 -- repo view terassyi/tomei --json name
expect "repo view owner/repo" token_is tok-terassyi
run "$TMP/https-repo" CLAUDECODE=1 -- repo clone cybozu/neco
expect "repo clone owner/repo" token_is tok-cybozu
run "$TMP/https-repo" CLAUDECODE=1 -- repo list terassyi --limit 5
expect "repo list owner" token_is tok-terassyi
run "$TMP/https-repo" CLAUDECODE=1 -- repo clone coil
expect "repo clone without an owner uses the current repository" token_is tok-cybozu-go
run "$TMP/https-repo" CLAUDECODE=1 -- repo view --json name
expect "repo view without a repository uses the current repository" token_is tok-cybozu-go

echo "# Owner from the context"
run "$TMP/no-repo" CLAUDECODE=1 GH_REPO=cybozu/neco -- pr list
expect "GH_REPO" token_is tok-cybozu
run "$TMP/https-repo" CLAUDECODE=1 -- pr list
expect "origin over https" token_is tok-cybozu-go
run "$TMP/ssh-repo" CLAUDECODE=1 -- pr list
expect "origin over ssh" token_is tok-terassyi
run "$TMP/https-repo" CLAUDECODE=1 -- pr view 1 -R terassyi/tomei
expect "arguments win over the current repository" token_is tok-terassyi

echo "# Fallback to the public read-only token"
run "$TMP/no-repo" CLAUDECODE=1 -- api repos/cilium/cilium/pulls/1
expect "owner without a token" token_is tok-_public
run "$TMP/no-repo" CLAUDECODE=1 -- pr view 1
expect "unknown owner" token_is tok-_public
run "$TMP/https-repo" CLAUDECODE=1 -- search prs DSR
expect "search without an owner ignores the current repository" token_is tok-_public
expect "search without an owner warns" err_has 'public repositories'

echo "# No other credentials"
run "$TMP/no-repo" CLAUDECODE=1 GH_TOKEN=outside GITHUB_TOKEN=outside -- pr view 1 -R cybozu-go/coil
expect "GH_TOKEN from outside is replaced" token_is tok-cybozu-go
run "$TMP/no-repo" CLAUDECODE=1 KEYRING=/nonexistent -- pr view 1 -R cybozu-go/coil
expect "locked keyring: the real gh is not run" refused
expect "locked keyring: tells to unlock" err_has keyring_unlock
for sub in login logout refresh setup-git switch; do
    run "$TMP/no-repo" CLAUDECODE=1 -- auth "$sub"
    expect "auth $sub is refused" refused
done

echo "# git credential helper (gh auth git-credential)"
input='protocol=https\nhost=github.com\npath=cybozu-go/coil.git\n\n'
run "$TMP/no-repo" CLAUDECODE=1 -- auth git-credential get
expect "token of the owner in the path" out_is $'username=x-access-token\npassword=tok-cybozu-go'
run "$TMP/no-repo" -- auth git-credential get
expect "outside Claude Code, the real gh answers" out_is 'token=<none> args=auth git-credential get'
input='protocol=https\nhost=github.com\npath=cilium/cilium.git\n\n'
run "$TMP/no-repo" CLAUDECODE=1 -- auth git-credential get
expect "public token for other owners" out_is $'username=x-access-token\npassword=tok-_public'
input='protocol=https\nhost=gist.github.com\n\n'
run "$TMP/no-repo" CLAUDECODE=1 -- auth git-credential get
expect "nothing for other hosts" silent
input='protocol=https\nhost=github.com\npath=cybozu-go/coil.git\npassword=x\n\n'
run "$TMP/no-repo" CLAUDECODE=1 -- auth git-credential store
expect "store does nothing" silent

exit "$fail"
