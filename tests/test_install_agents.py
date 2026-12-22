import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts/install-agents.sh"


def _declared_skills():
    text = SCRIPT.read_text()
    joined = re.sub(r"\\\n\s*", " ", text)
    skills = []
    for line in joined.splitlines():
        m = re.match(r"^\s*install_skills\s+\S+\s+(.+)$", line)
        if m:
            skills.extend(m.group(1).split())
    return tuple(skills)


DECLARED_SKILLS = _declared_skills()

_NON_SHIM_PATHS = [p for p in os.environ.get("PATH", "").split(os.pathsep) if "mise/shims" not in p]
for _extra in ("/usr/bin", "/bin", "/opt/homebrew/bin"):
    if _extra not in _NON_SHIM_PATHS:
        _NON_SHIM_PATHS.append(_extra)
SEARCH_PATH = os.pathsep.join(_NON_SHIM_PATHS)


FAKE_SKILLS = """#!/bin/sh
set -eu
printf '%s\\n' "$*" >> "$MOCK_LOG"
cmd=$1
shift
agents_dir="$HOME/.agents/skills"
claude_dir="$HOME/.claude/skills"
gemini_dir="$HOME/.gemini/config/skills"
lock_file="$HOME/.agents/.skill-lock.json"

case "$cmd" in
add)
	# skills add -g <source> -s <name...> -a ... -y
	shift # -g
	source=$1
	shift
	shift # -s
	mkdir -p "$agents_dir" "$claude_dir" "$gemini_dir"
	[ -f "$lock_file" ] || printf '{"version":3,"skills":{}}\\n' > "$lock_file"
	while [ $# -gt 0 ] && [ "$1" != "-a" ]; do
		name=$1
		mkdir -p "$agents_dir/$name"
		ln -sfn "../../.agents/skills/$name" "$claude_dir/$name"
		ln -sfn "../../../.agents/skills/$name" "$gemini_dir/$name"
		tmp=$(mktemp)
		jq --arg n "$name" --arg s "$source" '.skills[$n] = {"source": $s}' "$lock_file" > "$tmp"
		mv "$tmp" "$lock_file"
		shift
	done
	;;
remove)
	# skills remove -g <name...> -y
	[ "${MOCK_REMOVE_NOOP:-0}" = 1 ] && exit 0
	shift # -g
	while [ $# -gt 0 ] && [ "$1" != "-y" ]; do
		name=$1
		rm -rf "$agents_dir/$name" "$claude_dir/$name" "$HOME/.gemini/config/skills/$name"
		if [ -f "$lock_file" ]; then
			tmp=$(mktemp)
			jq --arg n "$name" 'del(.skills[$n])' "$lock_file" > "$tmp"
			mv "$tmp" "$lock_file"
		fi
		shift
	done
	;;
*)
	echo "unexpected skills subcommand: $cmd" >&2
	exit 2
	;;
esac
"""


FAKE_CLAUDE = """#!/bin/sh
set -eu
case "$*" in
"plugin marketplace list --json")
	printf '[{"name":"claude-plugins-official"},{"name":"shuymn-codex"},{"name":"shuymn-agy"},{"name":"googlechrome"}]\\n'
	;;
"plugin list --json")
	printf '[{"id":"codex@shuymn-codex","scope":"user","enabled":true},{"id":"agy@shuymn-agy","scope":"user","enabled":true},{"id":"modern-web-guidance@googlechrome","scope":"user","enabled":true},{"id":"security-guidance@claude-plugins-official","scope":"user","enabled":false}]\\n'
	;;
*)
	echo "unexpected claude invocation: $*" >&2
	exit 2
	;;
esac
"""


FAKE_REX = """#!/bin/sh
set -eu
case "$*" in
"skill setup --session-naming=false")
	mkdir -p "$HOME/.agents/skills/rex"
	;;
"terminfo setup")
	;;
*)
	echo "unexpected rex invocation: $*" >&2
	exit 2
	;;
esac
"""


class InstallAgentsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name).resolve()
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.log = self.home / "skills.log"
        for command in ("jq", "ln", "ls", "mkdir", "mktemp", "mv", "readlink", "rm"):
            path = shutil.which(command, path=SEARCH_PATH)
            self.assertIsNotNone(path, f"{command} is required")
            (self.bin / command).symlink_to(path)
        self.write_mock("skills", FAKE_SKILLS)
        self.write_mock("claude", FAKE_CLAUDE)
        self.write_mock("rex", FAKE_REX)
        self.env = {
            "HOME": str(self.home),
            "PATH": str(self.bin),
            "MOCK_LOG": str(self.log),
        }

    def write_mock(self, name, body):
        path = self.bin / name
        path.write_text(body)
        path.chmod(0o755)

    def symlink(self, rel, target):
        path = self.home / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.symlink_to(target)
        return path

    def seed_declared(self, extra_locked=()):
        agents_dir = self.home / ".agents/skills"
        agents_dir.mkdir(parents=True, exist_ok=True)
        lock = {"version": 3, "skills": {}}
        for name in (*DECLARED_SKILLS, *extra_locked):
            (agents_dir / name).mkdir(exist_ok=True)
            self.symlink(f".claude/skills/{name}", f"../../.agents/skills/{name}")
            self.symlink(f".gemini/config/skills/{name}", f"../../../.agents/skills/{name}")
            lock["skills"][name] = {"source": "example/skills"}
        (self.home / ".agents/.skill-lock.json").write_text(json.dumps(lock))

    def run_script(self, extra_env=None):
        env = dict(self.env)
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["/bin/sh", str(SCRIPT)],
            env=env,
            capture_output=True,
            text=True,
            timeout=10,
        )

    def read_log(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_prunes_undeclared_locked_skills_and_preserves_declared_and_untracked(self):
        self.seed_declared(extra_locked=("grilling", "modern-web-guidance"))
        # Untracked shared skill (e.g. rex or local copy) must remain untouched.
        (self.home / ".agents/skills/local-custom").mkdir()
        gemini_link = self.home / ".gemini/config/skills/grilling"
        pi_link = self.symlink(".pi/agent/skills/grilling", "../../../.agents/skills/grilling")

        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)

        for retired in ("grilling", "modern-web-guidance"):
            self.assertFalse((self.home / ".agents/skills" / retired).exists())
            self.assertFalse((self.home / ".claude/skills" / retired).is_symlink())
        self.assertFalse(gemini_link.is_symlink())
        self.assertFalse(pi_link.is_symlink())

        for name in DECLARED_SKILLS:
            self.assertTrue((self.home / ".agents/skills" / name).is_dir())
            self.assertTrue((self.home / ".claude/skills" / name).is_symlink())
            self.assertTrue((self.home / ".gemini/config/skills" / name).is_symlink())
        self.assertTrue((self.home / ".agents/skills/rex").is_dir())
        self.assertTrue((self.home / ".agents/skills/local-custom").is_dir())

        lock = json.loads((self.home / ".agents/.skill-lock.json").read_text())
        self.assertEqual(sorted(lock["skills"].keys()), sorted(DECLARED_SKILLS))
        self.assertEqual(self.read_log(), ["remove -g grilling modern-web-guidance -y"])

    def test_prunes_broken_agent_skill_symlinks_only(self):
        self.seed_declared()
        pi_broken = self.symlink(".pi/agent/skills/grilling", "../../../.agents/skills/grilling")
        pi_valid = self.symlink(f".pi/agent/skills/{DECLARED_SKILLS[0]}", f"../../../.agents/skills/{DECLARED_SKILLS[0]}")
        gemini_broken = self.symlink(".gemini/config/skills/proofread", "../../../.agents/skills/proofread")
        # Broken symlink pointing outside ~/.agents/skills must not be touched.
        nix_broken = self.symlink(".claude/skills/claude-recall", "/nonexistent/nix/profile/claude-recall")

        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)

        self.assertFalse(pi_broken.is_symlink())
        self.assertTrue(pi_valid.is_symlink())
        self.assertFalse(gemini_broken.is_symlink())
        self.assertTrue(nix_broken.is_symlink())
        self.assertEqual(self.read_log(), [])

    def test_noop_when_declared_skills_match_lock(self):
        self.seed_declared()
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.read_log(), [])

    def test_installs_missing_and_relinks_claude_skill(self):
        self.seed_declared()
        first, second, third = DECLARED_SKILLS[:3]
        shutil.rmtree(self.home / ".agents/skills" / first)
        (self.home / ".claude/skills" / first).unlink()
        (self.home / ".gemini/config/skills" / first).unlink()
        (self.home / ".claude/skills" / second).unlink()
        (self.home / ".gemini/config/skills" / third).unlink()

        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)

        self.assertTrue((self.home / ".agents/skills" / first).is_dir())
        self.assertTrue((self.home / ".claude/skills" / first).is_symlink())
        self.assertTrue((self.home / ".gemini/config/skills" / first).is_symlink())
        self.assertEqual(os.readlink(self.home / ".claude/skills" / second), f"../../.agents/skills/{second}")
        self.assertEqual(os.readlink(self.home / ".gemini/config/skills" / third), f"../../../.agents/skills/{third}")
        self.assertEqual(len(self.read_log()), 1)
        self.assertTrue(self.read_log()[0].startswith("add -g "))
        self.assertIn("-a claude-code codex pi antigravity", self.read_log()[0])
        self.assertIn(first, self.read_log()[0])
        self.assertNotIn(second, self.read_log()[0])
        self.assertNotIn(third, self.read_log()[0])

    def test_migrates_legacy_plain_directory_in_claude_skills_to_symlink(self):
        self.seed_declared()
        target = DECLARED_SKILLS[0]
        legacy_dir = self.home / ".claude/skills" / target
        legacy_dir.unlink()
        legacy_dir.mkdir()
        (legacy_dir / "SKILL.md").write_text("legacy chezmoi copy\n")

        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(legacy_dir.is_symlink())
        self.assertEqual(os.readlink(legacy_dir), f"../../.agents/skills/{target}")

    def test_fails_when_retired_skill_remains_after_remove(self):
        self.seed_declared(extra_locked=("grilling",))
        result = self.run_script(extra_env={"MOCK_REMOVE_NOOP": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("grilling", result.stderr)


if __name__ == "__main__":
    unittest.main()
