#!/bin/bash
# Test of the chats that come back after a restart (2.35.0): the real watchdog in a separate HOME, a separate tmux server and a fake claude.
# Run: tests/reopen-chats.sh [path/to/setup-claude-service.sh]   (about 50 s, needs tmux and internet for the watchdog's API check)
SRC=$(cd "$(dirname "${1:-$0}")" && pwd)/$([ -n "${1:-}" ] && basename "$1" || echo ../setup-claude-service.sh); B=$(mktemp -d /tmp/reopentest.XXXXXX); FAIL=0
H=$B/home; L=reopentest$$; RT=$(command -v tmux); mkdir -p "$H"/{.local/bin,.claude/state,.claude/logs,.claude/sessions,.claude/projects/w,work}
python3 -I - "$SRC" "$H" <<'PY'
import sys
s=open(sys.argv[1]).read(); h=sys.argv[2]
def cut(mark, to, f=lambda t: t):
    i=s.index(mark); i=s.index('\n',i)+1; open(h+to,'w').write(f(s[i:s.index('\nEOF\n',i)+1]))
cut('cat > "$TARGET_DIR/open-chats.py.new"','/.claude/open-chats.py')
cut('cat > "$TARGET_DIR/inbox-services.sh.new"','/.claude/inbox-services.sh')
cut('cat > "$HOME/.local/bin/claude-bootstrap.sh.new"','/.local/bin/claude-bootstrap.sh',lambda t:t.replace('CHECK_EVERY=60 ','CHECK_EVERY=1 '))
PY
printf '#!/bin/bash\nexec %s -L %s "$@"\n' "$RT" "$L" > "$H/.local/bin/tmux"
cat > "$H/.local/bin/claude" <<'C'
#!/bin/bash
case "$1" in --version) echo 2.1; exit;; auth) echo '{"loggedIn": true}'; exit;; esac
reg() { printf '{"pid":%s,"sessionId":"%s","cwd":"%s","status":"idle","startedAt":%s,"bridgeSessionId":%s%s}' "$1" "$2" "$HOME/work" "$(date +%s)000" "$3" "${4:+,\"promptedAt\":$4}" > "$HOME/.claude/sessions/$1.json"; }
if [ "$1" = remote-control ]; then   # the server: starts the chats listed in the file "serve" (id, minutes since the last message)
    echo start >> "$HOME/servers"
    while read -r id min; do sleep 600 & reg $! "$id" '"x"' $(( ($(date +%s) - min * 60) * 1000 )); done < "$HOME/serve"; : > "$HOME/serve"
    trap 'kill $(jobs -p); exit' TERM HUP; sleep 600 & wait; exit
