#!/usr/bin/env python3
"""Every SKILL.md of the kit survives compaction whole.

When Claude Code compacts a conversation it carries each invoked skill over, but only its first 5,000
tokens (https://code.claude.com/docs/en/skills, "Skill content lifecycle"). What comes after is gone
without a notice - for a workflow, its tests, fix-loop limit and report. Measured on Claude Code 2.1.358,
the cut falls at about 4 characters per token; the limit here leaves a margin below that.

Run: python3 -m unittest discover -s skills/feature-development/scripts/tests
"""

import glob
import os
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", ".."))
LIMIT = 18000


class SkillSize(unittest.TestCase):
    def test_body_fits_what_compaction_keeps(self):
        paths = glob.glob(os.path.join(ROOT, "skills", "*", "SKILL.md")) \
            + glob.glob(os.path.join(ROOT, "plugins", "*", "skills", "*", "SKILL.md"))
        self.assertGreater(len(paths), 20)
        for path in paths:
            with self.subTest(os.path.relpath(path, ROOT)), open(path, encoding="utf-8") as f:
                body = f.read().split("\n---\n", 1)[1]
                self.assertLessEqual(len(body), LIMIT, "move detail to references/")


if __name__ == "__main__":
    unittest.main()
