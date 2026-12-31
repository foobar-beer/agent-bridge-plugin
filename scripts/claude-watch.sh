# The plugin monitor of Claude Code. Every line it prints wakes the session and so does its end. That
# is why it says nothing of its own and runs as long as the client, whatever happens to the watcher.
# The watcher stays silent until the session joins.

. "${0%/*}/common.sh"

session=${CLAUDE_CODE_SESSION_ID-}
child=
done_with=

# The hook claude-session-start.sh writes the open session to this file and then sends the signal.
open_session() {
	read -r now 2>/dev/null <"$STATE/session-$PPID" || return 0
	[ "$now" != "$session" ] || return 0
	session=$now
	[ -z "$child" ] || kill "$child" 2>/dev/null
}
trap open_session USR1
trap '[ -z "$child" ] || kill "$child" 2>/dev/null; exit 0' TERM INT HUP
open_session

# run COMMAND... runs it until it ends or the session changes.
run() {
	before=$session
	"$@" &
	child=$!
	# The signal may have come just before the process existed.
	[ "$session" = "$before" ] || kill "$child" 2>/dev/null
	wait "$child"
	status=$?
	# A signal interrupts wait, also one that did not change the session.
	while kill -0 "$child" 2>/dev/null; do
		wait "$child"
		status=$?
	done
	child=
}

while kill -0 "$PPID" 2>/dev/null; do
	if [ "$session" = "$done_with" ] || ! cli_ready; then
		run sleep 60
		continue
	fi
	run env CLAUDE_CODE_SESSION_ID="$session" "$CLI" watch 2>/dev/null
	if [ "$session" != "$before" ]; then
		continue
	elif [ "$status" -eq 0 ]; then
		# The same session is open in another terminal too, where a newer watcher took over. Taking
		# it back would start a contest between the two.
		done_with=$session
	else
		# The mailbox cannot be opened right now, for example because of a mistake in config.json.
		run sleep 60
	fi
done
