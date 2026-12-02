#!/usr/bin/env bash
# Plays the README demo without typing: tmux sends the keystrokes while you record the terminal.
#
#   1. In a throwaway branch of a project with .agent-sandbox/, run `docs/demo.sh prepare` (starts the sandbox off camera).
#   2. Open Ghostty with: ghostty --window-width=120 --window-height=26 --font-size=16 \
#        --window-decoration=false --background-opacity=1
#      and run `docs/demo.sh play` there. Start the Spectacle screen recording on that window first.
#   3. Convert: ffmpeg -i recording.webm -vf "fps=12,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" docs/demo.gif
set -euo pipefail

session=agent-sandbox-demo

screen() { tmux capture-pane -pJ -t "$session:$1"; }

wait_for() {
    local window="$1" text="$2" seconds="$3" i content
    for ((i = 0; i < seconds; i++)); do
        content="$(screen "$window")"
        if [[ "$content" == *"$text"* ]]; then return 0; fi
        if [[ "$content" == *"[exited]"* ]]; then
            echo "$window exited before showing '$text'; its output:" >&2
            echo "$content" >&2
            return 1
        fi
        sleep 1
    done
    echo "timed out after ${seconds}s waiting for '$text' in $window" >&2
    return 1
}

type_line() {
    local window="$1" text="$2" i char
    for ((i = 0; i < ${#text}; i++)); do
        char="${text:i:1}"
        if [[ "$char" == ";" ]]; then char='\;'; fi
        tmux send-keys -t "$session:$window" -l -- "$char"
        sleep 0.035
    done
    tmux send-keys -t "$session:$window" Enter
}

beat() {
    type_line "$1" "$2"
    sleep "${3:-2}"
}

prepare() {
    tmux kill-session -t "$session" 2>/dev/null || true
    tmux new-session -d -s "$session" -n host -x 120 -y 26 -c "$PWD"
    tmux set-option -t "$session" status off
    tmux new-window -t "$session" -n sandbox -c "$PWD" 'agent-sandbox; echo "[exited]"; sleep 3600'
    wait_for sandbox "appuser@" 600
    type_line sandbox "PS1='\$ '"
    type_line host "PS1='\$ '"
    sleep 1
    for window in sandbox host; do
        tmux send-keys -t "$session:$window" C-l
        tmux clear-history -t "$session:$window"
    done
    sleep 1
    echo "ready: run '$0 play' in the recording window"
}

play() {
    tmux has-session -t "$session" 2>/dev/null || {
        echo "run '$0 prepare' first" >&2
        exit 1
    }
    tmux select-window -t "$session:host"
    (
        sleep 2
        beat host "# the host"
        beat host "uname -r"
        tmux select-window -t "$session:sandbox"
        sleep 1
        beat sandbox "# a microVM: its own kernel"
        beat sandbox "uname -r"
        beat sandbox "# the token is a placeholder; the proxy swaps in the real one"
        beat sandbox "echo \$GH_TOKEN"
        beat sandbox "# only allowlisted hosts are reachable"
        beat sandbox "curl -sS -o /dev/null -w '%{http_code}\n' https://api.github.com"
        beat sandbox "curl -sS -o /dev/null -w '%{http_code}\n' https://example.com" 3
        beat sandbox "# a change from a prompt, published as a signed commit" 1
        type_line sandbox "claude -p --model haiku --permission-mode bypassPermissions 'add a blank line to the README, commit and push-signed'"
        wait_for sandbox "signed by GitHub" 900
        sleep 6
        tmux kill-session -t "$session"
    ) &
    exec tmux attach -t "$session"
}

case "${1:-}" in
prepare) prepare ;;
play) play ;;
*)
    echo "usage: $0 prepare|play" >&2
    exit 2
    ;;
esac
