#!/bin/bash
set -euo pipefail

TOMEI_DIR="${HOME}/.config/tomei"
FAIL=0
WARN=0

# Tool-specific version command overrides (default: --version)
# Usage: version_cmd_<toolname>="flag"
version_cmd_hugo="version"

# Tool name → binary name mapping (when resource name differs from binary)
# Using a function instead of associative array for bash 3.x compatibility (macOS)
get_bin_name() {
    case "$1" in
        homebrew)          echo "brew" ;;
        neovim)            echo "nvim" ;;
        google-cloud-sdk)  echo "gcloud" ;;
        bindgen-cli)       echo "bindgen" ;;
        # kata ships kata-runtime + containerd-shim-kata-v2, no `kata-containers` binary
        kata-containers)   echo "kata-runtime" ;;
        *)                 echo "$1" ;;
    esac
}

get_version_output() {
    local name="$1"
    local safe_name="${name//-/_}"
    local var="version_cmd_${safe_name}"
    local flag="${!var:---version}"
    "$name" $flag 2>&1
}

# --- Discover tools from tomei plan ---
echo "==> Discovering tools from tomei plan"

if ! command -v tomei &>/dev/null; then
    echo "FAIL: tomei not found"
    exit 1
fi

if ! command -v jq &>/dev/null; then
    echo "FAIL: jq not found (required for parsing tomei plan output)"
    exit 1
fi

plan_json=$(tomei plan -o json "$TOMEI_DIR")

# Source .bashrc to pick up PATH (tomei env, cargo, pnpm, etc.)
set +eu
source "$HOME/.bashrc"
set -eu

# Extract Tool resources as name|version|deps lines.
# Use '|' as the field separator (not tab) because IFS of whitespace chars
# collapses empty middle fields, which would misalign columns when .version is empty.
# deps is a comma-separated list of dependency NodeIDs (e.g. "Installer/rustup-component,Runtime/rust").
tool_count=0
while IFS='|' read -r name version deps; do
    eval "tool_name_${tool_count}=\"\$name\""
    eval "tool_version_${tool_count}=\"\$version\""
    eval "tool_deps_${tool_count}=\"\$deps\""
    tool_count=$((tool_count + 1))
done < <(echo "$plan_json" | jq -r '.resources[] | select(.kind == "Tool") | "\(.name)|\(.version // "")|\((.dependencies // []) | join(","))"')

echo "   Found ${tool_count} tools"

# --- Check each tool ---
echo "==> Checking tool binaries"

i=0
while [ "$i" -lt "$tool_count" ]; do
    eval "name=\$tool_name_${i}"
    eval "version=\$tool_version_${i}"
    eval "deps=\$tool_deps_${i}"
    i=$((i + 1))

    # Rustup components may or may not produce a PATH-accessible binary
    # (e.g. rust-src installs only sources). Verify via `rustup component list --installed`.
    # Component names may include a platform suffix (e.g. "rust-analyzer-x86_64-unknown-linux-gnu").
    if echo ",$deps," | grep -q ",Installer/rustup-component,"; then
        if "$HOME/.cargo/bin/rustup" component list --installed 2>/dev/null | grep -qE "^${name}(-|\$)"; then
            echo "  OK: $name installed via rustup component"
        else
            echo "FAIL: $name not found in rustup component list --installed"
            FAIL=$((FAIL + 1))
        fi
        continue
    fi

    # Toolchains (e.g. rust-nightly) are installed via rustup but produce no
    # PATH binary. Verify the rust-src component (the reason this toolchain
    # exists for aya-ebpf build-std), which also implies nightly is present.
    if [ "$name" = "rust-nightly" ]; then
        if "$HOME/.cargo/bin/rustup" component list --toolchain nightly --installed 2>/dev/null | grep -q '^rust-src'; then
            echo "  OK: $name installed (nightly toolchain with rust-src)"
        else
            echo "FAIL: $name nightly toolchain or rust-src component missing"
            FAIL=$((FAIL + 1))
        fi
        continue
    fi

    # Resolve binary name (may differ from resource name)
    bin="$(get_bin_name "$name")"

    if command -v "$bin" &>/dev/null; then
        echo "  OK: $name found at $(command -v "$bin")"
    elif command -v "kubectl-$name" &>/dev/null; then
        echo "  OK: $name found at $(command -v "kubectl-$name") (kubectl plugin)"
    else
        echo "FAIL: $name not found in PATH"
        FAIL=$((FAIL + 1))
        continue
    fi

    # Version check (best-effort)
    if version_output=$(get_version_output "$bin"); then
        version_bare="${version#v}"
        if echo "$version_output" | grep -qF "$version_bare"; then
            echo "  OK: $name version matches ($version_bare)"
        else
            echo "  WARN: $name version mismatch (expected $version_bare)"
            echo "        got: $(echo "$version_output" | head -1)"
            WARN=$((WARN + 1))
        fi
    fi
