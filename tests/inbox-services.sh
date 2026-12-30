#!/bin/bash
# Test of the inbox services: three fake machines (hub, mac, pi) in separate HOME folders; fake tmux/ssh, nothing real is touched.
# Run: tests/inbox-services.sh [path/to/setup-claude-service.sh]   (Linux, about 30 s)
SRC=$(cd "$(dirname "${1:-$0}")" && pwd)/$([ -n "${1:-}" ] && basename "$1" || echo ../setup-claude-service.sh); B=$(mktemp -d /tmp/inboxtest.XXXXXX); FAIL=0
unset TMUX TMUX_PANE
python3 -I - "$SRC" "$B" <<'PY'
import sys,re
s=open(sys.argv[1]).read(); b=sys.argv[2]
def body(start,end='\nEOF\n'):
    i=s.index(start); i=s.index('\n',i)+1; return s[i:s.index(end,i)+1]
open(b+'/lib','w').write(body('cat > "$TARGET_DIR/inbox-services.sh.new"'))
boot=body('cat > "$HOME/.local/bin/claude-bootstrap.sh.new"')
i=boot.index('\nwhile true; do'); 
tail='''
WATCH_LOOP=1
export TMUX_BIN=tmux; TMUX=$(command -v tmux); AGY=agy; CLAUDE=claude
CLAUDE_MODE=server; WORK_DIR="$HOME"; INBOX_WATCH=yes; INBOX_DIR="$HOME/inbox"; INBOX_KEEP_HOURS=24; INBOX_CLOSE_MINUTES=10
. "$ENV_FILE"; eff_agy_mode=server
agy_prepare_settings() { :; }; agy_cli_flags() { :; }; token_prefix() { :; }
tick() { inbox_relay; secret_check; service_sync; { inbox_backend_ready || [ -n "$(service_lines)" ]; } && inbox_check; }
while read -r _ < "$HOME/go"; do tick; echo x > "$HOME/ticked"; done
'''
open(b+'/boot','w').write(boot[:i]+tail)
open(b+'/cli','w').write(body('cat > "$HOME/.local/bin/claude-service.new"'))
PY
put=$(dirname "$SRC")/examples/inbox-put
mk() { local h="$B/$1"; mkdir -p "$h"/{.local/bin,.claude/state,.claude/logs,inbox,bin}
  cp $B/lib "$h/.claude/inbox-services.sh"; cp $B/boot "$h/.local/bin/claude-bootstrap.sh"; cp $B/cli "$h/.local/bin/claude-service"; cp "$put" "$h/bin/inbox-put"
  : > "$h/.claude/state/inbox-seen"
  cat > "$h/.local/bin/tmux" <<X
#!/bin/bash
case "\$1" in has-session) exit 0;; display) case "\$*" in *'#S'*) echo "\${FAKE_S:-claude-service}";; *) echo "\${FAKE_W:-}";; esac;; new-window) echo "\$*" >> $h/sessions;; esac
X
  # fake ssh: last args "put <name>"; the user@host names the machine; the sender comes from \$ME
  cat > "$h/.local/bin/ssh" <<X
