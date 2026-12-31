#!/bin/bash
# Installs the plugin with the real `claude plugin install` into an empty home and asks Grok Build what
# it loads from there. It needs no login. It does not start a session, so it proves what is loaded and
# not that a hook runs. That part is in grok.sh.

set -u
plugin=$(cd "$(dirname "$0")/../.." && pwd)
box=$(mktemp -d "${TMPDIR:-/tmp}/ab-plugin.XXXXXX") || exit 2
trap 'rm -rf "$box"' EXIT
clean() { (cd "$box" && env -i PATH="$PATH" HOME="$box" TERM=xterm "$@"); }

clean claude plugin validate "$plugin" || exit 1
clean claude plugin marketplace add "$plugin" || exit 1
clean claude plugin install agent-bridge@agent-bridge || exit 1
clean grok inspect --json >"$box/inspect.json" || exit 1
jq '{plugins: [.plugins[] | {name, scope, enabled, trusted, provides}], hooks: [.hooks[] | {plugin: .source.plugin_name, file: (.target | sub(".*/agent-bridge/"; ""))}], skills: [.skills[] | {name, userInvocable}]}' "$box/inspect.json"
jq -e '(.plugins | length) == 1 and .plugins[0].enabled and .plugins[0].trusted
	and (.hooks | length) == 1 and (.hooks[0].target | endswith("hooks/grok.json"))
	and ([.skills[] | select(.source.plugin_name == "agent-bridge")] | length) == 1' "$box/inspect.json" >/dev/null ||
	{ echo "FAIL: not loaded exactly once"; exit 1; }
[ ! -s "$box/inspect.err" ] || cat "$box/inspect.err"
echo "ok: Grok loads the plugin once, with its own hook file"
