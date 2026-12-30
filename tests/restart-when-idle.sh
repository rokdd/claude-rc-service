#!/bin/bash
# Test of the restart that waits until no session is in use (2.34.0): separate HOME, fake tmux/systemctl, nothing real is touched.
# Run: tests/restart-when-idle.sh [path/to/setup-claude-service.sh]   (about 25 s; SLOW=1 also tests the latest time, 1 min more)
SRC=$(cd "$(dirname "${1:-$0}")" && pwd)/$([ -n "${1:-}" ] && basename "$1" || echo ../setup-claude-service.sh); B=$(mktemp -d /tmp/idletest.XXXXXX); FAIL=0
H=$B/home; mkdir -p "$H"/{.local/bin,.claude/state,.claude/logs,.claude/sessions}; C=$H/.local/bin/claude-service
python3 -I - "$SRC" > "$C" <<'PY'
import sys
s=open(sys.argv[1]).read(); i=s.index('cat > "$HOME/.local/bin/claude-service.new"'); i=s.index('\n',i)+1; print(s[i:s.index('\nEOF\n',i)])
PY
chmod +x "$C"; : > "$H/.claude/inbox-services.sh"
printf '#!/bin/bash\ncase "$1 $*" in list-panes*) cat %s/pane 2>/dev/null;; list-windows*) cat %s/agywin 2>/dev/null;; esac\n' "$B" "$B" > "$H/.local/bin/tmux"
printf '#!/bin/bash\n[ "$2" = restart ] && echo restarted >> %s/restarts; exit 0\n' "$B" > "$H/.local/bin/systemctl"
printf '#!/bin/bash\nwhile [[ "$1" == -* ]]; do shift; done; "$@" >/dev/null 2>&1 &\n' > "$H/.local/bin/systemd-run"
chmod +x "$H/.local/bin/"*
printf 'RESTART_IDLE_MINUTES="30"\nRESTART_LATEST="04:30"\nUSE_CLAUDE="yes"\nUSE_ANTIGRAVITY="no"\n' > "$H/.claude/service.env"
run() { env -u TMUX -u TMUX_PANE HOME="$H" RESTART_WAIT_STEP=1 OSTYPE=linux-gnu bash "$C" "$@"; }
ok() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; FAIL=1; fi; }
n() { cat "$B/restarts" 2>/dev/null | wc -l | tr -d ' '; }
state() { printf '{"pid":%s,"name":"s1","status":"%s","statusUpdatedAt":%s}' "$S" "$1" "$(( ($(date +%s) - $2 * 60) * 1000 ))" > "$H/.claude/sessions/$S.json"; }
inuse() { run status 2>/dev/null | grep -c 'in use:'; }
bash -c 'exec -a claude-fake sleep 300' & S=$!; echo $S > "$B/pane"

state busy 90; run restart --when-idle >/dev/null; sleep 3
ok "working session: no restart" "$(n)" 0
ok "status shows the session in use" "$(run status | grep -c 'in use:.*s1: working')" 1
ok "second request does not start a second wait" "$(run restart --when-idle)" "A restart is already waiting."
state idle 5; sleep 3; ok "used 5 min ago: no restart" "$(n)" 0
state waiting 5; sleep 3; ok "asks a question since 5 min: no restart" "$(n)" 0
state idle 45; sleep 3; ok "used 45 min ago: one restart" "$(n)" 1
ok "nothing waiting afterwards" "$(run status | grep -c '^restart:')" 0

rm -f "$B/restarts"; state idle 45; echo "$(date +%s) agy-inbox" > "$B/agywin"; run restart --when-idle >/dev/null; sleep 3
ok "active Antigravity window: no restart" "$(n)" 0
run restart >/dev/null; sleep 3; rm "$B/agywin"; sleep 2
ok "restart by hand: at once, and the wait ends without a second one" "$(n)" 1

rm -f "$B/restarts"; rm "$H/.claude/sessions/$S.json"; kill $S; wait $S 2>/dev/null
bash -c 'bash -c "sleep 300; :" & exec -a claude-fake sleep 300' & S=$!; sleep 0.3; echo $S > "$B/pane"; state idle 45
run restart --when-idle >/dev/null; sleep 3; ok "a command in the background: no restart" "$(n)" 0
pkill -P $S; kill $S; wait $S 2>/dev/null; sleep 3; ok "session closed: restart" "$(n)" 1

rm -f "$B/restarts"; sleep 300 & S=$!; echo $S > "$B/pane"; state busy 0
t=$(date -d '+1 minute' +%H:%M 2>/dev/null || date -v+1M +%H:%M); sed -i.bak "s/^RESTART_LATEST=.*/RESTART_LATEST=\"$t\"/" "$H/.claude/service.env"
if [ "${SLOW:-}" = 1 ]; then run restart --when-idle >/dev/null; sleep 63; ok "latest time reached: restart although in use" "$(n)" 1; fi
kill $S; rm -f "$H/.claude/state/restart-pending"; sleep 1.5; rm -rf "$B"
[ $FAIL = 0 ] && echo "all ok" || exit 1
