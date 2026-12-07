#!/bin/bash
# Apply the tomei manifests in ~/.config/tomei.
#
# Called by .chezmoiscripts/run_onchange_after_01-apply-tomei.sh.tmpl (no
# arguments) and by `make update` (--update-all). Extra arguments are passed
# to `tomei apply`.
set -euo pipefail

TOMEI_DIR="${HOME}/.config/tomei"

if ! command -v tomei &>/dev/null; then
    echo "WARN: tomei not found, skipping"
    exit 0
fi

if [ ! -d "$TOMEI_DIR" ]; then
    echo "WARN: $TOMEI_DIR not found, skipping"
    exit 0
fi

# tomei apply needs state.json; init creates it on a new machine and does
# nothing once it exists.
tomei init --yes
tomei validate "$TOMEI_DIR"

if [ "$(uname -s)" = "Darwin" ]; then
    # darwin: CI では --system を付けない。macOS runner は Homebrew が pre-install 済みで、
    # CI で formula を入れ直すのは重く不要なため privileged リソースはスキップする。
    # 実機 bootstrap (CI 以外) では --system で Homebrew/brewTools を適用する。
    if [ -n "${CI:-}" ]; then
        TOMEI_APPLY_FLAGS=""
    else
        TOMEI_APPLY_FLAGS="--system"
    fi
else
    # linux: 常に --system。apt SystemPackage (base/build/bpf/... の各 SystemPackageSet)
    # は sudo を使うが、CI コンテナ/ランナーでは sudo が passwordless なので非対話で通り、
    # テストが実際の SystemPackage 導入フローを検証できる。
    TOMEI_APPLY_FLAGS="--system"
fi

if [ "${SKIP_TOMEI_APPLY:-}" = "true" ]; then
    echo "Skipping tomei apply (SKIP_TOMEI_APPLY=true)"
    exit 0
fi

# --sync: refresh the cached aqua-registry ref to the latest before
# resolving packages. tomei pins the registry ref in its state at first
# `tomei init` and never re-syncs it on its own, so a machine whose state
# predates a newly-added registry package (e.g. herdrdev/herdr) fails
# with "package not found" until synced.
# --sync also re-resolves tools declared with version "latest" (exact pins
# stay as they are). Since tomei v0.3.0, a latest tool built by a floating
# runtime (e.g. cargo-binstall on rust "stable") is held back with a notice
# instead of being rebuilt against the old toolchain, and a failed refresh
# of an installed tool keeps the previous version without failing the run.
# Runtimes themselves are only updated with --update-runtimes/--update-all
# (`make update`).
# shellcheck disable=SC2086 # TOMEI_APPLY_FLAGS is empty or one flag.
if ! tomei apply --sync --yes ${TOMEI_APPLY_FLAGS} "$@" "$TOMEI_DIR"; then
    echo "ERROR: tomei apply failed"
    echo "==> Failed resources:"
    tomei logs --no-color
    # Show detailed logs for each failed resource
    for res in $(tomei logs --no-color 2>/dev/null | grep -oE '[A-Z][a-z]+/[^ ]+'); do
        echo "==> Log: $res"
        tomei logs --no-color "$res" 2>/dev/null || true
    done
    exit 1
fi
echo "tomei apply completed"
