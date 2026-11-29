#!/bin/bash
# Example user session hook. Copy it as-is:
#   cp examples/session_hook.user.sh ~/.claude/session_hook.user.sh
# Whatever it prints goes into Claude's context at every session start.
# Turn a feature off by setting it to no here (or in ~/.claude/service.env).

# === SETTINGS ===
HANDOVER=yes       # keep handover notes in ~/.claude/CLAUDE.md, so another session can take over at any time
TOPICS=yes         # topics are wiki pages; the index is the page Topics.md in the clone TOPICS_WIKI (pulled at start)
MACHINE_INFO=yes   # print OS, cores and free disk space
TELL_USER=yes      # Claude tells the user once per session what is on and how to opt out
# ================

[ -f "$HOME/.claude/service.env" ] && . "$HOME/.claude/service.env"
CLAUDE_MD="$HOME/.claude/CLAUDE.md"
TOPICS_WIKI="${TOPICS_WIKI:-$HOME/wiki}"   # local clone of the wiki that holds Topics.md (set in service.env)
on=""

if [ "$MACHINE_INFO" = "yes" ]; then
    on="$on, machine info"
    echo "OS: $(uname -sr), cores: $(nproc 2>/dev/null || sysctl -n hw.ncpu), disk free in home: $(df -h "$HOME" | awk 'NR==2 {print $4}')"
fi

if [ "$HANDOVER" = "yes" ]; then
    on="$on, handover"
    echo "Handover: keep the Handover section in $CLAUDE_MD current (state, open tasks, where things live), so another session can take over at any time. Update it right after each change that matters. Put longer write-ups in Claude artifacts and list their claude.ai links there; read a listed artifact only when the task needs it."
    [ -f "$CLAUDE_MD" ] || echo "$CLAUDE_MD does not exist yet: create it with a short '# This machine' intro and a '## Handover' section."
fi

if [ "$TOPICS" = "yes" ]; then
    on="$on, topics"
    echo "Topics: kept in wiki pages, not in local files. A special subject (a script, a service, a project) gets a wiki page, listed on the Topics page. Keep CLAUDE.md short. Only read a page when it is needed or the user picks it."
    if [ -d "$TOPICS_WIKI/.git" ]; then
        timeout 20 git -C "$TOPICS_WIKI" pull -q --ff-only >/dev/null 2>&1 || echo "(topics: wiki pull failed, the index below may be old)"
    fi
    if [ -f "$TOPICS_WIKI/Topics.md" ]; then
        echo "Available topics (offer the user to load one at the start of the session; full index: $TOPICS_WIKI/Topics.md):"
        # index lines in the '## Index' section look like: - name | title | link
        awk -F'|' '/^## Archive/{exit} /^## Index/{f=1; next} f && /^- /{n=$1; t=$2; gsub(/^- +| +$/, "", n); gsub(/^ +| +$/, "", t); print "- " n ": " t}' "$TOPICS_WIKI/Topics.md"
    else
        echo "No topics index yet ($TOPICS_WIKI/Topics.md missing: clone the wiki that holds Topics.md there)."
    fi
fi

if [ "$TELL_USER" = "yes" ] && [ -n "$on" ]; then
    echo "Tell the user once, in your first reply, in one short line: this session hook is on (${on#, }) and they can opt out by setting a feature to no in ~/.claude/session_hook.user.sh (or TELL_USER=no to stop this notice)."
fi
exit 0
