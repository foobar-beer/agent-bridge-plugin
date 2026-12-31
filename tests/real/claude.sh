#!/bin/bash
# Real Claude Code sessions. README.md in this directory says how to run them.
#
#   claude.sh idle      a session that never joined stays untouched, then it joins and is woken
#   claude.sh plain     an unrelated prompt does not join, "join the chat as NAME" does
#   claude.sh working   a message arrives while the session works
#   claude.sh clear     after /clear the new conversation gets no mail of the old one and can join
#   claude.sh resume    mail that came while the client was closed wakes the resumed session
#   claude.sh missing   without the program the install command appears once and the session stays quiet

. "$(dirname "$0")/lib.sh"
transcripts=$HOME/.claude/projects/$(cd "$WORKDIR" && pwd | tr -c 'A-Za-z0-9\n' -)

transcript() { ls -t "$transcripts"/*.jsonl 2>/dev/null | head -1; }
# never_joined fails when the conversation mentions agent-bridge anywhere but in the list of skills, where
# exactly the line of the join skill is allowed. The transcript holds the list twice, as an attachment and in
# its copy of the request.
never_joined() {
	local found other
	[ -s "$(transcript)" ] || fail "no transcript"
	found=$(jq -r '(.attachment.type // .type) as $where | .. | strings | split("\n")[] | select(contains("agent-bridge")) | $where + " " + .' "$(transcript)" | sort -u)
	other=$(grep -vxF "skill_listing agent-bridge:join
skill_listing - agent-bridge:join: $description
api-request-blob - agent-bridge:join: $description" <<<"$found")
	[ -z "$other" ] || fail "a session that never joined has about agent-bridge: $other"
	grep -q '^skill_listing - ' <<<"$found" || fail "the join skill is not in the list of skills"
	nobody_joined || fail "a session joined without being asked"
	ok "never joined: only the list of skills mentions agent-bridge, with the one line of the join skill"
}
idle() { shows 'done [0-9:]+ [AP]M'; }
watcher() { pgrep -f 'agent-bridge watch$' | while read -r p; do tr '\0' '\n' 2>/dev/null <"/proc/$p/environ" | grep -qx "AGENT_BRIDGE_HOME=$AGENT_BRIDGE_HOME" && echo "$p"; done | grep .; }
watcher_session() { tr '\0' '\n' <"/proc/$(watcher)/environ" | sed -n 's/^CLAUDE_CODE_SESSION_ID=//p'; }
open_client() {
	start "claude --model haiku --plugin-dir '$plugin' --strict-mcp-config $*"
	wait_for 20 shows '❯' || die "no prompt: $(pane)"
	sleep 1
}
# join NAME [TEXT] types the text and waits for the name and the watcher. The default is the slash command.
join() {
	type_line "${2-/agent-bridge:join $1}"
	wait_for 45 joined "$1" || fail "the session did not join as $1"
	ok "joined as $1 after $took ms"
	wait_for 45 watched "$1" || fail "no watcher"
	ok "watcher runs after another $took ms"
	wait_for 30 idle
	sleep 3
}
wake() {
	id=$(send "$1" "Test $2" "Please reply with exactly the word $2.")
	wait_for 60 answered "$id" "$2" || fail "no answer to m$id"
	ok "an idle session answered: $(timing "$id")"
}

close_client() { mux kill-server; sleep 2; }

[ "${1-}" != missing ] || PATH=${PATH#*:}
open_client
case ${1-idle} in
idle)
	# Mail that is not for this session exists before it starts.
	agent-bridge join other-bot --no-session >/dev/null
	send other-bot "Not for you" "SECRET-OTHER" >/dev/null
	type_line "Say hello in one word."
	wait_for 40 watcher || fail "the monitor did not start"
	ok "the watcher process runs after another $took ms"
	send other-bot "Not for you" "SECRET-OTHER" >/dev/null
	wait_for 20 idle || fail "the session did not finish its turn"
	sleep 4
	never_joined
	join alpha-bot
	wake alpha-bot PONG-IDLE
	;;
plain)
	type_line "How many files are in this folder?"
	wait_for 45 idle || fail "the session did not finish its turn"
	sleep 2
	never_joined
	join marketing-bot "join the chat as marketing-bot"
	holds marketing-bot claude "$(basename "$(transcript)" .jsonl)" || fail "another session has the name"
	ok "this session has the name marketing-bot"
	;;
working)
	join alpha-bot
	log=$box/steps
	type_line "Run the command  date +%s >> $log; sleep 6  five times. Use five separate foreground calls, one after the other. Then say FINISHED."
	wait_for 40 test -s "$log" || fail "the session did not start to work"
	sleep 2
	id=$(send alpha-bot "While you work" "Please reply with exactly the word PONG-WORKING.")
	sent=$(date +%s)
	wait_for 90 answered "$id" PONG-WORKING || fail "no answer to m$id"
	ok "answered: $(timing "$id")"
	wait_for 45 sh -c "[ \$(wc -l <'$log') -ge 5 ]"
	echo "steps relative to sending: $(while read -r s; do printf '%s ' $((s - sent)); done <"$log")"
	;;
clear)
	join alpha-bot
	old=$(watcher_session)
	type_line "/clear"
	wait_for 20 sh -c "[ \"\$(cat '$XDG_STATE_HOME'/agent-bridge-plugin/session-*)\" != '$old' ]" || fail "the hook did not see the new session"
	sleep 2
	[ "$(watcher_session)" != "$old" ] || fail "the watcher still follows the old session"
	ok "the watcher follows the new session"
	send alpha-bot "Old mail" "Please reply with exactly the word PONG-OLD." >/dev/null
	sleep 8
	shows 'Test|Old mail|PONG-OLD' && fail "the new conversation got mail of the old one"
	ok "mail for the old conversation did not reach the new one"
	join beta-bot
	wake beta-bot PONG-CLEAR
	;;
resume)
	join alpha-bot
	id=$(basename "$(transcript)" .jsonl)
	close_client
	m=$(send alpha-bot "While you were away" "Please reply with exactly the word PONG-RESUME.")
	open_client --resume "$id"
	wait_for 90 answered "$m" PONG-RESUME || fail "no answer to m$m"
	ok "the resumed session answered $took ms after it was open: $(timing "$m")"
	;;
missing)
	! command -v agent-bridge >/dev/null || die "agent-bridge is on the PATH of this machine"
	wait_for 10 shows 'Install it with' || fail "no install command"
	ok "the first session shows: $(pane | grep -A1 'agent-bridge plugin' | tr -s ' \n' ' ')"
	close_client
	open_client
	sleep 30
	! shows 'Install it with' || fail "the second session shows the command again"
	pgrep -P "$(mux display -pt client '#{pane_pid}')" -f claude-watch.sh >/dev/null || fail "the monitor does not wait for the program"
	shows 'Monitor|●' && fail "the monitor disturbed the session"
	ok "the second session shows nothing, also after its monitor started"
	;;
*) die "unknown test $1" ;;
esac
