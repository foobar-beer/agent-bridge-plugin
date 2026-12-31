"""The scripts of the plugin against a fake agent-bridge. No AI client is started.

    python3 -m unittest discover -s tests

TEST_SHELL=bash runs the scripts with another shell than sh. AGENT_BRIDGE_BIN=/path/agent-bridge adds a test
of the Grok hook against the real program.
"""

import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHELL = os.environ.get("TEST_SHELL", "sh")
REAL = os.environ.get("AGENT_BRIDGE_BIN")
COMMON = open(os.path.join(ROOT, "scripts", "common.sh")).read()
WANTED = re.search(r"^CLI_VERSION=(\S+)", COMMON, re.M).group(1)
INSTALL = re.search(r"^CLI_INSTALL='(.+)'", COMMON, re.M).group(1)


def script(name):
    return os.path.join(ROOT, "scripts", name)


def until(condition, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return True
        time.sleep(0.02)
    return False


class Case(unittest.TestCase):
    def setUp(self):
        self.box = tempfile.mkdtemp(prefix="ab-plugin-test-")
        self.addCleanup(shutil.rmtree, self.box, ignore_errors=True)
        self.fake = os.path.join(self.box, "fake")
        self.bin = os.path.join(self.box, "bin")
        os.mkdir(self.fake)
        os.mkdir(self.bin)
        self.state = os.path.join(self.box, "state", "agent-bridge-plugin")
        self.env = {"PATH": self.bin + ":/usr/bin:/bin", "HOME": self.box, "FAKE": self.fake,
                    "XDG_STATE_HOME": os.path.join(self.box, "state")}
        self.install("v0.1.0")  # what a release prints

    def install(self, version):
        shutil.copy(os.path.join(ROOT, "tests", "fake", "agent-bridge"), self.bin)
        self.put("version", version)

    def remove(self):
        os.remove(os.path.join(self.bin, "agent-bridge"))

    def put(self, name, text):
        with open(os.path.join(self.fake, name), "w") as f:
            f.write(text)

    def lines(self, name):
        try:
            with open(os.path.join(self.fake, name)) as f:
                return f.read().split("\n")[:-1]
        except FileNotFoundError:
            return []

    def run_script(self, name, event="{}", **env):
        r = subprocess.run([SHELL, script(name)], input=event, env={**self.env, **env}, capture_output=True,
                           text=True, timeout=20)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        return r.stdout


class InstallHint(Case):
    HOOKS = (("claude-session-start.sh", '{"session_id":"s1","source":"startup"}'),
             ("grok-session-start.sh", '{"hookEventName":"session_start","sessionId":"s1"}'))

    def test_silent_with_a_good_version(self):
        for hook, event in self.HOOKS:
            for version in (WANTED + "-abcdef012345", "v0.1.0", "v99.0.0", "0.1.0", "dev"):
                self.put("version", version)
                self.assertEqual(self.run_script(hook, event), "", version)

    def test_missing_is_said_once_for_both_clients(self):
        self.remove()
        for first, second in (self.HOOKS, self.HOOKS[::-1]):
            shutil.rmtree(self.state, ignore_errors=True)
            reply = json.loads(self.run_script(*first))
            self.assertEqual(list(reply), ["systemMessage"])
            self.assertIn("is not installed. Install it with: " + INSTALL, reply["systemMessage"])
            self.assertEqual(self.run_script(*first), "")
            self.assertEqual(self.run_script(*second), "")

    def test_too_old_is_said_once(self):
        for version in ("v0.0.0-20200101000000-abcdef012345", "0.0.0-20200101000000-abcdef012345", "", "very\\odd\"one"):
            shutil.rmtree(self.state, ignore_errors=True)
            self.put("version", version)
            message = json.loads(self.run_script(*self.HOOKS[0]))["systemMessage"]
            self.assertIn(INSTALL, message)
            self.assertIn(version + " is too old" if version else "is not installed", message)
            self.assertEqual(self.run_script(*self.HOOKS[0]), "")

    def test_said_again_when_a_newer_version_is_required(self):
        self.remove()
        self.assertTrue(self.run_script(*self.HOOKS[0]))
        os.rename(os.path.join(self.state, "asked-for-" + WANTED), os.path.join(self.state, "asked-for-0.0.0-1"))
        self.assertTrue(self.run_script(*self.HOOKS[0]))

    def test_a_session_without_a_terminal_does_not_use_it_up(self):
        self.remove()
        self.assertEqual(self.run_script(*self.HOOKS[0], CLAUDE_CODE_ENTRYPOINT="sdk-cli"), "")
        self.assertTrue(self.run_script(*self.HOOKS[0], CLAUDE_CODE_ENTRYPOINT="cli"))

    def test_nothing_is_downloaded(self):
        self.remove()
        for tool in ("gh", "go", "curl", "wget", "git", "npm", "pip"):
            path = os.path.join(self.bin, tool)
            with open(path, "w") as f:
                f.write('#!/bin/sh\necho "%s $*" >>"$FAKE/downloads"\n' % tool)
            os.chmod(path, 0o755)
        for hook, event in self.HOOKS:
            self.run_script(hook, event)
        self.assertEqual(self.lines("downloads"), [])
        self.assertFalse(os.path.exists(os.path.join(self.bin, "agent-bridge")))


class Versions(Case):
    def test_order(self):
        def at_least(have, want):
            return subprocess.run([SHELL, "-c", '. "$0"; at_least "$1" "$2"', script("common.sh"), have, want],
                                  env=self.env).returncode == 0
        ordered = ["0.0.0-20261230000000-ffff", "0.0.0-20261231142420-0000", "0.0.9", "0.1.0-rc.1", "0.1.0",
                   "0.1.1-0.20270101000000-aaaa", "0.2.0", "0.10.0", "1.0.0"]
        for older, newer in zip(ordered, ordered[1:]):
            self.assertTrue(at_least(newer, older), (newer, older))
            self.assertFalse(at_least(older, newer), (older, newer))
            self.assertTrue(at_least(older, older), older)
        for have, want in (("v0.1.0", "0.1.0"), ("0.1.0", "v0.1.0"), ("v0.1.0", "v0.1.0"), ("v0.1.0", WANTED)):
            self.assertTrue(at_least(have, want), (have, want))
        for have, want in (("v0.0.9", "0.1.0"), ("0.0.9", "v0.1.0"), ("v0.0.9", "v0.1.0")):
            self.assertFalse(at_least(have, want), (have, want))
        self.assertTrue(at_least("0.1.0+dirty", "0.1.0"))


# A client that does what Claude Code does: it runs the SessionStart hook for every event and starts the
# monitor once, as its direct child.
CLIENT = """
hook() {
	[ -f "$FAKE/event" ] || return 0
	"$1" "$2" <"$FAKE/event" && rm "$FAKE/event"
}
hook "$1" "$3"
"$1" "$2" &
echo $! >"$FAKE/monitor"
while :; do sleep 0.05; hook "$1" "$3"; done
"""


@unittest.skipUnless(os.path.isdir("/proc/self"), "the test looks at /proc")
class ClaudeWatch(Case):
    def start(self, session="s1"):
        self.put("monitor", "")
        with open(os.path.join(self.fake, "output"), "w") as output:
            self.client = subprocess.Popen(
                [SHELL, "-c", CLIENT, "client", SHELL, script("claude-watch.sh"), script("claude-session-start.sh")],
                env={**self.env, "CLAUDE_CODE_SESSION_ID": session}, stdout=output, stderr=output,
                start_new_session=True)
        self.addCleanup(self.stop, self.client)
        self.assertTrue(until(lambda: self.lines("monitor")))
        self.monitor = int(self.lines("monitor")[0])

    def stop(self, client):
        """Stops everything and checks that the monitor printed nothing, because every line wakes the session."""
        try:
            os.killpg(client.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        client.wait()
        self.assertEqual(self.lines("output"), [])

    def running(self, pid):
        try:
            with open("/proc/%d/stat" % pid) as f:
                return f.read().rsplit(")", 1)[1].split()[0] != "Z"
        except (FileNotFoundError, ProcessLookupError):
            return False

    def watchers(self):
        r = subprocess.run(["pgrep", "-g", str(self.client.pid), "-f", "agent-bridge watch"], capture_output=True,
                           text=True)
        return [int(p) for p in r.stdout.split()]

    def event(self, source, session):
        self.put("next", json.dumps({"session_id": session, "source": source, "note": '"session_id":"wrong"'}))
        os.rename(os.path.join(self.fake, "next"), os.path.join(self.fake, "event"))

    def handled(self):
        self.assertTrue(until(lambda: not os.path.exists(os.path.join(self.fake, "event"))))

    def watches(self, *sessions):
        self.assertTrue(until(lambda: self.lines("watched") == list(sessions)), self.lines("watched"))

    def test_follows_the_open_session(self):
        self.event("startup", "s1")
        self.start()
        self.watches("s1")
        self.event("clear", "s2")
        self.watches("s1", "s2")
        self.event("compact", "s2")
        self.handled()
        self.event("resume", "s1")
        self.watches("s1", "s2", "s1")
        self.assertTrue(until(lambda: len(self.watchers()) == 1))

    def test_the_session_changed_before_the_monitor_started(self):
        self.event("clear", "s2")
        self.start("s1")
        self.watches("s2")

    def test_the_monitor_outlives_its_watcher(self):
        for status in ("0", "8"):
            with self.subTest(status=status):
                self.put("watched", "")
                self.put("watch-exit", status)
                self.start()
                self.watches("s1")
                time.sleep(0.5)
                self.assertTrue(self.running(self.monitor))
                self.watches("s1")
                self.stop(self.client)

    def test_waits_silently_without_the_program(self):
        self.remove()
        self.start()
        time.sleep(0.5)
        self.assertTrue(self.running(self.monitor))

    def test_ends_with_the_client(self):
        self.start()
        self.watches("s1")
        self.client.kill()
        self.client.wait()
        for p in self.watchers():  # the real watcher sees the end of the client itself
            os.kill(p, signal.SIGTERM)
        self.assertTrue(until(lambda: not self.running(self.monitor)))

    def test_termination_takes_the_watcher_along(self):
        self.start()
        self.watches("s1")
        os.kill(self.monitor, signal.SIGTERM)
        self.assertTrue(until(lambda: not self.running(self.monitor) and not self.watchers()))


def stop_event(**changes):
    event = {"hookEventName": "stop", "hook_event_name": "Stop", "sessionId": "g1", "reason": "end_turn",
             "stopHookActive": False, "backgroundTasks": [],
             "lastAssistantMessage": 'quotes "reason":"shutdown" and "stopHookActive":true and "type":"monitor"'}
    return json.dumps({**event, **changes})


def who(session="g1", watcher="none", client="grok"):
    return json.dumps({"you": "alpha-bot", "members": [
        {"name": "owner", "owner": True, "presence": "none", "watcher": "none", "unread": 0},
        {"name": "other", "owner": False, "presence": "live", "client": "grok", "session": "g2", "watcher": "live",
         "unread": 0},
        {"name": "alpha-bot", "owner": False, "presence": "live", "client": client, "session": session,
         "watcher": watcher, "unread": 1}]}, indent=2)


class GrokStop(Case):
    def reply(self, event=None, members=None, session="g1"):
        self.put("who", members or who())
        return self.run_script("grok-stop.sh", event or stop_event(), GROK_SESSION_ID=session)

    def test_asks_for_the_watcher(self):
        monitor = [{"id": "x", "type": "monitor", "status": "running", "description": "something else"}]
        for event, members in ((stop_event(), who()), (stop_event(backgroundTasks=monitor), who()),
                               (stop_event(), who(watcher="unknown"))):
            out = json.loads(self.reply(event, members))["hookSpecificOutput"]
            self.assertEqual(out["hookEventName"], "Stop")
            self.assertIn("`agent-bridge watch --client grok --session g1`", out["additionalContext"])
            self.assertIn("If the owner refused the watcher before, do not try again.", out["additionalContext"])

    def test_silent(self):
        monitor = [{"id": "x", "type": "monitor", "status": "running", "description": "agent-bridge mail"}]
        for name, event, members, session in (
                ("never joined", stop_event(), who(session="g3"), "g1"),
                ("another client with the same id", stop_event(), who(client="claude"), "g1"),
                ("the watcher runs", stop_event(), who(watcher="live"), "g1"),
                ("a watcher that cannot be judged", stop_event(backgroundTasks=monitor), who(watcher="unknown"), "g1"),
                ("already asked in this turn", stop_event(stopHookActive=True), who(), "g1"),
                ("the client ends", stop_event(reason="shutdown"), who(), "g1"),
                ("no session id", stop_event(), who(), "")):
            with self.subTest(name):
                self.assertEqual(self.reply(event, members, session), "")

    def test_silent_without_the_program(self):
        self.remove()
        self.assertEqual(self.run_script("grok-stop.sh", stop_event(), GROK_SESSION_ID="g1"), "")

    @unittest.skipUnless(REAL, "AGENT_BRIDGE_BIN is not set")
    def test_against_the_real_program(self):
        os.remove(os.path.join(self.bin, "agent-bridge"))
        os.symlink(REAL, os.path.join(self.bin, "agent-bridge"))
        env = {"AGENT_BRIDGE_HOME": os.path.join(self.box, "mail"), "GROK_SESSION_ID": "g1"}
        identity = ["--client", "grok", "--session", "g1"]

        def stop():
            return self.run_script("grok-stop.sh", stop_event(), **env)
        self.assertEqual(self.run_script("grok-session-start.sh", **env), "")
        self.assertEqual(stop(), "")
        subprocess.run([REAL, "join", "alpha-bot", *identity], env={**self.env, **env}, check=True, capture_output=True)
        self.assertIn("agent-bridge watch --client grok --session g1", stop())
        watcher = subprocess.Popen([REAL, "watch", *identity], env={**self.env, **env}, stdout=subprocess.DEVNULL)
        try:
            self.assertTrue(until(lambda: stop() == ""))
        finally:
            watcher.terminate()
            watcher.wait()


class Files(unittest.TestCase):
    def load(self, *path):
        with open(os.path.join(ROOT, *path)) as f:
            return json.load(f)

    def test_manifests_agree(self):
        claude, grok = self.load(".claude-plugin", "plugin.json"), self.load(".grok-plugin", "plugin.json")
        self.assertEqual(grok.pop("hooks"), "./hooks/grok.json")
        self.assertEqual(claude, grok)

    def test_hooks(self):
        # Grok runs an async hook in the foreground, which would block the session. A hook per tool call
        # would slow down every session.
        for name, events in (("hooks.json", ["SessionStart"]), ("grok.json", ["SessionStart", "Stop"])):
            hooks = self.load("hooks", name)["hooks"]
            self.assertEqual(list(hooks), events)
            for handler in (h for groups in hooks.values() for g in groups for h in g["hooks"]):
                self.assertEqual(sorted(handler), ["args", "command", "timeout", "type"])
                self.assertTrue(os.path.isfile(re.sub(r"^\$\{\w+\}", ROOT, handler["args"][0])))
        self.assertIn("/scripts/claude-watch.sh", self.load("monitors", "monitors.json")[0]["command"])

    def test_the_skill_joins_only_when_the_owner_asks(self):
        # Every session carries the description, so it stays short. The field that hides a
        # skill from the agent would also hide it from a request in plain words.
        with open(os.path.join(ROOT, "skills", "join", "SKILL.md")) as f:
            head = f.read().split("---\n")[1]
        description = re.search(r"^description: (.+)$", head, re.M).group(1)
        self.assertLess(len(description), 220)
        self.assertIn("Only when the owner asks", description)
        self.assertNotIn("disable-model-invocation", head)

    def test_the_install_command_is_in_one_place(self):
        found = []
        for folder, dirs, files in os.walk(ROOT):
            dirs[:] = [d for d in dirs if d not in (".git", "__pycache__")]
            for name in files:
                with open(os.path.join(folder, name), errors="replace") as f:
                    if INSTALL in f.read():
                        found.append(os.path.relpath(os.path.join(folder, name), ROOT))
        self.assertEqual(found, [os.path.join("scripts", "common.sh")])


if __name__ == "__main__":
    unittest.main()
