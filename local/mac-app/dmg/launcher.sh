#!/bin/bash
# Simeon, from the disk image (Simeon.dmg): the app dragged into Applications. Simeon lives in ~/Simeon, the
# app beside the rest of him, so this one is a way in: the first time, it sets ~/Simeon up from the copy it
# carries (Resources/Simeon.zip), with the same install.sh as the Terminal line (its checks, its quarantine
# clearing, keeping any plans already there); every time after, it just opens him. Updates replace ~/Simeon
# and never this, so it keeps working.
DEST="$HOME/Simeon"
APP="$DEST/local/mac-app/build/Simeon.app"
RES="$(cd "$(dirname "$0")/../Resources" && pwd)"

if [ -d "$APP" ]; then [ -n "${SIMEON_NO_OPEN:-}" ] && exit 0; exec open "$APP"; fi

case "$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' \n"(' | cut -c1-2)" in
  sv) SETUP="Simeon gör i ordning sig i din hemmapp. Det tar en halv minut."; FAILED="Simeon kunde inte göra i ordning sig"; OK="OK"
      DOCKQ="Ha kvar Simeon i Dock?"; DOCKM="Så är han ett klick bort."; NO="Inte nu"; YES="Behåll i Dock" ;;
  nl) SETUP="Simeon richt zichzelf in in je thuismap. Dat duurt een halve minuut."; FAILED="Simeon kon zichzelf niet inrichten"; OK="OK"
      DOCKQ="Simeon in je Dock houden?"; DOCKM="Dan is hij één klik weg."; NO="Niet nu"; YES="In Dock houden" ;;
  *)  SETUP="Simeon is setting himself up in your home folder. It takes half a minute."; FAILED="Simeon couldn't set himself up"; OK="OK"
      DOCKQ="Keep Simeon in your Dock?"; DOCKM="So he's one click away."; NO="Not now"; YES="Keep in Dock" ;;
esac
osascript -e "display notification \"$SETUP\" with title \"Simeon\"" >/dev/null 2>&1 || true

LOG="${TMPDIR:-/tmp}/simeon-setup.log"
# Simeon in the Dock, if they'd like: the real app in ~/Simeon (which updates keep at the same place), not this way in,
# so there's one squirrel in the Dock and not two. Asked once, after the first setup; never without a yes.
dock_offer() {
  local dom="${SIMEON_DOCK_DOMAIN:-com.apple.dock}" url="file://$APP/"
  defaults read "$dom" persistent-apps 2>/dev/null | grep -q "$DEST/local/mac-app/build/Simeon.app" && return
  local answer
  answer="$(osascript -e "display dialog \"$DOCKM\" with title \"$DOCKQ\" buttons {\"$NO\", \"$YES\"} default button \"$YES\" with icon POSIX file \"$RES/AppIcon.icns\" giving up after 120" 2>/dev/null)"
  case "$answer" in *"$YES"*) ;; *) return ;; esac
  defaults write "$dom" persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$url</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
  [ -z "${SIMEON_DOCK_DOMAIN:-}" ] && killall Dock 2>/dev/null
  return 0
}

# a file address, with its spaces written as %20: a second Simeon disk opens as "Simeon 1", and a raw space there
# made the install fail as if the download had ("Couldn't download Simeon")
ZIPURL="file://$(printf '%s' "$RES/Simeon.zip" | sed 's/%/%25/g; s/ /%20/g')"
if SIMEON_ZIP_URL="$ZIPURL" SIMEON_PLAIN=1 SIMEON_FROM_DMG=1 SIMEON_NO_OPEN=1 bash "$RES/install.sh" >"$LOG" 2>&1; then
  [ -n "${SIMEON_NO_DOCK:-}" ] || dock_offer
  [ -n "${SIMEON_NO_OPEN:-}" ] || open "$APP"
  exit 0
fi
why="$(grep '✗' "$LOG" | tail -1 | tr -d '\033' | sed 's/\[[0-9;]*m//g; s/^.*✗ *//' | tr -d '"\\')"   # no colour codes in the message
osascript -e "display alert \"$FAILED\" message \"${why:-$LOG}\" buttons {\"$OK\"}" >/dev/null 2>&1 || true
exit 1
