package tomei

import (
	"strings"

	"tomei.terassyi.net/presets/aqua"
)

// Override the builtin "aqua" installer to enable the minimumReleaseAge
// supply-chain gate: refuse to install any aqua-fetched tool whose upstream
// release is younger than 1 week, giving the community time to flag a
// compromised release. Applies to every aqua-installed tool (cliTools,
// k8sTools, crane, pwru, ffmpeg, ...). The override MUST keep type: "download".
aquaInstaller: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Installer"
	metadata: name: "aqua"
	spec: {
		type:              "download"
		minimumReleaseAge: "168h"
	}
}

cliTools: aqua.#AquaToolSet & {
	metadata: name: "cli-tools"
	spec: tools: {
		rg: {package: "BurntSushi/ripgrep", version: "15.2.0"}
		fd: {package: "sharkdp/fd", version: "v10.5.0"}
		jq: {package: "jqlang/jq", version: "1.8.2"}
		bat: {package: "sharkdp/bat", version: "v0.26.1"}
		delta: {package: "dandavison/delta", version: "0.20.1"}
		zellij: {package: "zellij-org/zellij", version: "v0.45.1"}
		just: {package: "casey/just", version: "1.59.0"}
		gh: {package: "cli/cli", version: "v2.102.0"}
		zoxide: {package: "ajeetdsouza/zoxide", version: "v0.10.0"}
		gitui: {package: "gitui-org/gitui", version: "v0.28.1"}
		sk: {package: "skim-rs/skim", version: "v5.7.4"}
		starship: {package: "starship/starship", version: "v1.27.0"}
		hugo: {package: "gohugoio/hugo", version: "v0.168.0"}
		"golangci-lint": {package: "golangci/golangci-lint", version: "v2.15.0"}
		task: {package: "go-task/task", version: "v3.54.0"}
		age: {package: "FiloSottile/age", version: "v1.3.2"}
		// d2: diagram scripting language (renders .d2 to SVG for docs).
		d2: {package: "d2lang/d2", version: "v0.9.0"}
		// shellcheck: static analysis for shell scripts (hooks, CI steps).
		shellcheck: {package: "koalaman/shellcheck", version: "v0.11.0"}
		cloudflared: {package: "cloudflare/cloudflared", version: "2026.10.1"}
		// tree-sitter CLI for nvim-treesitter's `main` branch (generates and
		// compiles parsers; needed wherever neovim runs). The aqua registry asset
		// is a bare `.gz` single binary stored without an exec bit; tomei extracts
		// bare gz (#272), sets the exec bit (#273), and (v0.2.2) places it under
		// the registry files[].src name (#281), so the plain aqua path works.
		"tree-sitter": {package: "tree-sitter/tree-sitter", version: "v0.27.1"}
		// herdr: agent-aware terminal multiplexer (tmux/zellij-like panes + AI
		// coding-agent state in a sidebar). Binary name matches the key.
		// The repo was transferred ogulcancelik/herdr -> herdrdev/herdr and the
		// aqua registry moved the package accordingly (aquaproj/aqua-registry
		// #57930, 2026-07-30); the old name resolves to "package not found".
		herdr: {package: "herdrdev/herdr", version: "v0.9.5"}
	}
}

// aqua CLI itself, for standalone use outside tomei (tomei's builtin "aqua"
// installer only consumes the registry and does not provide the binary).
// aqua is not registered in its own registry, so install via explicit
// GitHub release download with checksum verification.
aquaCli: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: name: "aqua"
	spec: {
		installerRef: "download"
		version:      "2.64.0"
		source: {
			url: "https://github.com/aquaproj/aqua/releases/download/v\(spec.version)/aqua_\(_os)_\(_arch).tar.gz"
			checksum: url: "https://github.com/aquaproj/aqua/releases/download/v\(spec.version)/aqua_\(spec.version)_checksums.txt"
		}
	}
}

