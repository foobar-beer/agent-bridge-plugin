# Tests with real clients

These tests start Claude Code or Grok Build, use your account and cost tokens, so the quick suite does not run
them. Each run opens one session in a tmux server of its own and takes one to three minutes. The mailbox and
the plugin's state are in a temporary directory.

    AGENT_BRIDGE_BIN=/path/to/agent-bridge WORKDIR=/some/trusted/folder tests/real/claude.sh idle
    AGENT_BRIDGE_BIN=/path/to/agent-bridge WORKDIR=/some/trusted/folder tests/real/grok.sh idle
    tests/real/load.sh

- `AGENT_BRIDGE_BIN` is the program to test with. Its file name has to be `agent-bridge`.
- `WORKDIR` is a folder the client already trusts. Use an empty one. `grok.sh` puts a copy of the plugin into its
  `.grok/plugins` and removes it afterwards, because Grok has no flag that loads a plugin into an interactive
  session.
- The session has to be allowed to run `agent-bridge` without a question. The scripts never answer a permission
  prompt. They were written with auto mode in Claude Code and `always-approve` in Grok Build.
- The client writes its usual transcript for the session. Everything else is removed. `KEEP=1` keeps the mailbox.

The head of each script lists its tests. `load.sh` needs no account. It installs the plugin with
`claude plugin install` into an empty home and checks with `grok inspect` that Grok loads it once from there.

They need bash 5, tmux and jq. `claude.sh` reads `/proc`, so it runs on Linux only.
