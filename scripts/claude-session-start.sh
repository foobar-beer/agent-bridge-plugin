# SessionStart hook of Claude Code. It tells the watcher which session is open. The watcher starts
# once per client process and keeps the environment of that moment, but /clear and /resume change the
# session. Without this the new conversation would get the mail of the old one.

. "${0%/*}/common.sh"

# A session without a terminal has no watcher and nobody who reads the install command.
case ${CLAUDE_CODE_ENTRYPOINT-} in sdk*) exit 0 ;; esac

# Without white space the keys can be matched as text. Quotes inside a JSON string are escaped.
input=$(tr -d '[:space:]')
session=${input#*'"session_id":"'}
session=${session%%\"*}

mkdir -p "$STATE" 2>/dev/null
for file in "$STATE"/session-*; do
	kill -0 "${file##*-}" 2>/dev/null || rm -f "$file"
done
echo "$session" 2>/dev/null >"$STATE/session-$PPID"
case $input in
*'"source":"startup"'*) ;;
*) pkill -USR1 -P "$PPID" -f claude-watch.sh ;;
esac

install_hint
