#!/usr/bin/env python3
"""A gate in warn mode must warn Claude, not only the user.

Claude Code puts `additionalContext` in Claude's context only when it sits inside `hookSpecificOutput`
next to the event's name; at the top level it is dropped without an error. These tests feed each gate the
event Claude Code sends and check what Claude would receive - in the shipped default mode.

Run: python3 -m unittest discover -s hooks/tests
"""

import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest

HOOKS = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
PLUGIN = os.path.dirname(HOOKS)


def tool_use(name, **inp):
    return {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": name, "input": inp}]}}


def user(text):
    return {"type": "user", "message": {"role": "user", "content": text}}


def skill(name):
    """What Claude Code records for a Skill call: the call, its result, then the SKILL.md it adds itself."""
    return [
        tool_use("Skill", skill=name),
        {"type": "user", "message": {"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": "t", "content": f"Launching skill: {name}"}]}},
        {"type": "user", "message": {"role": "user", "content": [
            {"type": "text", "text": "Base directory for this skill: /x"}]}, "isMeta": True},
    ]


class Case(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.project = os.path.join(self.tmp.name, "project")
        os.makedirs(os.path.join(self.project, "src"))
        self.git("init", "-q")
        self.write("src/A.java", "class A {}\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "init")

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, *args):
        subprocess.run(["git", "-C", self.project, "-c", "user.email=t@example.com", "-c", "user.name=t", *args],
                       check=True, capture_output=True)

    def write(self, rel, text):
        path = os.path.join(self.project, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
        return path

    def run_hook(self, script, event, *entries, mode=None, **payload):
        """-> (what Claude receives, what the user sees, exit code)"""
        transcript = os.path.join(self.tmp.name, "t.jsonl")
        with open(transcript, "w") as f:
            for e in entries:
                f.write(json.dumps(e, separators=(",", ":")) + "\n")
        env = {k: v for k, v in os.environ.items()
               if k not in ("QUALITY_CHECK_MODE", "ADK_BULK_READ_GATE", "ADK_REVIEW_GATE")}
        env.update(CLAUDE_PROJECT_DIR=self.project, CLAUDE_PLUGIN_ROOT=PLUGIN)
        if mode:
            env["QUALITY_CHECK_MODE"] = mode
        data = {"session_id": "s", "transcript_path": transcript, **payload}
        if event:
            data["hook_event_name"] = event
        out = subprocess.run(["bash", os.path.join(HOOKS, script)], input=json.dumps(data),
                             capture_output=True, text=True, env=env, timeout=60)
        if not out.stdout.strip():
            return "", "", out.returncode
        doc = json.loads(out.stdout)
        self.assertNotIn("additionalContext", doc, "Claude Code ignores it at the top level")
        specific = doc.get("hookSpecificOutput", {})
        if specific:
            self.assertEqual(specific["hookEventName"], event)
        self.assertNotIn("permissionDecision", specific if mode != "block" else {})
        return specific.get("additionalContext", ""), doc.get("systemMessage", ""), out.returncode

    def edit(self, *entries, **kw):
        return self.run_hook("edit-gates.sh", "PreToolUse", *entries, tool_name="Edit",
                             tool_input={"file_path": os.path.join(self.project, "src/A.java")}, **kw)


class WarningsReachClaude(Case):
    def both(self, result, text):
        claude, person, rc = result
        self.assertEqual(rc, 0)
        self.assertIn(text, claude)
        self.assertIn(text, person)
        return claude

    def test_edit_gates(self):
        claude = self.both(self.edit(user("go"), *skill("adk-adlc:bug-fix")), "[skill-gate]")
        self.assertIn("[checkpoint-gate]", claude)
        self.assertIn("the edit was not stopped", claude)

    def test_write_lint(self):
        self.both(self.run_hook("write-lint.sh", "PostToolUse", tool_name="Write", tool_input={
            "file_path": os.path.join(self.project, "src/A.java"), "content": 'String password = "hunter2hunter2";'}),
            "possible hardcoded secret")

    def test_bulk_read_gate_does_not_send_claude_to_read_the_file_again(self):
        big = self.write("big.txt", "x\n" * 400)
        claude = self.both(self.run_hook("bulk-read-gate.sh", "PreToolUse", tool_name="Read",
                                         tool_input={"file_path": big}), "[bulk-read-gate]")
        self.assertIn("this read went ahead, so use it", claude)

    def test_quality_gate(self):
        self.write("src/A.java", "class A { int x; }\n")
        self.both(self.run_hook("quality-gate.sh", "Stop", user("go"), stop_hook_active=False), "[quality-gate]")

    def test_review_gate(self):
        self.both(self.run_hook("review-gate.sh", "Stop", user("go"), *skill("adk-adlc:independent-review"),
                                stop_hook_active=False), "[review-gate]")

    def test_quick_change_scope_tells_the_user_only(self):
        self.write("src/A.java", "class A {\n" + "int x;\n" * 100 + "}\n")
        claude, person, rc = self.run_hook("quick-change-scope.sh", "Stop", stop_hook_active=False)
        self.assertEqual((claude, rc), ("", 0))
        self.assertIn("outgrew the quick path", person)

    def test_run_by_hand_without_an_event_still_prints_the_notice(self):
        self.write("src/A.java", "class A { int x; }\n")
        claude, person, _ = self.run_hook("quality-gate.sh", None, user("go"), stop_hook_active=False)
        self.assertEqual(claude, "")
        self.assertIn("[quality-gate]", person)


class StopWarningsCannotLoop(Case):
    """A Stop warning gives Claude another turn, so each one must be bounded."""

    STOP_HOOKS = ("quality-gate.sh", "review-gate.sh", "quick-change-scope.sh")

    def test_silent_while_the_turn_is_already_continuing(self):
        self.write("src/A.java", "class A {\n" + "int x;\n" * 100 + "}\n")
        for hook in self.STOP_HOOKS:
            with self.subTest(hook):
                self.assertEqual(self.run_hook(hook, "Stop", user("go"), *skill("adk-adlc:independent-review"),
                                               stop_hook_active=True), ("", "", 0))

    def test_once_per_state_of_the_change(self):
        self.write("src/A.java", "class A { int x; }\n")
        first = self.run_hook("quality-gate.sh", "Stop", user("go"), stop_hook_active=False)
        again = self.run_hook("quality-gate.sh", "Stop", user("go"), stop_hook_active=False)
        self.assertIn("[quality-gate]", first[0])
        self.assertEqual(again, ("", "", 0))

    def test_every_registered_stop_hook_is_covered_here(self):
        found = set()
        files = [os.path.join(HOOKS, "hooks.json")]
        for base, _, names in os.walk(os.path.join(PLUGIN, "skills")):
            files += [os.path.join(base, n) for n in names if n == "SKILL.md"]
        for path in files:
            with open(path, encoding="utf-8") as f:
                text = f.read()
            if path.endswith(".json"):
                stop = json.dumps(json.loads(text)["hooks"].get("Stop", []))
            else:
                front = text.split("\n---", 1)[0]
                stop = front.split("\n  Stop:", 1)[1] if "\n  Stop:" in front else ""
            found |= set(re.findall(r"hooks/([\w-]+\.sh)", stop))
        self.assertEqual(found, set(self.STOP_HOOKS))


class SkillGateSeesALoadedSkill(Case):
    """Invoking a skill adds its SKILL.md as a `user` entry; that is not a new request."""

    OWNER = "adk-backend:java-spring-skill"

    def gate(self, *entries):
        shutil.rmtree(os.path.join(self.project, ".claude", "state"), ignore_errors=True)
        claude, _, _ = self.edit(*entries)
        return "[skill-gate]" in claude

    def test_loaded_through_the_skill_tool(self):
        self.assertFalse(self.gate(user("go"), *skill(self.OWNER)))

    def test_read_then_another_skill_is_invoked(self):
        read = tool_use("Read", file_path="/kit/skills/java-spring-skill/SKILL.md")
        self.assertFalse(self.gate(user("go"), read, *skill("adk-adlc:quick-change")))

    def test_a_skill_loaded_for_an_earlier_request_does_not_count(self):
        self.assertTrue(self.gate(user("go"), *skill(self.OWNER), user("now something else")))

    def test_never_loaded(self):
        self.assertTrue(self.gate(user("go"), *skill("adk-adlc:quick-change")))

    def test_block_mode_lets_the_edit_through_once_loaded(self):
        claude, person, _ = self.edit(user("go"), *skill(self.OWNER), mode="block")
        self.assertEqual((claude, person), ("", ""))


if __name__ == "__main__":
    unittest.main()
