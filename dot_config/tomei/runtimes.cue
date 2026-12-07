package tomei

import (
	gopreset "tomei.terassyi.net/presets/go"
	"tomei.terassyi.net/presets/rust"
	"tomei.terassyi.net/presets/node"
	"tomei.terassyi.net/presets/python"
)

goRuntime: gopreset.#GoRuntime & {
	platform: {os: _os, arch: _arch}
	spec: version: "1.27.3"
}

rustRuntime: rust.#RustRuntime & {
	spec: version: "stable"
}

// node.#PnpmRuntime supports the pnpm 11+ layout since tomei cuemodule v0.3.0
// (terassyi/tomei#304): pnpm, pnpx, node and global bins stay under
// $PNPM_HOME for every pnpm version, so 10.x -> 12.x needs no migration.
pnpmRuntime: node.#PnpmRuntime & {
	spec: version: "12.24.0"
}

uvRuntime: python.#UvRuntime & {
	spec: version: "0.13.1"
}

zigRuntime: {
	let _zigOS = _macosOSMap[_os]
	let _zigArch = _unameArchMap[_arch]

	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Runtime"
	metadata: name: "zig"
	platform: {os: _os, arch: _arch}
	spec: {
		type:    "download"
		version: "0.17.0"
		source: {
			// Zig 0.15+ renamed tarballs to arch-first (zig-<arch>-<os>-<ver>.tar.xz).
			url: "https://ziglang.org/download/{{.Version}}/zig-\(_zigArch)-\(_zigOS)-{{.Version}}.tar.xz"
		}
		binaries: ["zig"]
		// binDir is where tomei links the binaries; it is not templated (only
		// ~ is expanded), so it must not depend on the version.
		binDir: "~/.local/bin"
	}
}

luaRuntime: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Runtime"
	metadata: name: "lua"
	spec: {
		type:    "delegation"
		version: "5.5.1"
		bootstrap: {
			install:
				"""
					set -e
					LUA_PREFIX="${HOME}/.local/share/tomei/runtimes/lua/{{.Version}}"
					TMPDIR="$(mktemp -d)"
					curl -fsSL -o "${TMPDIR}/lua-{{.Version}}.tar.gz" "https://www.lua.org/ftp/lua-{{.Version}}.tar.gz"
					tar zxf "${TMPDIR}/lua-{{.Version}}.tar.gz" -C "${TMPDIR}"
					make -C "${TMPDIR}/lua-{{.Version}}" all INSTALL_TOP="${LUA_PREFIX}"
					make -C "${TMPDIR}/lua-{{.Version}}" install INSTALL_TOP="${LUA_PREFIX}"
					rm -rf "${TMPDIR}"
					"""
			check:  "$HOME/.local/share/tomei/runtimes/lua/\(spec.version)/bin/lua -v"
			remove: "rm -rf $HOME/.local/share/tomei/runtimes/lua/\(spec.version)"
		}
		binaries: ["lua", "luac"]
		binDir:      "~/.local/share/tomei/runtimes/lua/\(spec.version)/bin"
		toolBinPath: "~/.local/share/tomei/runtimes/lua/\(spec.version)/bin"
		env: {
			LUA_HOME: "~/.local/share/tomei/runtimes/lua/\(spec.version)"
		}
	}
}
