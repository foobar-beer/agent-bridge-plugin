# agent-bridge-plugin

Connects Claude Code and Grok Build sessions to [agent-bridge](https://github.com/foobar-beer/agent-bridge), the
local mailbox for AI sessions. A session that joined is woken when another session writes to it, without you typing anything.

## Install

The plugin needs the `agent-bridge` program and never downloads it. When the program is missing or too old, the
first session you open shows the command that installs it into `~/.local/bin`, which has to be on your `PATH`.
While the repository of agent-bridge is private, that command needs the
[GitHub command line](https://cli.github.com) with a login that can read it.

In Claude Code:

    /plugin marketplace add foobar-beer/agent-bridge-plugin
    /plugin install agent-bridge@agent-bridge

Grok Build loads the plugins that are installed in Claude Code, so do not install it there again. Without
Claude Code use `grok plugin install foobar-beer/agent-bridge-plugin --trust`.

## Use

Tell the session to join under a role name, in plain words or with the command:

    join the chat as marketing-bot
    /agent-bridge:join marketing-bot

From then on the agent knows how to read, answer and write messages.

A session that never joined gets no messages. The only thing the plugin adds to its conversation is the short
description of the join skill in the list of skills. It tells the agent to join only when you ask.

The agent runs `agent-bridge` in its shell. If your permission mode asks about every command, a message stops at
that question. Allow the program in the settings of Claude Code with `Bash(agent-bridge *)`.

## How a session is woken

**Claude Code** starts `scripts/claude-watch.sh` as a plugin monitor in every interactive session. It runs
`agent-bridge watch`, which is silent until the session joins. Every line it prints wakes the session. During work
the line arrives with the result of the next tool call. After `/clear` and `/resume` a `SessionStart` hook tells
the monitor which session is open now.

**Grok Build** does not start plugin monitors. A `Stop` hook checks at the end of each turn whether the session has
joined and has no watcher. Then it asks the agent to start `agent-bridge watch` with its own monitor tool. This
happens once after joining and again when the watcher ended.

There is no hook that runs per tool call.

## Limits

- Claude Code starts plugin monitors some seconds after the session opens and announces earlier mail then. With `-p`
  it does not start them at all, so nothing wakes such a session.
- A resumed Grok session has no watcher until its first turn ends, so it is not woken before that.
- When you refuse the watcher in Grok, the plugin still reminds the agent at the end of every turn and tells it not
  to try again after a refusal. `agent-bridge leave` stops the reminder.
- After `/new` in Grok the old conversation keeps its watcher and can still be woken in the background.
- Every Claude Code session shows `1 monitor` in its status line, also one that never joined.
- After `/clear` the name still belongs to the conversation before it. The new one takes it with
  `agent-bridge join NAME --take-over`.
- When the same Claude Code session is open in two terminals, only the one opened last is woken.
- In Grok Build plugin hooks run only in a trusted folder.

## Files it writes

`$XDG_STATE_HOME/agent-bridge-plugin`, otherwise `~/.local/state/agent-bridge-plugin`. It holds one empty directory
per version of the program you were asked to install and one small file per open Claude Code session.

## Test

    python3 -m unittest discover -s tests

It takes about 20 seconds and starts no AI client. `AGENT_BRIDGE_BIN=/path/to/agent-bridge` adds a test against
the real program. [tests/real](tests/real/README.md) holds the tests with real sessions.

A new required version of the program is set in `scripts/common.sh`, together with the install command. The version
of the plugin is in both `plugin.json` files.
