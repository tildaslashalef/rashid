# Makes zsh say where each command starts and ends (OSC 133), as fish does.
#
# Rashid starts zsh with ZDOTDIR here, so zsh reads this file first. It gives
# ZDOTDIR back at once and reads the user's own .zshenv; zsh then goes on with
# the user's other files as always. Settings, Terminal turns it off.

if [[ -n "${RASHID_ZDOTDIR+set}" ]]; then
    builtin export ZDOTDIR="$RASHID_ZDOTDIR"
    builtin unset RASHID_ZDOTDIR
else
    builtin unset ZDOTDIR
fi

{
    [[ ! -r "${ZDOTDIR-$HOME}/.zshenv" ]] || builtin source "${ZDOTDIR-$HOME}/.zshenv"
} always {
    if [[ -o interactive ]]; then
        # At the first prompt, once everything of the user's has been read.
        _rashid_start() {
            builtin local code=$? hook
            builtin emulate -L zsh
            precmd_functions=(${precmd_functions:#_rashid_start})
            builtin unfunction _rashid_start
            # Something marks them already.
            [[ "$PS1" == *'133;'* ]] && return code
            for hook in $precmd_functions $preexec_functions; do
                [[ "${functions[$hook]-}" == *'133;'* ]] && return code
            done

            builtin typeset -g _rashid_runs=

            # The first of all, to end the output before anything else prints.
            _rashid_end() {
                builtin local code=$?
                [[ -z "$_rashid_runs" ]] || builtin print -rn -- $'\e]133;D;'$code$'\a'
                _rashid_runs=
                builtin return code
            }

            # The last, after a theme has made the prompt anew.
            _rashid_prompt() {
                builtin local code=$?
                [[ "$PS1" == *$'\e]133;B'* ]] || PS1=$'%{\e]133;A\a%}'"$PS1"$'%{\e]133;B\a%}'
                builtin return code
            }

            # With the command itself, whatever the prompt draws beside it.
            _rashid_run() {
                builtin emulate -L zsh
                builtin local text=$1
                text=${text//\%/%25}
                text=${text//;/%3B}
                text=${text//$'\n'/%0A}
                text=${text//$'\t'/%09}
                text=${text//[[:cntrl:]]/ }
                _rashid_runs=1
                builtin print -rn -- $'\e]133;C;cmdline_url='$text$'\a'
            }

            precmd_functions=(_rashid_end $precmd_functions _rashid_prompt)
            preexec_functions+=(_rashid_run)
            # What comes after this one in the list still runs before the first
            # prompt, and what is scheduled runs after that.
            _rashid_prompt
            builtin zmodload zsh/sched 2>/dev/null && sched +0 _rashid_prompt
            builtin return code
        }
        builtin typeset -ga precmd_functions preexec_functions
        precmd_functions+=(_rashid_start)
    fi
}
