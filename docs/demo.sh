#!/usr/bin/env bash
# Plays the README demo without typing: tmux sends the keystrokes while you record the terminal.
#
# Run it from a project that already works with `agent-sandbox`, on a branch that does not exist on GitHub yet, in a terminal
# of 120x26 characters, for example:
#   ghostty --window-width=120 --window-height=26 --font-size=16 --window-decoration=false --background-opacity=1
# Before the first recording, run `claude --model haiku --permission-mode bypassPermissions` once in the sandbox, so its
# one-time bypass-permissions and folder-trust questions are answered.
# Start the screen recording, run `docs/demo.sh`, stop the recording when the window closes, then convert it:
#   ffmpeg -ss 3 -i recording.webm -vf "fps=12,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" docs/demo.gif
set -euo pipefail

session=agent-sandbox-demo

drive() { tmux -L "$session" "$@"; }

screen() { drive capture-pane -pJ -t "$session:demo"; }

wait_for() {
    local text="$1" seconds="$2" i
    for ((i = 0; i < seconds; i++)); do
        if [[ "$(screen)" == *"$text"* ]]; then return 0; fi
        sleep 1
    done
    echo "timed out after ${seconds}s waiting for '$text'; the screen shows:" >&2
    screen >&2
    return 1
}

type_line() {
    local text="$1" i char
    for ((i = 0; i < ${#text}; i++)); do
        char="${text:i:1}"
        if [[ "$char" == ";" ]]; then char='\;'; fi
        drive send-keys -t "$session:demo" -l -- "$char"
        sleep 0.035
    done
    drive send-keys -t "$session:demo" Enter
}

beat() {
    type_line "$1"
    sleep "${2:-2}"
}

if tmux has-session -t sandbox 2>/dev/null; then
    echo "a tmux session named 'sandbox' exists; the demo creates one" >&2
    exit 1
fi

drive kill-session -t "$session" 2>/dev/null || true
drive new-session -d -s "$session" -n demo -x 120 -y 26 -c "$PWD" "env -u TMUX PS1='\$ ' bash --norc -i"
drive set-option -t "$session" status off

(
    sleep 2
    beat "# on the host, in the project"
    beat "uname -r"
    beat "tmux new -s sandbox"
    beat "agent-sandbox" 1
    wait_for "appuser@" 300
    sleep 2
    beat "# a microVM: its own kernel"
    beat "uname -r"
    beat "tmux new -s work"
    beat "PS1='\$ '" 1
    beat "# the token is a placeholder; the proxy swaps in the real one"
    beat "echo \$GH_TOKEN"
    beat "# only allowlisted hosts are reachable"
    beat "curl -sS -o /dev/null -w '%{http_code}\n' https://api.github.com"
    beat "curl -sS -o /dev/null -w '%{http_code}\n' https://example.com" 3
    beat "# claude works unattended: the network and the mounts are the boundary" 1
    beat "claude --model haiku --permission-mode bypassPermissions" 12
    type_line "add a blank line to the README, commit it and publish it with push-signed"
    wait_for "signed by GitHub" 900
    sleep 6
    beat "/exit" 3
    beat "tmux detach"
    beat "tmux ls" 3
    beat "exit" 8
    beat "exit" 3
    drive kill-session -t "$session"
) &

exec tmux -L "$session" attach -t "$session"
