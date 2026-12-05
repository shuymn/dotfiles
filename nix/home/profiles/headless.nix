{ config, lib, pkgs, ... }:

let
  logFile = "${config.home.homeDirectory}/Library/Logs/rex-server.log";
  updateLogFile = "${config.home.homeDirectory}/Library/Logs/rex-server-update.log";
  serverDir = "${config.home.homeDirectory}/Library/Application Support/com.superlogical.rex/RexServer";
  agentLabel = "org.nix-community.home.rex-server";

  # Installs the server bundle that Rex.app carries, from the stable DMG. The
  # swap and restart run detached and back to back: stopping the server ends
  # the Rex pane this may run in, and a server left running beside a newer
  # on-disk CLI stops answering clients that come in over ssh. A client that
  # reconnects while the server is down can autostart a server outside launchd,
  # so for about 30 seconds the worker stops such a server until launchd owns
  # the running one; past that it logs a failure, and a rerun restarts again.
  # Shells the restarted server restores into existing panes, and their
  # children, have been refused by LAN hosts that new panes reach, likely by
  # macOS Local Network privacy, so the command says to retry in new panes.
  rex-server-update = pkgs.writeShellApplication {
    name = "rex-server-update";
    runtimeInputs = [ pkgs.curl ];
    text = ''
      versions=${lib.escapeShellArg "${serverDir}/Versions"}
      log=${lib.escapeShellArg updateLogFile}
      job="gui/$(id -u)/${agentLabel}"
      lan_note="If a restored pane gets 'connection refused' from a LAN host, retry in a new Rex pane."
      rex() { env -u REX_SERVER "$versions/Current/Rex Server.app/Contents/MacOS/rex" --autostart=false "$@"; }
      build_of() { /usr/bin/defaults read "$1/Contents/Info.plist" CFBundleVersion 2>/dev/null || true; }
      server_pid() { rex server status 2>/dev/null | awk '$1 == "pid:" { print $2 }' || true; }
      agent_pid() {
        local out
        out=$(/bin/launchctl print "$job" 2>/dev/null) || { echo unknown; return; }
        awk '$1 == "pid" && $2 == "=" { print $3 }' <<<"$out"
      }
      launchd_owns_server() {
        local server
        server=$(server_pid)
        [ -n "$server" ] && [ "$server" = "$(agent_pid)" ]
      }

      # Usage: rex-server-update --activate [BUILD]; BUILD is staged in Current.new.
      if [ "''${1-}" = --activate ]; then
        trap "" HUP INT TERM
        echo "== $(date) activating ''${2:-the installed build}"
        old=$(server_pid)
        if [ -z "$old" ]; then old=$(agent_pid); fi
        if [ "$old" = unknown ]; then
          echo "cannot read the server or launchd state; nothing changed." >&2
          exit 1
        fi
        if [ -n "''${2-}" ]; then
          if [ -e "$versions/Current" ]; then
            rm -rf "$versions/Current.old"
            mv "$versions/Current" "$versions/Current.old"
          fi
          mv "$versions/Current.new" "$versions/Current"
        fi
        rex server stop || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
          /bin/launchctl kickstart "$job" || true
          sleep 3
          server=$(server_pid)
          agent=$(agent_pid)
          if [ -n "$server" ] && [ "$server" = "$agent" ] && [ "$server" != "$old" ]; then
            echo "launchd runs the Rex server as pid $server."
            echo "$lan_note"
            rm -rf "$versions/Current.old"
            exit 0
          fi
          # Stop the old server if it survived, or one a client autostarted outside launchd.
          if [ -n "$server" ] && [ "$agent" != unknown ] && { [ "$server" != "$agent" ] || [ "$server" = "$old" ]; }; then
            rex server stop || true
          fi
        done
        echo "launchd does not own a running Rex server; the previous bundle, if any, is in Current.old." >&2
        exit 1
      fi

      if ! /bin/launchctl print "$job" >/dev/null 2>&1; then
        echo "$job is not loaded; log in to this Mac's desktop first." >&2
        exit 1
      fi
      tmp=$(mktemp -d)
      mnt="$tmp/mnt"
      trap '/usr/bin/hdiutil detach -quiet "$mnt" 2>/dev/null || true; rm -rf "$tmp"' EXIT
      curl -fL --progress-bar -o "$tmp/rex.dmg" \
        https://blob.superlogical.com/download/rex-app/stable/latest.dmg
      mkdir "$mnt"
      /usr/bin/hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mnt" "$tmp/rex.dmg"
      helper="$mnt/Rex.app/Contents/Helpers/Rex Server.rex"
      /usr/bin/codesign --verify --strict -R='identifier "com.superlogical.rex.server"
        and anchor apple generic and certificate leaf[subject.OU] = "AG92C3PT77"' "$helper"

      build=$(build_of "$helper")
      case $build in
        "" | *[!0-9]*)
          echo "unexpected build number '$build' in $helper" >&2
          exit 1
          ;;
      esac
      if [ "$build" = "$(build_of "$versions/Current/Rex Server.app")" ]; then
        if launchd_owns_server; then
          echo "Rex server build $build is already installed and running."
          exit 0
        fi
        build=""
        echo "Build is current, but launchd does not own the running server; restarting it."
      else
        rm -rf "$versions/Current.new"
        /usr/bin/ditto "$helper" "$versions/Current.new/Rex Server.app"
        echo "Installed build $build."
      fi

      echo "Restarting the server in the background (log: $log)."
      echo "$lan_note"
      nohup "$0" --activate "$build" >>"$log" 2>&1 &
    '';
  };
in
{
  # Login flows (gh, Claude Code) open a browser on this Mac, where nobody sees
  # it; `true` swallows the URL, which they also print for the Mac in front.
  home.sessionVariables.BROWSER = "true";

  home.packages = [ rex-server-update ];

  # Keeps a Rex server up from login so other Macs reach this one with `rex -S`.
  # Rex has no server-only build, Homebrew cask, or Nix package for macOS, and
  # `rex server install` does not support macOS, so `rex-server-update` installs
  # the bundle under serverDir; run it again for a newer Rex.
  launchd.agents.rex-server = {
    enable = true;
    config = {
      ProgramArguments = [
        "${serverDir}/Versions/Current/Rex Server.app/Contents/MacOS/rex"
        "server"
        "run"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ProcessType = "Interactive";
      StandardOutPath = logFile;
      StandardErrorPath = logFile;
    };
  };
}
