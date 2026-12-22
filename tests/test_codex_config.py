from pathlib import Path
import shutil
import subprocess
import tomllib
import unittest


REPO = Path(__file__).resolve().parents[1]
TEMPLATE = REPO / "home/dot_codex/modify_private_config.toml"


@unittest.skipUnless(shutil.which("chezmoi"), "chezmoi is not installed")
class CodexConfigTest(unittest.TestCase):
    def render(self, existing: str) -> str:
        body = "\n".join(
            line for line in TEMPLATE.read_text().splitlines() if line != "# chezmoi:modify-template"
        )
        p = subprocess.run(
            ["chezmoi", "execute-template", "--with-stdin", body],
            input=existing,
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(p.returncode, 0, p.stderr)
        return p.stdout

    def test_empty_config_disables_memories_and_sets_defaults(self):
        out = self.render("")
        parsed = tomllib.loads(out)
        self.assertIs(parsed["check_for_update_on_startup"], False)
        self.assertEqual(parsed["tool_output_token_limit"], 7000)
        self.assertIs(parsed["features"]["memories"], False)
        self.assertEqual(self.render(out), out)

    def test_schema_directive_stays_first_line(self):
        schema = "#:schema https://developers.openai.com/codex/config-schema.json"
        fresh = self.render(f'{schema}\n\nmodel = "gpt-6.3-astra"\n')
        self.assertEqual(fresh.splitlines()[0], schema)
        self.assertEqual(fresh.count("#:schema"), 1)
        self.assertEqual(self.render(fresh), fresh)

        misordered = self.render(
            f"check_for_update_on_startup = false\n{schema}\n\n[features]\nmemories = false\n"
        )
        self.assertEqual(misordered.splitlines()[0], schema)
        self.assertEqual(misordered.count("#:schema"), 1)
        self.assertIs(tomllib.loads(misordered)["check_for_update_on_startup"], False)
        self.assertEqual(self.render(misordered), misordered)

    def test_overrides_memories_true_in_features_table_only(self):
        existing = (
            'model = "gpt-6.3-astra"\n'
            "\n"
            "[other]\n"
            "memories = true\n"
            "\n"
            "[features]\n"
            "# keep other feature flags intact\n"
            "local_thread_store_compression = true\n"
            "memories = true\n"
            "\n"
            '[projects."/tmp/demo"]\n'
            'trust_level = "trusted"\n'
        )
        out = self.render(existing)
        parsed = tomllib.loads(out)
        self.assertIs(parsed["other"]["memories"], True)
        self.assertIs(parsed["features"]["memories"], False)
        self.assertIs(parsed["features"]["local_thread_store_compression"], True)
        self.assertEqual(parsed["projects"]["/tmp/demo"]["trust_level"], "trusted")
        self.assertEqual(self.render(out), out)

    def test_inserts_memories_false_into_existing_features_table(self):
        existing = (
            'model = "gpt-6.3-astra"\n'
            "\n"
            "[features]\n"
            "local_thread_store_compression = true\n"
        )
        out = self.render(existing)
        parsed = tomllib.loads(out)
        self.assertIs(parsed["features"]["memories"], False)
        self.assertIs(parsed["features"]["local_thread_store_compression"], True)
        self.assertEqual(self.render(out), out)

    def test_handles_dotted_features_keys(self):
        out_true = self.render("features.memories = true\nfeatures.other = true\n")
        parsed_true = tomllib.loads(out_true)
        self.assertIs(parsed_true["features"]["memories"], False)
        self.assertIs(parsed_true["features"]["other"], True)

        out_missing = self.render("features.other = true\n")
        parsed_missing = tomllib.loads(out_missing)
        self.assertIs(parsed_missing["features"]["memories"], False)
        self.assertIs(parsed_missing["features"]["other"], True)


if __name__ == "__main__":
    unittest.main()
