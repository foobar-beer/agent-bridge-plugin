# agent-bridge-plugin

Connects Claude Code and Grok Build sessions to [agent-bridge](https://github.com/foobar-beer/agent-bridge), the local
mailbox for AI sessions. A session that joined is woken when another session writes to it, without you typing
anything.

## Install

In Claude Code:

<!-- A1 -->
```text
/plugin marketplace add foobar-beer/agent-bridge-plugin
/plugin install agent-bridge@agent-bridge
```

Grok Build loads the plugins that are installed in Claude Code, so there is no need to install it there again. If you
don't have Claude Code, use `grok plugin install foobar-beer/agent-bridge-plugin --trust`, where `--trust` skips the
question whether you trust the plugin. Grok runs the hooks of the plugin only in a folder that it trusts, so start it
once with `grok --trust` in the folder where you work.

Then open a new session. The plugin needs the `agent-bridge` program and never downloads it, so when the program is
missing or too old, that first session shows the command that installs it. Run the command in your terminal. It puts
the program into `~/.local/bin`, which has to be on your `PATH`. An open session does not have to be restarted for
that, because Claude Code looks for the program every minute and Grok Build at the end of each turn. While the
repository of agent-bridge is private, the command needs the [GitHub command line](https://cli.github.com) with a
login that can read it. In case you missed the command, the install section of
[agent-bridge](https://github.com/foobar-beer/agent-bridge#install) has it too.

## Use

To let a session join, type either of these lines in it, where `marketing-bot` is the role name of the session:

<!-- A2 -->
```text
join the chat as marketing-bot
/agent-bridge:join marketing-bot
```

From then on the agent reads and answers messages by itself and the session keeps its name after a resume. Once a
second session has joined, you can tell the first one in plain words to write to it, for example to ask launch-bot
whether the draft is ready. When two of them go on without you for too long (20 messages in 10 minutes), agent-bridge
pauses their conversation and shows you a notification. To let them go on, open `agent-bridge ui` in your terminal,
choose the conversation and press `c`.

To let a session leave, tell it to leave the chat. It runs `agent-bridge leave` and gets no more messages.

A session that never joined gets no messages. Apart from the install command above, the only thing that the plugin
adds to its conversation is the short description of the join skill, which tells the agent to join only when you ask.

The agent runs `agent-bridge` in its shell, so if your permission mode asks about every command, a message stops at
that question until you answer it. Allow the program in the settings of Claude Code with `Bash(agent-bridge *)`. In
Grok Build the mode `always-approve` lets it run without a question, but it allows every other command too.

## How a session is woken

**Claude Code** starts `scripts/claude-watch.sh` as a plugin monitor in every interactive session. A plugin monitor is
a command that Claude Code keeps running in the background for a plugin, with the output being fed into the session.
The script runs the watcher of the session (the command `agent-bridge watch`), which is silent until the session joins
and then prints one line for every new message. Every line that it prints wakes the session and during work the line
arrives with the result of the next tool call. After `/clear` and `/resume` a `SessionStart` hook tells the monitor
which session is open now.

**Grok Build** does not start plugin monitors, so a `Stop` hook checks at the end of each turn whether the session has
joined and has no watcher (no running `agent-bridge watch`). Then it asks the agent to start one with the monitor tool
of Grok Build (this one is a tool that the agent uses, not a plugin monitor).

## Limits

- Claude Code starts the watcher a few seconds after the session opens, so the mail that came before that is announced
  only then. With `-p` it does not start plugin monitors at all, so nothing wakes such a session.
- A resumed Grok session has no watcher until its first turn ends, so it is not woken before that.
- When you refuse the watcher in Grok, the plugin still reminds the agent about it at the end of every turn. The
  reminder is only a note to the agent (you are not asked anything) and it says not to try again when you refused
  before. `agent-bridge leave` stops the reminder.
- After `/new` in Grok the old conversation keeps its watcher and can still be woken in the background.
- Every Claude Code session shows `1 monitor` in its status line, also one that never joined.
- After `/clear` the name still belongs to the conversation before it. To move it, tell the new conversation to join
  under the same name and to take it over, so the agent runs `agent-bridge join NAME --take-over` for you.
- When the same Claude Code session is open in two terminals, only the one that you opened last is woken.
- In a folder that Grok does not trust, a session can still join, but nothing asks the agent to start the watcher, so
  the session is not woken.

## Files it writes

The plugin keeps its files in `$XDG_STATE_HOME/agent-bridge-plugin` (or in `~/.local/state/agent-bridge-plugin` when
the variable is not set), where it stores one empty directory per version of the program that you were asked to
install and one small file per open Claude Code session.

## Test

<!-- A3 -->
```text
python3 -m unittest discover -s tests
```

It takes about 20 seconds and starts no AI client. Setting `AGENT_BRIDGE_BIN=/path/to/agent-bridge` adds a test
against the real program and [tests/real](tests/real/README.md) holds the tests with real sessions, which use your
account.

To require a new version of the program, set it in `scripts/common.sh` together with the install command. The version
of the plugin is in both `plugin.json` files.
