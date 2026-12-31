# Shared by the other scripts.

# The agent-bridge program the plugin needs and how to get it. This is the only place to change when
# a newer version is required.
CLI=agent-bridge
CLI_VERSION=0.0.0-20261231142420
CLI_INSTALL='go install github.com/foobar-beer/agent-bridge@latest'

STATE=${XDG_STATE_HOME:-$HOME/.local/state}/agent-bridge-plugin

# at_least HAVE WANT compares two versions the way semantic versioning orders them. That includes the
# versions Go gives to a build between releases, such as 0.0.0-20261231142420-ce00301c809f.
at_least() {
	awk -v have="$1" -v want="$2" 'BEGIN {
		sub(/\+.*/, "", have); sub(/\+.*/, "", want)
		h = have; w = want
		sub(/-.*/, "", h); sub(/-.*/, "", w)
		split(h, a, "."); split(w, b, ".")
		for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 > b[i] + 0)
		h = substr(have, length(h) + 2); w = substr(want, length(w) + 2)
		if (h == "" || w == "") exit !(h == "")
		exit !(h "" >= w "")
	}'
}

# cli_ready says whether the program is there and new enough. It sets cli_found to the version it
# found. A build without a version calls itself dev and is accepted.
cli_ready() {
	cli_found=
	command -v "$CLI" >/dev/null 2>&1 || return 1
	cli_found=$("$CLI" version 2>/dev/null) || cli_found=
	cli_found=${cli_found##* }
	case $cli_found in
	dev) return 0 ;;
	[0-9]*) at_least "$cli_found" "$CLI_VERSION" ;;
	*) return 1 ;;
	esac
}

# install_hint prints the reply of a SessionStart hook when the program is missing or too old. Both
# clients show systemMessage to the person and not to the model. Nothing is ever installed from here.
install_hint() {
	cli_ready && return 0
	# One directory per required version. Creating it succeeds only once, also when several sessions
	# start together. Both clients share it.
	mkdir -p "$STATE" 2>/dev/null
	mkdir "$STATE/asked-for-$CLI_VERSION" 2>/dev/null || return 0
	problem='is not installed'
	[ -z "$cli_found" ] || problem="$cli_found is too old"
	printf '{"systemMessage":"The agent-bridge plugin does nothing yet, because %s %s. Install it with: %s"}\n' \
		"$CLI" "$problem" "$CLI_INSTALL"
}
