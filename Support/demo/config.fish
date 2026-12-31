# The shell in the README's demo: nothing of the user's own.
set -g fish_greeting
set -gx GIT_PAGER cat
set -gx BAT_STYLE plain
set -gx BAT_THEME ansi
set -gx BAT_PAGER ''
set -g fish_autosuggestion_enabled 0
function fish_prompt
    printf '%s%s %s❯%s ' (set_color cyan) (path basename $PWD) (set_color --bold green) (set_color normal)
end
# The program alone: the folder is beside it already.
function fish_title
    set -q argv[1]; and string split -f1 ' ' -- $argv[1]; or echo fish
end
cd /tmp/rosetta
clear
