#!/bin/sh
# Sync the declared shared agent skills and install missing Claude Code plugins.
# Existing declared skills are left alone so updates stay manual (`skills update -g`,
# `claude plugin update`), while undeclared skills tracked in ~/.agents/.skill-lock.json
# and broken symlinks into ~/.agents/skills are pruned. Run through `make agents`,
# which puts the mise tools (skills, claude) on PATH and sets AGENTS_SKIP_AGY=1 on
# work roles, where agy-plugin-cc (agy-run) stays uninstalled.
set -eu

agents_dir="$HOME/.agents/skills"
lock_file="$HOME/.agents/.skill-lock.json"
claude_dir="$HOME/.claude/skills"
gemini_dir="$HOME/.gemini/config/skills"
desired_skills=

# install_skills <source> <name>...: install the named skills that lack the
# shared copy or an agent link, for Claude Code, Codex, pi, and Antigravity.
install_skills() {
	source=$1
	shift
	missing=
	for name in "$@"; do
		desired_skills="$desired_skills $name"
		for dir in "$claude_dir" "$gemini_dir"; do
			if [ -e "$dir/$name" ] && [ ! -L "$dir/$name" ]; then
				# Retire legacy plain directories migrated to skills-managed symlinks.
				rm -rf "${dir:?}/${name:?}"
			fi
		done
		if [ ! -e "$agents_dir/$name" ]; then
			missing="$missing $name"
		else
			if [ ! -e "$claude_dir/$name" ]; then
				# Relink locally; reinstalling would replace the shared copy.
				mkdir -p "$claude_dir"
				ln -sfn "../../.agents/skills/$name" "$claude_dir/$name"
			fi
			if [ ! -e "$gemini_dir/$name" ]; then
				mkdir -p "$gemini_dir"
				ln -sfn "../../../.agents/skills/$name" "$gemini_dir/$name"
			fi
		fi
	done
	[ -n "$missing" ] || return 0
	# shellcheck disable=SC2086 # $missing is a word list
	skills add -g "$source" -s $missing -a claude-code codex pi antigravity -y
	for name in $missing; do
		if [ ! -e "$agents_dir/$name" ] || [ ! -e "$claude_dir/$name" ] || [ ! -e "$gemini_dir/$name" ]; then
			echo "install-agents: $name from $source is still missing" >&2
			exit 1
		fi
	done
}

# prune_skills: remove skills-managed global skills no longer declared above,
# plus any broken symlinks into ~/.agents/skills left behind by other agents.
prune_skills() {
	if [ -f "$lock_file" ]; then
		locked=$(jq -r '.skills // {} | keys[]' "$lock_file")
		stale=
		for name in $locked; do
			case " $desired_skills " in
				*" $name "*) ;;
				*) stale="$stale $name" ;;
			esac
		done
		if [ -n "$stale" ]; then
			# shellcheck disable=SC2086 # $stale is a word list
			skills remove -g $stale -y
			for name in $stale; do
				if [ -e "$agents_dir/$name" ] || [ -L "$agents_dir/$name" ] ||
					[ -e "$claude_dir/$name" ] || [ -L "$claude_dir/$name" ] ||
					[ -e "$gemini_dir/$name" ] || [ -L "$gemini_dir/$name" ]; then
					echo "install-agents: $name is still present after removal" >&2
					exit 1
				fi
			done
		fi
	fi

	for dir in "$claude_dir" "$HOME/.pi/agent/skills" "$HOME/.gemini/config/skills"; do
		[ -d "$dir" ] || continue
		for link in "$dir"/*; do
			[ -L "$link" ] && [ ! -e "$link" ] || continue
			case "$(readlink "$link")" in
				*/.agents/skills/*) rm "$link" ;;
			esac
		done
	done
}

install_skills shuymn/skills \
	commit create-pr doc-vocabulary extensible-by-design public-text reframe simplify toolchain triage-review
install_skills cloudflare/security-audit-skill security-audit
prune_skills

# Rex's skill and session hook for Claude Code and Codex; rerunning is a no-op.
# The Claude Code hook is also in modify_private_settings.json, which owns
# settings.json hooks. Outside a Rex terminal, use the server's bundled CLI.
rex=$(command -v rex ||
	ls "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex" 2>/dev/null ||
	true)
if [ -n "$rex" ]; then
	"$rex" skill setup --session-naming=false >/dev/null
	# Rex's xterm-rex terminfo entry, plus the ssh guard that sends a plain TERM
	# to hosts without it (one Include line at the top of ~/.ssh/config).
	"$rex" terminfo setup >/dev/null ||
		echo "install-agents: rex terminfo setup failed; continuing" >&2
else
	echo "install-agents: skip Rex setup; rex is not installed" >&2
fi

marketplaces=$(claude plugin marketplace list --json)
add_marketplace() {
	printf '%s' "$marketplaces" | jq -e --arg n "$1" 'any(.[]; .name == $n)' >/dev/null ||
		claude plugin marketplace add "$2"
}
add_marketplace claude-plugins-official anthropics/claude-plugins-official
add_marketplace shuymn-codex shuymn/codex-plugin-cc
[ "${AGENTS_SKIP_AGY:-}" = 1 ] || add_marketplace shuymn-agy shuymn/agy-plugin-cc
add_marketplace googlechrome GoogleChrome/modern-web-guidance

installed=$(claude plugin list --json)
is_installed() {
	printf '%s' "$installed" | jq -e --arg id "$1" 'any(.[]; .id == $id and .scope == "user")' >/dev/null
}
is_installed codex@shuymn-codex || claude plugin install codex@shuymn-codex
[ "${AGENTS_SKIP_AGY:-}" = 1 ] || is_installed agy@shuymn-agy || claude plugin install agy@shuymn-agy
is_installed modern-web-guidance@googlechrome || claude plugin install modern-web-guidance@googlechrome
# security-guidance reviews every stop with Opus; enable it per repository in
# .claude/settings.local.json where security review is worth that cost.
is_installed security-guidance@claude-plugins-official || claude plugin install security-guidance@claude-plugins-official
if [ "$(claude plugin list --json | jq '[.[] | select(.id == "security-guidance@claude-plugins-official" and .scope == "user")][0].enabled')" = true ]; then
	claude plugin disable --scope user security-guidance@claude-plugins-official
fi
