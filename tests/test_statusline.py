"""The rendered statusline with HOME in a temporary directory."""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
TEMPLATE = REPO / "home/dot_claude/executable_statusline.sh.tmpl"


def strip_ansi(text):
    return re.sub(r"\x1b\[[0-9;]*m", "", text).strip()


@unittest.skipUnless(shutil.which("chezmoi") and shutil.which("jq"), "needs chezmoi and jq")
class StatuslineTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with TEMPLATE.open() as tmpl:
            cls.rendered = subprocess.run(
                ["chezmoi", "--source", str(REPO / "home"), "execute-template"],
                stdin=tmpl,
                capture_output=True,
                text=True,
                check=True,
            ).stdout

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp()).resolve()
        self.addCleanup(shutil.rmtree, self.dir)
        self.script = self.dir / "statusline.sh"
        self.script.write_text(self.rendered)
        self.script.chmod(0o755)
        self.home = self.dir / "home"
        self.home.mkdir()
        self.work = self.dir / "repo"
        self.work.mkdir()
        subprocess.run(["git", "-C", str(self.work), "init", "-q"], check=True)

    def run_statusline(self):
        stdin = json.dumps(
            {
                "workspace": {"current_dir": str(self.work)},
                "model": {"display_name": "M"},
                "context_window": {"used_percentage": 12},
            }
        )
        out = subprocess.run(
            [str(self.script)],
            input=stdin,
            capture_output=True,
            text=True,
            cwd=self.work,
            env={**os.environ, "HOME": str(self.home)},
            check=True,
            timeout=30,
        ).stdout
        return strip_ansi(out).split(" | ")

    def memory_dir(self):
        key = re.sub(r"[^a-zA-Z0-9]", "-", str(self.work))
        mem = self.home / ".claude/projects" / key / "memory"
        mem.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "-C", str(mem), "init", "-q"], check=True)
        return mem

    def test_clean_repo_renders_without_pending_or_cycle_segments(self):
        parts = self.run_statusline()
        self.assertTrue(any("repo" in p and "via" in p for p in parts), parts)
        self.assertTrue(any(p.startswith("ctx ") for p in parts), parts)
        self.assertFalse(any(p.startswith("✎") or p.startswith("cycle") for p in parts), parts)

    def test_dirty_memory_git_repo_shows_pending_memory_mark(self):
        mem = self.memory_dir()
        (mem / "MEMORY.md").write_text("note\n")
        parts = self.run_statusline()
        self.assertIn("✎ memory", parts)


if __name__ == "__main__":
    unittest.main()
