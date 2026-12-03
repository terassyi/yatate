function claude --wraps claude --description 'Run Claude Code with gh-shim first in PATH'
    # Claude Code takes the PATH of its Bash tool from its own process, so everything it runs,
    # and only that, gets the shim. The shim picks a fine-grained token per owner.
    set -lx PATH $HOME/.local/share/gh-shim/bin $PATH
    command claude $argv
end
