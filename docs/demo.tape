# Records docs/demo.gif. From a project set up for agent-sandbox, on a branch other than the default: vhs docs/demo.tape
Output docs/demo.gif

Set Shell "bash"
Set FontSize 16
Set Width 960
Set Height 540
Set Padding 16
Set Theme "Dracula"
Set TypingSpeed 35ms
Set Framerate 15

Hide
Type "export PS1='$ '"
Enter
Type "clear"
Enter
Show

Type "# the host"
Enter
Type "uname -r"
Enter
Sleep 1500ms

# starting the sandbox is not part of the recording
Hide
Type "agent-sandbox"
Enter
Wait@300s /appuser@/
Type `code() { curl -sS -m 10 -o /dev/null -w '%{http_code}' "$1"; echo; }`
Enter
Type "clear"
Enter
Show

Type "# a microVM: its own kernel"
Enter
Type "uname -r"
Enter
Sleep 1500ms

Type "# the token is a placeholder; the proxy swaps in the real one"
Enter
Type "echo $GH_TOKEN"
Enter
Sleep 1500ms

Type "# only allowlisted hosts are reachable"
Enter
Type "code https://api.github.com"
Enter
Sleep 2s
Type "code https://example.com"
Enter
Sleep 3s

Type "# a change from a prompt, published as a signed commit"
Enter
Type@10ms "claude -p --permission-mode bypassPermissions 'add a blank line to the README, commit it and publish it with push-signed'"
Enter
# the agent's run is not part of the recording; its output is
Hide
Wait+Screen@600s /signed by GitHub/
Show
Sleep 6s
