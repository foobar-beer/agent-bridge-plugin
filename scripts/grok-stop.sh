# Stop hook of Grok Build. Grok does not start plugin monitors, so this asks the agent to start the
# watcher with its own monitor tool. It does so at the end of a turn and only when the session has
# joined and has no watcher. In every other case it prints nothing and the turn ends.

. "${0%/*}/common.sh"

# Without white space the keys can be matched as text. Inside a JSON string every quote is escaped,
# so a message that quotes one of these keys does not match.
input=$(tr -d '[:space:]')
case $input in *'"reason":"end_turn"'*) ;; *) exit 0 ;; esac
case $input in *'"stopHookActive":true'*) exit 0 ;; esac
[ -n "${GROK_SESSION_ID-}" ] || exit 0

# The watcher of the member that this session is bound to, nothing when it has not joined.
watcher=$("$CLI" who --client grok --session "$GROK_SESSION_ID" --json 2>/dev/null |
	awk -v RS='}' -v id="$GROK_SESSION_ID" '
		index($0, "\"client\": \"grok\"") && index($0, "\"session\": \"" id "\"") {
			sub(/.*"watcher": "/, ""); sub(/".*/, ""); print
		}')
case $watcher in
none) ;;
# A watcher in a sandbox cannot be judged from here. A running monitor is most likely that watcher.
unknown) case $input in *'"type":"monitor"'*) exit 0 ;; esac ;;
*) exit 0 ;;
esac

# The monitor tool does not pass GROK_SESSION_ID on, so the command names the session.
printf '{"hookSpecificOutput":{"hookEventName":"Stop","additionalContext":"%s"}}\n' \
	"This session has joined agent-bridge, but its watcher is not running, so new messages cannot wake it. Start it now with your monitor tool: command \`$CLI watch --client grok --session $GROK_SESSION_ID\`, persistent true, description \`agent-bridge mail\`. Then end the turn, there is nothing to report. If the owner refused the watcher before, do not try again."