fi
echo "$*" >> "$HOME/resumed"; [ "$1" = --resume ] || { reg $$ "$INBOXID" '"x"' "$(date +%s)000"; exec sleep 600; }
echo "/remote-control is active"; echo "Resume this conversation?"; echo "❯ 1. Resume"; read -r _; clear; echo "$2" >> "$HOME/confirmed"; reg $$ "$2" '"y"'
while sleep 0.3; do [ -e "$HOME/archive-$2" ] && { echo "Remote Control disconnected · this session was ended or archived from another device"; reg $$ "$2" null; }; done
C
chmod +x "$H/.local/bin/"*
printf 'USE_CLAUDE="yes"\nUSE_ANTIGRAVITY="no"\nCLAUDE_MODE="server"\nCLAUDE_NAME="t"\nWORK_DIR="%s/work"\nINBOX_WATCH="no"\nSHARED_AI_DIRS="no"\nREOPEN_CHATS="3"\nREOPEN_HOURS="24"\nCLAUDE_PERMISSION_MODE=""\n' "$H" > "$H/.claude/service.env"
ok() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; FAIL=1; fi; }
id() { printf '0000000%s-1111-2222-3333-444444444444' "$1"; }
up() { (cd "$H" || exit; env -u TMUX -u TMUX_PANE HOME="$H" PATH="$H/.local/bin:$PATH" REOPEN_STEP=0.3 REOPEN_MIN_MB=0 bash "$H/.local/bin/claude-bootstrap.sh" >/dev/null 2>&1 &); }
down() { pkill -9 -f "^bash $H/.local/bin/claude-bootstrap.sh"; "$RT" -L "$L" kill-server 2>/dev/null; pkill -f "$H/" ; rm -f "$H"/.claude/sessions/*; }
trap 'down; rm -rf "$B"' EXIT
wait_for() { local i; for i in $(seq 60); do eval "$1" && return; sleep 0.25; done; }
wins() { "$RT" -L "$L" list-windows -t claude-service -F '#W' | grep -c '^reopen-'; }
listed() { grep -c '"id"' "$H/.claude/state/open-chats.json"; }

for n in 1 2 3 4 5 6; do printf '{"type":"user","message":{"content":"<x>skip</x>"}}\n{"type":"user","permissionMode":"auto","message":{"content":[{"type":"text","text":"- chat %s it'"'"'s $(touch bad)"}]}}\n' $n > "$H/.claude/projects/w/$(id $n).jsonl"; done
{ echo "$(id 1) 10"; echo "$(id 2) 30"; echo "$(id 3) 60"; echo "$(id 4) 90"; echo "$(id 5) 2000"; } > "$H/serve"
up; wait_for '[ "$(listed 2>/dev/null)" = 5 ]'; ok "open chats are remembered" "$(listed)" 5
"$RT" -L "$L" new-window -d -t claude-service -n inbox-1 "env HOME=$H INBOXID=$(id 6) $H/.local/bin/claude inbox"
p=$(grep -l "$(id 2)" "$H"/.claude/sessions/*.json); kill "$(basename "$p" .json)"; rm "$p"   # archived in the app: the server ends that chat
wait_for '[ "$(listed)" = 4 ]'; sleep 1; ok "archived chat and inbox chat are not in the list" "$(listed) $(grep -c "$(id 2)\|$(id 6)" "$H/.claude/state/open-chats.json")" "4 0"
down; : > "$H/resumed"; : > "$H/confirmed"; up; wait_for '[ "$(wc -l < "$H/confirmed")" = 3 ]'; sleep 1
ok "reopened: open ones of the last 24 h, newest first" "$(cut -c10-17 "$H/resumed" | tr '\n' ' ')" "00000001 00000003 00000004 "
ok "resume question confirmed once each" "$(wc -l < "$H/confirmed" | tr -d ' ')" 3
ok "name and permission mode" "$(head -1 "$H/resumed")" "--resume $(id 1) --permission-mode auto --remote-control chat 1 it's \$(touch bad) (reopened)"
wait_for '! grep -q "$(id 5)" "$H/.claude/state/open-chats.json"'; touch "$H/archive-$(id 1)"; wait_for '[ "$(wins)" = 2 ]'; sleep 1
ok "window of an archived reopened chat is closed" "$(wins) $(listed)" "2 2"
s=$(wc -l < "$H/servers"); "$RT" -L "$L" list-panes -s -t claude-service -F '#{pane_pid} #W' | grep -v reopen- | cut -d' ' -f1 | xargs kill; wait_for '[ "$(wc -l < "$H/servers")" -gt "$s" ]'; sleep 2
ok "only the server ended: started again, reopened chats stay" "$(( $(wc -l < "$H/servers") - s )) $(wins) $(wc -l < "$H/resumed" | tr -d ' ')" "1 2 3"
down; : > "$H/resumed"; up; wait_for '[ "$(wc -l < "$H/resumed")" = 2 ]'; sleep 2
ok "second restart: they come back again, the archived one does not" "$(cut -c10-17 "$H/resumed" | tr '\n' ' ')" "00000003 00000004 "
sleep 2; down; : > "$H/resumed"; sed -i.bak 's/^REOPEN_CHATS=.*/REOPEN_CHATS="0"/' "$H/.claude/service.env"; s=$(wc -l < "$H/servers"); up; wait_for '[ "$(wc -l < "$H/servers")" -gt "$s" ]'; sleep 7
ok "REOPEN_CHATS=0: nothing is reopened" "$(wc -l < "$H/resumed" | tr -d ' ')" 0
[ ! -e "$H/work/bad" ] && [ ! -e "$H/bad" ]; ok "text of a chat is never run as a command" $? 0
[ $FAIL = 0 ] && echo "all ok" || { tail -40 "$H/.claude/logs/daemon.log"; exit 1; }