claudeCode: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: name: "claude"
	spec: {
		version: "latest"
		commands: {
			install: ["curl -fsSL https://claude.ai/install.sh | bash"]
			update: ["claude update"]
			check: ["claude --version"]
			remove: ["rm -f ~/.local/bin/claude"]
		}
	}
}

// Google Antigravity CLI (binary: agy), installed via the official curl
// script into ~/.local/bin. It self-updates in the background, so there is
// no update command. Replaces the former @google/gemini-cli (pnpm) tool.
antigravityCli: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "agy"
		description: "Google Antigravity CLI"
	}
	spec: {
		version: "latest"
		commands: {
			install: ["curl -fsSL https://antigravity.google/cli/install.sh | bash"]
			check: ["command -v agy"]
			remove: ["rm -f ~/.local/bin/agy"]
		}
	}
}

// tsh: Teleport client CLI. The aqua registry entry (gravitational/teleport)
// is type "http" — assets are served from cdn.teleport.dev, not GitHub
// releases — which tomei's aqua installer cannot consume, so extract tsh from
// the official release tarball instead. The tarball is the full teleport
// distribution; only the tsh part is extracted.
//
// The layout differs per OS: linux ships a bare `teleport/tsh` binary, while
// darwin ships a signed app bundle `teleport/tsh.app` (no `teleport/tsh`).
// Touch ID and VNet rely on that bundle, so keep it intact under
// ~/.local/share/teleport and symlink the executable into ~/.local/bin, which
// is how Teleport documents the macOS tarball install.
//
// The check greps the pinned version so bumping spec.version here drives a
// reinstall.
tsh: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "tsh"
		description: "Teleport client CLI"
	}
	spec: {
		version: "18.8.2"
		_url:    "https://cdn.teleport.dev/teleport-v\(spec.version)-\(_os)-\(_arch)-bin.tar.gz"
		_installMap: {
			linux:  "mkdir -p ~/.local/bin && curl -fsSL \(_url) | tar -xz -C ~/.local/bin --strip-components=1 teleport/tsh"
			darwin: "mkdir -p ~/.local/bin ~/.local/share/teleport && curl -fsSL \(_url) | tar -xz -C ~/.local/share/teleport --strip-components=1 teleport/tsh.app && ln -sf ~/.local/share/teleport/tsh.app/Contents/MacOS/tsh ~/.local/bin/tsh"
		}
		_removeMap: {
			linux:  "rm -f ~/.local/bin/tsh"
			darwin: "rm -f ~/.local/bin/tsh && rm -rf ~/.local/share/teleport/tsh.app"
		}
		_install: _installMap[_os]
		commands: {
			install: [_install]
			update: [_install]
			check: ["tsh version 2>/dev/null | grep -q 'v\(spec.version)'"]
			remove: [_removeMap[_os]]
		}
	}
}

k8sTools: aqua.#AquaToolSet & {
	metadata: name: "k8s-tools"
	spec: tools: {
		kubectl: {package: "kubernetes/kubernetes/kubectl", version: "v1.37.1"}
		helm: {package: "helm/helm", version: "v4.3.1"}
		kind: {package: "kubernetes-sigs/kind", version: "v0.33.0"}
		kustomize: {package: "kubernetes-sigs/kustomize", version: "v5.8.3"}
		stern: {package: "stern/stern", version: "v1.34.0"}
		cosign: {package: "sigstore/cosign", version: "v3.1.3"}
		cilium: {package: "cilium/cilium-cli", version: "v0.20.1"}
		hubble: {package: "cilium/hubble", version: "v1.20.2"}
	}
}

// krew: kubectl plugin manager installed via aqua with binaryName override
krew: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: name: "krew"
	spec: {
		installerRef: "aqua"
		version:      "v0.5.0"
		package: {
			owner: "kubernetes-sigs"
			repo:  "krew"
		}
		binaryName: "kubectl-krew"
	}
}

