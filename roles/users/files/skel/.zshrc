# ~/.zshrc: read by zsh(1) for interactive shells. A plain setup close to
# ~/.bashrc, for an account without the dotfiles. The dotfiles replace it.

# PATH ---------------------------------------------------------------
# zsh does not read ~/.profile, which adds these for bash.
typeset -U path
[ -d "${HOME}/bin" ] && path=("${HOME}/bin" $path)
[ -d "${HOME}/.local/bin" ] && path=("${HOME}/.local/bin" $path)
export PATH

# History ------------------------------------------------------------
HISTFILE="${HOME}/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
# Every open terminal shares one history, saved with the time of each command.
setopt SHARE_HISTORY
# Leave out repeats and lines that start with a space
setopt HIST_IGNORE_DUPS HIST_IGNORE_SPACE

# Completion ---------------------------------------------------------
# -i skips folders another user can write to instead of asking about them.
autoload -Uz compinit && compinit -i
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' # ignore case

# Input --------------------------------------------------------------
bindkey -e                  # Emacs mode
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line
bindkey '^[[3~' delete-char
unsetopt BEEP               # no bell
unsetopt FLOW_CONTROL       # allow ctrl-S for history navigation (with ctrl-R)
unsetopt NOMATCH            # pass a pattern that matches no file on as it is, like bash
unsetopt CLOBBER            # dont inadvertently overwrite files
setopt AUTO_CD              # change to named directory
setopt INTERACTIVE_COMMENTS # allow comments at the prompt

# Aliases ------------------------------------------------------------
[ -f "${HOME}/.aliases" ] && source "${HOME}/.aliases"
[ -f "${HOME}/.aliases.local" ] && source "${HOME}/.aliases.local"

# SSH Agent ----------------------------------------------------------
# The same agent ~/.bashrc uses, shared by every terminal. Skipped when the
# session came in with a forwarded agent.
SSH_ENV="${HOME}/.ssh/agent.env"
if [ -z "$SSH_AUTH_SOCK" ] && [ -d "${HOME}/.ssh" ]; then
    [ -f "$SSH_ENV" ] && source "$SSH_ENV" > /dev/null
    if [ -z "$SSH_AGENT_PID" ] || ! kill -0 "$SSH_AGENT_PID" 2>/dev/null; then
        (umask 077; ssh-agent -s >| "$SSH_ENV")
        source "$SSH_ENV" > /dev/null
    fi
    ssh-add -l > /dev/null 2>&1 || ssh-add > /dev/null 2>&1
fi

# Set the default editor ---------------------------------------------
export EDITOR=vim
export VISUAL=vim
export LESS=-R

# Command Not Found --------------------------------------------------
# Suggests the package a missing command is in, where Ubuntu's helper is installed
[ -f /etc/zsh_command_not_found ] && source /etc/zsh_command_not_found

# Prompt -------------------------------------------------------------
# Root gets a red prompt, everyone else gets a green one, as in ~/.bashrc.
PROMPT='
%F{magenta}%D{%Y-%m-%d %H:%M:%S} %F{red}|%f Jobs:%j %F{red}| %(!.%F{red}.%F{green})%n@%M %(?..%F{red}| ($?=%?%))
%(!.%F{red}.%F{cyan})%~%f%(!.#.$) '

# Load local zshrc if it exists.
[ -f "${HOME}/.zshrc.local" ] && source "${HOME}/.zshrc.local"
