# Shared by claude.sh and grok.sh: one real client in its own tmux server with its own mailbox.
# shellcheck shell=bash

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
plugin=$(cd "$here/../.." && pwd)
socket=ab-plugin-$$

die() { echo "SETUP: $*" >&2; exit 2; }
fail() { echo "FAIL: $*"; pane | tail -40; exit 1; }
ok() { echo "ok: $*"; }

: "${AGENT_BRIDGE_BIN:?path of the agent-bridge program}" "${WORKDIR:?a folder the client already trusts}"
[ -x "$AGENT_BRIDGE_BIN" ] || die "$AGENT_BRIDGE_BIN is not a program"
[ -d "$WORKDIR" ] || die "$WORKDIR is not a folder"
[ "$(basename "$AGENT_BRIDGE_BIN")" = agent-bridge ] || die "the program has to be called agent-bridge"
for tool in tmux jq; do command -v $tool >/dev/null || die "$tool is missing"; done

box=$(mktemp -d "${TMPDIR:-/tmp}/ab-plugin.XXXXXX") || die "no temporary directory"
for name in $(env | grep -oE '^(CLAUDE|GROK|CODEX|AGENT_BRIDGE)[A-Z_]*' | grep -v '^AGENT_BRIDGE_BIN$'); do unset "$name"; done
export AGENT_BRIDGE_HOME=$box/mail XDG_STATE_HOME=$box/state PATH=$(dirname "$AGENT_BRIDGE_BIN"):$PATH

mux() { tmux -L "$socket" "$@"; }
pane() { mux capture-pane -pt client 2>/dev/null | grep -v '^[[:space:]]*$'; }
cleanup() { mux kill-server 2>/dev/null; rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$UID/$socket"; [ -n "${KEEP-}" ] && echo "kept $box" || rm -rf "$box"; }
trap cleanup EXIT

# wait_for SECONDS COMMAND... sets took to the time it needed.
wait_for() {
	local limit=$1 start=${EPOCHREALTIME/./}
	shift
	while :; do
		"$@" >/dev/null 2>&1 && { took=$(((${EPOCHREALTIME/./} - start) / 1000)); return 0; }
		(((${EPOCHREALTIME/./} - start) / 1000000 < limit)) || return 1
		sleep 0.2
	done
}
shows() { pane | grep -qE -- "$1"; }
start() { mux -f /dev/null new-session -d -s client -x 160 -y 50 -c "$WORKDIR" "$@" || die "tmux did not start"; }
type_line() { mux send-keys -t client -l "$1"; sleep 0.6; mux send-keys -t client Enter; }

# The other side of every conversation is a mailbox without a session.
helper() { agent-bridge "$@" --as helper-bot --json; }
send() { helper send --to "$1" --title "$2" "$3" | jq -r .id; }
member() { agent-bridge who --as helper-bot --json | jq -e --arg n "$1" ".members[] | select(.name == \$n) | $2"; }
# holds NAME CLIENT ID is true when exactly this session has the name.
holds() { member "$1" "(.client == \"$2\" and .session == \"$3\")" | grep -qx true; }
nobody_joined() { agent-bridge who --as helper-bot --json | jq -e 'all(.members[]; .session == null)' >/dev/null; }
description=$(sed -n 's/^description: //p' "$plugin/skills/join/SKILL.md")
joined() { member "$1" '.session != null'; }
watched() { member "$1" '.watcher == "live"'; }
messages() { agent-bridge export --json | jq -c '.threads[].messages[]'; }
# answered ID TEXT is true when the message has an answer that contains the text.
answered() { messages | jq -se --argjson m "$1" --arg t "$2" 'any(.[]; .reply_to == $m and (.body | contains($t)))'; }
# timing ID prints how many seconds after sending it was announced, read and answered.
timing() {
	messages | jq -sr --argjson m "$1" '
		def s: sub("\\.(?<f>[0-9]+)Z$"; "Z") as $w | ($w | fromdate) + (capture("\\.(?<f>[0-9]+)Z$").f | tonumber / 1000);
		(.[] | select(.id == $m)) as $q | (map(select(.reply_to == $m)) | first) as $a
		| ($q.sent_at | s) as $t | $q.deliveries[0] as $d
		| [["announced", $d.notified_at], ["read", $d.read_at], ["answered", $a.sent_at]]
		| map(.[0] + " " + (if .[1] then ((.[1] | s) - $t) * 1000 | round / 1000 | tostring + " s" else "never" end))
		| "m\($m) " + join(", ")'
}
agent-bridge join helper-bot --no-session >/dev/null || die "agent-bridge does not work"