done

# --- Check runtimes ---
runtime_count=0
while IFS= read -r rt; do
    [ -z "$rt" ] && continue
    eval "runtime_name_${runtime_count}=\"\$rt\""
    runtime_count=$((runtime_count + 1))
done < <(echo "$plan_json" | jq -r '.resources[] | select(.kind == "Runtime") | .name')

if [ "$runtime_count" -gt 0 ]; then
    echo "==> Checking runtimes"
    j=0
    while [ "$j" -lt "$runtime_count" ]; do
        eval "rt=\$runtime_name_${j}"
        j=$((j + 1))
        case "$rt" in
            go)
                if command -v go &>/dev/null; then
                    echo "  OK: go $(go version)"
                else
                    echo "  FAIL: go not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            rust)
                if command -v rustc &>/dev/null; then
                    echo "  OK: rustc $(rustc --version)"
                else
                    echo "  FAIL: rustc not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            pnpm)
                if command -v pnpm &>/dev/null; then
                    echo "  OK: pnpm $(pnpm --version)"
                else
                    echo "  FAIL: pnpm not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            lua)
                if command -v lua &>/dev/null; then
                    echo "  OK: lua $(lua -v 2>&1)"
                else
                    echo "  FAIL: lua not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            uv)
                if command -v uv &>/dev/null; then
                    echo "  OK: uv $(uv --version)"
                else
                    echo "  FAIL: uv not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            zig)
                if command -v zig &>/dev/null; then
                    echo "  OK: zig $(zig version)"
                else
                    echo "  FAIL: zig not found"
                    FAIL=$((FAIL + 1))
                fi
                ;;
            *)
                echo "  WARN: unknown runtime '$rt', skipping"
                WARN=$((WARN + 1))
                ;;
        esac
    done
fi

# --- Check Rex (Superlogical) ---
# Rex is an apt SystemPackage, so the Tool loop above does not check it.
# The real risk is not a missing binary but the wrong one: Ubuntu's archive has
# an unrelated Perl package also named rex ((R)?ex) with a higher version. If
# the apt pin (run_onchange_before_03-rex-apt-pin) is missing or loses, apt
# installs that package and `command -v rex` still succeeds. So check both what
# the binary says it is and where apt took the package from.
# Run only when the manifest declares rex (rex.cue.tmpl renders it on linux
# outside the work profile), so other hosts skip this check.
if echo "$plan_json" | jq -e '.resources[] | select(.kind == "SystemPackage" and .name == "rex")' >/dev/null; then
    echo "==> Checking Rex (Superlogical, not the Perl (R)?ex)"
    # Rex prints "rex <version>" first. (R)?ex prints "(R)?ex <version>".
    if rex_version=$(rex version 2>&1) && echo "$rex_version" | head -1 | grep -qE '^rex [0-9]'; then
        echo "  OK: $(echo "$rex_version" | head -1)"
    else
        echo "FAIL: rex is missing or is not Superlogical Rex"
        echo "      got: $(echo "${rex_version:-}" | head -1)"
        FAIL=$((FAIL + 1))
    fi
    # The installed version must come from the Rex repository. In the version
    # table, the lines after the " *** " (installed) line name its sources
    # (the repository, then /var/lib/dpkg/status).
    if apt-cache policy rex 2>/dev/null | grep -A2 '^ \*\*\* ' | grep -q 'pkgs.superlogical.com/rex/apt'; then
        echo "  OK: installed rex comes from pkgs.superlogical.com"
    else
        echo "FAIL: installed rex does not come from pkgs.superlogical.com"
        apt-cache policy rex 2>&1 | sed 's/^/      /'
        FAIL=$((FAIL + 1))
    fi
fi

# --- Summary ---
echo ""
echo "==> Tool check summary: ${tool_count} tools, $FAIL failures, $WARN warnings"

if [ "$FAIL" -gt 0 ]; then
    echo "FAILED"
    exit 1
fi

echo "All tool checks passed"