#!/bin/bash
while [ "\$1" != put ]; do t="\$1"; shift; done
export HOME=$B/\$t INBOX_DIR=$B/\$t/inbox INBOX_SELF=\$t INBOX_ROUTES=$B/hub/routes SSH_ORIGINAL_COMMAND="\$*"
[ $1 = hub ] && exec $B/\$t/bin/inbox-put
exec $B/\$t/bin/inbox-put $1
X
  chmod +x "$h"/.local/bin/* "$h"/bin/*; mkfifo "$h/go" "$h/ticked"; }
mk hub; mk mac; mk pi
mkdir $B/hub/inbox/{mac,pi}; printf 'mac pi\npi mac\n' > $B/hub/routes
printf 'mac mac\npi pi\n' > $B/hub/.claude/inbox-relay.conf
printf 'USE_CLAUDE=yes\nUSE_ANTIGRAVITY=no\nCLAUDE_NAME=hub\nINBOX_HUB_NAME=hub\n' > $B/hub/.claude/service.env
printf 'USE_CLAUDE=yes\nUSE_ANTIGRAVITY=yes\nCLAUDE_NAME=Mac-Air\nINBOX_SEND_CMD="ssh hub"\n' > $B/mac/.claude/service.env
printf 'USE_CLAUDE=yes\nUSE_ANTIGRAVITY=no\nCLAUDE_NAME=pi\nINBOX_SEND_CMD="ssh hub"\n' > $B/pi/.claude/service.env
cs() { local m=$1; shift; HOME=$B/$m "$B/$m/.local/bin/claude-service" "$@"; }
PIDS=""
for m in hub mac pi; do HOME=$B/$m bash $B/$m/.local/bin/claude-bootstrap.sh & PIDS="$PIDS $!"; done
tick() { for m in "$@"; do echo go > $B/$m/go; read -r _ < $B/$m/ticked; done; }
old() { find $B/*/inbox -type f -newermt '-10 seconds' ! -path '*/.sent/*' -exec touch -d '-20 seconds' {} +; }
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAIL=1; fi; }
cs mac inbox service add aiv --about "local video model" --run 'read -r l; echo "made: $l from $INBOX_FROM"' >/dev/null
cs mac inbox service add bad --run 'echo half; exit 3' >/dev/null
cs mac inbox service add slow --run 'sleep 3; echo slowdone' >/dev/null
cs mac inbox service add quiet --run 'cat > $HOME/quiet.txt' >/dev/null
ok "reserved name refused" '! cs mac inbox service add agy --run x >/dev/null 2>&1'
ok "duplicate refused" '! cs mac inbox service add aiv --run x >/dev/null 2>&1'
sync() { tick mac pi; old; tick hub; old; tick hub; old; tick mac pi; }
sync
ok "pi knows mac:aiv" 'cs pi inbox services | grep -q "mac:aiv .*local video model"'
ok "pi sees default" 'cs pi inbox services mac | grep -q "mac:claude.*default"'
ok "commands not shared" '! grep -rq "made:" $B/hub $B/pi --include="*" -s --exclude-dir=.local'
ok "hub machines list" 'cs hub inbox machines | grep -q "mac .*aiv"'
ok "no session for lists" '[ ! -e $B/hub/sessions ] && [ ! -e $B/mac/sessions ] && [ ! -e $B/pi/sessions ]'
ok "unknown service refused" '! echo hi | cs pi inbox send mac:nope x 2>/dev/null'
go() { old; tick hub; old; tick mac; sleep 1; }
back() { old; tick hub; old; tick pi; }
echo "a cat" | cs pi inbox ask mac:aiv job.md > $B/o; t=$(grep -oE 'ticket [a-z0-9]{8}' $B/o | cut -c8-)
go; back
ok "aiv answered pi" 'grep -q "made: a cat from pi" $B/pi/inbox/*re-$t*'
ok "ticket answered" 'grep -q "$t.answered" $B/pi/.claude/state/inbox-tickets'
ok "no session on mac" '[ ! -e $B/mac/sessions ]'
ok "ledger done" 'grep -q "done.svc-aiv" $B/mac/.claude/state/inbox-status'
echo x | cs pi inbox ask mac:bad job > /dev/null; go; back
ok "failure answered" 'grep -rq "bad failed with exit code 3" $B/pi/inbox'
echo text | cs hub inbox send mac:quiet n1 >/dev/null; go
ok "hub -> service, stdin" '[ "$(cat $B/mac/quiet.txt)" = text ]'
echo 1 | cs pi inbox send mac:slow s1 >/dev/null; echo 2 | cs pi inbox send mac:slow s2 >/dev/null; go
ok "one at a time" '[ $(grep -c "open.svc-slow" $B/mac/.claude/state/inbox-status) = 1 ]'
sleep 3; tick mac; ok "second runs next" '[ $(grep -c "open.svc-slow" $B/mac/.claude/state/inbox-status) = 2 ]'
echo hi | cs pi inbox send mac plain >/dev/null; go
ok "default = claude" 'grep -q "claude-service.*pi-plain" $B/mac/sessions && ! grep -q agy-service $B/mac/sessions'
echo hi | cs pi inbox send mac:agy fora >/dev/null; go
ok "agy addressed" 'grep -q "agy-service.*pi-agy.fora" $B/mac/sessions'
echo hi | cs pi inbox send mac fix-claude.md >/dev/null; echo hi | cs pi inbox send mac x-aiv.md >/dev/null; go
ok "extension is no address" 'grep -q "pi-x-aiv.md" $B/mac/sessions'
cs mac inbox claim 5 >/dev/null; : > $B/mac/sessions
echo hi | cs pi inbox send mac held >/dev/null; echo hi | cs pi inbox send mac:agy free >/dev/null; echo c | cs pi inbox send mac:quiet cl >/dev/null; go
ok "claim holds default" '! grep -q pi-held $B/mac/sessions'
ok "claim leaves agy" 'grep -q "agy-service.*pi-agy.free" $B/mac/sessions'
ok "claim leaves service" '[ "$(cat $B/mac/quiet.txt)" = c ]'
echo hi | cs pi inbox send mac:agy f2 >/dev/null; old; tick hub; old
ok "claude watch skips agy" 'cs mac inbox watch 1 | grep "^INBOX:" | tee $B/w | grep -q pi-held && ! grep -q agy.f2 $B/w'
cs mac inbox unclaim >/dev/null
ok "agy watch takes agy" 'cs mac --agy inbox watch 1 | grep "^INBOX:" | grep -q agy.f2'
cs mac inbox unclaim >/dev/null
( sleep 1; old; sleep 1; tick mac ) & W=$!
ok "local ask" 'echo dog | cs mac inbox ask :aiv loc --wait 1 > $B/l; f=$(grep -oE "$B/.*re-[^ ]*" $B/l); grep -q "made: dog from local" "$f"'
wait $W
f=$(cd $B/mac/inbox; ls | grep agy.fora); printf 'Ticket: abcd1234\nAsked-by: Pi-Other-Name\n\nq\n' > $B/mac/inbox/pi-q.md
ok "reply uses file sender" 'echo yes | cs mac inbox reply pi-q.md | grep -q "replied to pi:"'
echo k | cs pi inbox send mac:slow s3 >/dev/null; old; tick hub; old; tick mac; k=$(cut -d' ' -f1 $B/mac/.claude/state/svc-slow.pid); kill -9 $k; sleep 4
sed -i -E "s/^[0-9]+(\t[^\t]*s3\topen)/1000\1/" $B/mac/.claude/state/inbox-status; tick mac
ok "killed job = failed" 'grep "s3" $B/mac/.claude/state/inbox-status | tail -1 | grep -q failed'
cs mac inbox service remove bad >/dev/null; sed -i "s/.*/x/" $B/mac/.claude/state/services-published
kill $PIDS 2>/dev/null; HOME=$B/mac cs mac inbox services publish > /dev/null; ok "remove + publish" '! grep -q "^bad" $B/hub/inbox/mac-services.reg'
grep -hiE 'syntax|not found|unbound|error' $B/*/.claude/logs/daemon.log | head
[ $FAIL = 0 ] && rm -rf "$B" || echo "kept $B"
exit $FAIL
