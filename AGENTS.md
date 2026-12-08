<!-- Keep durable repository constraints here. Update the relevant section when ownership or workflow boundaries change. -->

# AGENTS.md

`CLAUDE.md` links to this file. Shared home-level instructions live in `home/.chezmoitemplates/agents/AGENTS.md`, rendered into the Claude, Codex, and pi templates; add tool-specific instructions to that tool's template. Edit the source, not the copies.

This is one person's dotfiles for their own Macs. Prefer built-in tool features and small scripts over custom machinery, and size security fixes to a single-user threat model.

## Repo-Specific Rules

### Local Data and Activation

- Keep host-specific values in the git-ignored `host.toml` (created by `make host`), which both Nix and `.chezmoi.toml.tmpl` read; keep `nix/host.default.toml` generic. Evaluate the flake as `path:<checkout>`, as the Makefile does, because a `git+file` flake cannot see `host.toml`. Never commit real usernames, home directories, host names, or ComputerName values.
- Keep shared Git behavior in `home/dot_gitconfig`; identity, signing keys, allowed signers, and machine IDs belong in ignored local files under `~/.config/git/`.
- Keep chezmoi age encryption enabled in root `.chezmoi.toml.tmpl`. Never manage or commit `~/.config/age/key.txt`; back it up out-of-band.
- Activate Nix/Home Manager only through nix-darwin: `make switch`, or `make converge` to apply chezmoi, nix-darwin, mise, and agent extras in order. Do not add standalone `homeConfigurations` or recommend `home-manager switch` unless non-Darwin support is requested.
- Run `chezmoi apply` only when applying to the live home directory is intended; source edits alone do not imply activation.

### Configuration Ownership

- Keep dotfile target state under `home/**` and Home Manager limited to environment declarations plus the targets and activation steps listed in `nix/ownership.nix`; `make check` rejects anything else for every role and any chezmoi target that collides with that list. Extending the list is an ownership migration: move one direction and remove the other writer in the same change.
- Put daily interactive CLI groups in `nix/home/profiles/*.nix` and role-specific Homebrew packages in `nix/darwin/profiles/*.nix`; compose both per role in `nix/roles.toml`, the single role table shared by nix-darwin, Home Manager, and chezmoi. Keep Home Manager wiring in `nix/home/default.nix` and macOS base settings in `nix/darwin/profiles/common.nix`.
- Declare Nix daemon/client settings via `nix.settings` in `nix/darwin/profiles/common.nix`, not `home/dot_config/nix/nix.conf`.
- Keep chezmoi source state inside `home/**`; do not point managed targets back to repo-root dotfiles with symlink templates. Preserve root `.chezmoi.toml.tmpl` and `make chezmoi-config` so plain chezmoi commands use this checkout after bootstrap; rerun `make chezmoi-config` after changing `host.toml`, `nix/roles.toml`, or the template, because chezmoi keeps the rendered data.
- Keep root-template helpers under `scripts/**` bootstrap-safe: invoke through `/bin/sh`, use POSIX sh unless the caller explicitly selects another shell, and do not require executable bits for rendering.

### Package and Editor Changes

- Keep Homebrew for GUI apps and their required dependencies; manage standalone daily CLIs with Nix/Home Manager. A Nix CLI's private runtime dependencies stay in its Nix closure, separate from mise's development runtimes.
- Use mise for version-switched runtimes and pinned helper CLIs. Prefer `mise install`; existing `npm:`/`pipx:` entries may remain, but new global `npm:`/`pipx:`/`cargo:`/`go:`/`gem:` entries need an explicit exception reason.
- VS Code is a review-only editor: keep the cask in Darwin profiles, settings and keybindings in `home/Library/Application Support/Code/User/**` holding only non-default values, extension versions pinned in `home/.chezmoiscripts/run_onchange_after_install-vscode-extensions.sh.tmpl`, and language servers in Home Manager profiles referenced by absolute path so the Go extension runs Nix-built tools.
- Claude Code is pinned through mise; keep `autoUpdates: false` and `DISABLE_AUTOUPDATER=1`, which are intentional, rather than suggesting auto-update or the `stable` channel.

### Renovate and mise Updates

- Pin Hosted Renovate compatibility validation through `.github/renovate-version`; do not reintroduce self-hosting solely to pin Renovate.
- Keep Renovate's mise manager disabled. `home/dot_config/mise/config.toml` holds major-version ranges (pin an exact version with a reason comment to opt out of auto-updates), and `.github/workflows/mise-update.yml` advances `mise.lock` with `mise lock --bump`; major updates are manual range edits.
- Keep that job free of tool installs and tool execution, because it also holds the maintainer App token (current repository, contents and pull-requests write). Never expose that App secret/token to `pull_request` workflows or let Renovate run mise through `allowedUnsafeExecutions`/`postUpgradeTasks`.

### Agent Knowledge Upkeep

Sessions rewrite the live `~/.claude/skills/{hiden,toolchain,public-text}` in place; their source is `home/dot_claude/**` (`wasure` and `steward` are maintained directly in source). Left alone they drift back into sediment, so:

- Sync: `chezmoi add` each live edit into the source. A deleted file also needs a `.chezmoiremove` line. A new skill joins the `for skill in …` list in `executable_statusline.sh.tmpl` and the diff step of `wasure`, or its drift is never reviewed.
- Writing: before editing hiden, `toolchain`, `public-text`, `wasure` or `steward`, and when `wasure` reviews their diffs, read `.stack/writing.md` (wording, splits, prune pass). `stack-improve` reads it from the merged default branch through the `writing` key of `.stack/improve.toml`, so an edit takes effect at the next cycle run after it merges.

### Change-Specific Validation

| Change | Required check or reference |
| --- | --- |
| hiden, `toolchain`, `public-text`, `wasure` | `diff -rq "$(chezmoi source-path ~/.claude/skills/<name>)" ~/.claude/skills/<name>` is empty after `chezmoi add`; relative links in `references/` resolve. |
| `steward` agent | `diff -q "$(chezmoi source-path ~/.claude/agents/steward.md)" ~/.claude/agents/steward.md` is empty after `chezmoi add`. |
| Migrating unmanaged global CLIs | Run `make audit-cli-path` first; use PATH evidence to choose ownership. |
| Adding or renaming mise tools | Write the tool as a major-version range (`node = "24"`) and run `mise lock` in `home/dot_config/mise`. |
| Homebrew taps, formulae, or casks | Run `make check-brew` to check availability and compare installed formula leaves/casks with the generated Brewfile. |
| Nix or activation paths | Run `make check`; its flake checks evaluate Home Manager ownership for every role in `nix/roles.toml`. Run `make build` when the activated system changes. |
| Chezmoi source state | Run `chezmoi diff`; inspect the intended home-directory changes without applying them. |

### Documentation

- Keep `README.md` a concise bootstrap/entrypoint overview and avoid duplicating details discoverable from code, config, or git history.
- Follow [.agents/skills/skill-vocabulary/SKILL.md](.agents/skills/skill-vocabulary/SKILL.md) for documentation role boundaries, information-control policy, language split, and unified technical vocabulary across `README.md`, `docs/**`, and `home/dot_claude/skills/**`.

<!-- Maintenance: Update this file when skill or dotfile ownership changes. -->