// krew delegation Installer — declares binDir for PATH inclusion
krewInstaller: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Installer"
	metadata: name: "krew"
	spec: {
		type:    "delegation"
		toolRef: "krew"
		dependsOn: ["kubectl"]
		binDir: "~/.krew/bin"
		commands: {
			install: ["kubectl krew install {{.Package}}"]
			check: ["kubectl krew list 2>/dev/null | grep -q ^{{.Name}}$"]
			remove: ["kubectl krew uninstall {{.Name}}"]
		}
	}
}

// mft krew custom index — required for installing mft plugin
mftIndex: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "InstallerRepository"
	metadata: name: "mft"
	spec: {
		installerRef: "krew"
		source: {
			type: "delegation"
			url:  "https://github.com/chez-shanpu/kubectl-mft.git"
			commands: {
				install: ["kubectl krew index add mft https://github.com/chez-shanpu/kubectl-mft.git"]
				check: ["kubectl krew index list 2>/dev/null | grep -q ^mft"]
				remove: ["kubectl krew index remove mft"]
			}
		}
	}
}

// kubectl-mft: manage Kubernetes manifests as OCI artifacts (via krew)
kubectlMft: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "mft"
		description: "Manage Kubernetes manifests as OCI artifacts"
	}
	spec: {
		installerRef:  "krew"
		repositoryRef: "mft"
		version:       "v0.5.0"
		package: name: "mft/mft"
	}
}

// crane: container registry CLI (aqua package includes crane and gcrane)
crane: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: name: "crane"
	spec: {
		installerRef: "aqua"
		version:      "v0.22.1"
		package:      "google/go-containerregistry"
		binaryName:   "crane"
	}
}

// The three bytecodealliance tools below name their assets with the Rust-style
// target words rather than tomei's platform values (see _unameArchMap /
// _macosOSMap in tomei_platform.cue). Their archives wrap everything in a single
// top-level directory, which tomei's placer walks recursively (placer.go
// findBinary), so no strip handling is needed here.

// wasmtime: WebAssembly runtime
wasmtime: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "wasmtime"
		description: "Standalone WebAssembly runtime"
	}
	spec: {
		installerRef: "download"
		version:      "v47.0.2"
		source: {
			// wasmtime keeps the leading v in the asset name; the sibling repos below do not.
			url:         "https://github.com/bytecodealliance/wasmtime/releases/download/\(spec.version)/wasmtime-\(spec.version)-\(_unameArchMap[_arch])-\(_macosOSMap[_os]).tar.xz"
			archiveType: "tar.xz"
		}
	}
}

// wasm-tools: WebAssembly & Component Model CLI tooling
wasmTools: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "wasm-tools"
		description: "CLI tooling for WebAssembly & Component Model"
	}
	spec: {
		installerRef: "download"
		version:      "v1.254.0"
		source: {
			url:         "https://github.com/bytecodealliance/wasm-tools/releases/download/\(spec.version)/wasm-tools-\(strings.TrimPrefix(spec.version, "v"))-\(_unameArchMap[_arch])-\(_macosOSMap[_os]).tar.gz"
			archiveType: "tar.gz"
		}
	}
}

// wit-bindgen: WIT binding generator
witBindgen: {
	apiVersion: "tomei.terassyi.net/v1beta1"
	kind:       "Tool"
	metadata: {
		name:        "wit-bindgen"
		description: "WIT binding generator for WebAssembly"
	}
	spec: {
		installerRef: "download"
		version:      "v0.60.0"
		source: {
			url:         "https://github.com/bytecodealliance/wit-bindgen/releases/download/\(spec.version)/wit-bindgen-\(strings.TrimPrefix(spec.version, "v"))-\(_unameArchMap[_arch])-\(_macosOSMap[_os]).tar.gz"
			archiveType: "tar.gz"
		}
	}
}
