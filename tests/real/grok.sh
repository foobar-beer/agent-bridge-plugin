#!/bin/bash
# Real Grok Build sessions. README.md in this directory says how to run them.
#
#   grok.sh idle      a session that never joined stays untouched, then it joins and is woken
#   grok.sh working   a message arrives while the session works
#   grok.sh clear     after /new the new conversation gets no mail of the old one
#   grok.sh missing   without the program the install command appears once

. "$(dirname "$0")/lib.sh"

# The plugin goes into the project folder, so nothing is installed into the real configuration.
[ ! -e "$WORKDIR/.grok/plugins" ] && [ ! -e "$WORKDIR/.grok/config.toml" ] || die "$WORKDIR/.grok already has plugins"
mkdir -p "$WORKDIR/.grok/plugins/agent-bridge"
trap 'rm -rf "$WORKDIR/.grok/plugins" "$WORKDIR/.grok/config.toml"; cleanup' EXIT
(cd "$plugin" && cp -R .claude-plugin .grok-plugin hooks monitors scripts skills "$WORKDIR/.grok/plugins/agent-bridge/") || die "copy"
printf '[plugins]\nenabled = ["agent-bridge"]\n' >"$WORKDIR/.grok/config.toml"
(cd "$WORKDIR" && grok inspect --json) | jq -e '[.plugins[] | select(.name == "agent-bridge" and .enabled and .trusted)] | length == 1' >/dev/null || die "Grok does not load the plugin from $WORKDIR"

sessions=$HOME/.grok/sessions/$(cd "$WORKDIR" && pwd | sed 's#/#%2F#g')
session_dir() { ls -dt "$sessions"/*/ 2>/dev/null | head -1; }
wake() {
	id=$(send "$1" "Test $2" "Please reply with exactly the word $2.")
	wait_for 60 answered "$id" "$2" || fail "no answer to m$id"
	ok "an idle session answered: $(timing "$id")"
}
# join NAME TEXT types the text and waits until the session has the name, runs its watcher and is idle.
join() {
	type_line "$2"
	wait_for 60 joined "$1" || fail "the session did not join as $1"
	ok "joined as $1 after $took ms"
	wait_for 60 watched "$1" || fail "no watcher"
	ok "watcher runs after another $took ms"
	wait_for 30 shows 'Worked for' || fail "the turn did not end"
	sleep 2
}

[ "${1-}" != missing ] || PATH=${PATH#*:}
start "grok --no-memory"
wait_for 25 shows '❯|Grok' || die "no prompt: $(pane)"
sleep 3
case ${1-idle} in
idle)
	agent-bridge join other-bot --no-session >/dev/null
	send other-bot "Not for you" "SECRET-OTHER" >/dev/null
	type_line "Say hello in one word."
	wait_for 60 shows 'Worked for' || fail "the turn did not end"
	sleep 2
	[ -s "$(session_dir)/chat_history.jsonl" ] || fail "no conversation file"
	n=$(cat "$(session_dir)"/{chat_history.jsonl,system_prompt.txt,prompt_context.json} | grep -c 'agent-bridge')
	[ "$n" -eq 0 ] || fail "a session that never joined has $n lines about agent-bridge"
	ok "never joined: 0 of $(wc -l <"$(session_dir)/chat_history.jsonl") conversation lines mention agent-bridge"
	join alpha-bot "/agent-bridge:join alpha-bot"
	wake alpha-bot PONG-IDLE
	;;
working)
	join alpha-bot "/agent-bridge:join alpha-bot"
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
	join alpha-bot "/agent-bridge:join alpha-bot"
	old=$(session_dir)
	type_line "/new"
	sleep 5
	id=$(send alpha-bot "Old mail" "Please reply with exactly the word PONG-OLD.")
	wait_for 60 answered "$id" PONG-OLD && ok "the old session answered in the background: $(timing "$id")"
	for dir in "$sessions"/*/; do
		[ "$dir" -nt "$box/mail" ] && [ "$dir" != "$old" ] && grep -q "m$id from" "$dir/chat_history.jsonl" && fail "mail for the old session in $dir"
	done
	! shows 'Old mail|PONG-OLD' || fail "the new conversation got mail of the old one"
	ok "the new conversation shows nothing of it"
	;;
missing)
	# Grok starts the session with the first prompt.
	type_line "Say hello in one word."
	wait_for 60 shows 'Worked for' || fail "the turn did not end"
	shows 'The agent-bridge plugin does nothing yet' || fail "no install command"
	ok "the first session shows: $(pane | grep -A1 'agent-bridge plugin' | tr -s ' \n' ' ')"
	mux kill-server
	sleep 2
	start "grok --no-memory"
	sleep 4
	type_line "Say hello in one word."
	wait_for 60 shows 'Worked for' || fail "the turn did not end"
	! shows 'agent-bridge plugin' || fail "the second session shows the command again"
	! shows 'Install it with' || fail "the second session shows the command again"
	ok "the second session shows nothing"
	;;
*) die "unknown test $1" ;;
esac
