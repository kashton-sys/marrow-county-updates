#!/bin/sh
# Marrow County launcher for Linux, by kashkfc.
# Does what the Windows launcher does, from the same online files: patch notes, updates, repair,
# save backups, going back a version. The game itself runs through Wine, so it is the very same
# program Windows players run, and both can join each other's games.
#
#   sh marrow-launcher.sh            window (needs zenity) or a menu in the terminal
#   sh marrow-launcher.sh play       start the game straight away
#   sh marrow-launcher.sh update     check, update or repair, then stop
#   sh marrow-launcher.sh old        time capsule: play an old version (add its name to skip the list)
#   also: check, backup, back, notes, text, help

set -u
umask 022
GAME="Marrow County.exe"
ONLINE="https://raw.githubusercontent.com/kashton-sys/marrow-county-updates/main"
KEEP=12
NL='
'

DIR=${MARROW_DIR:-$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)} || exit 1
CFG="$DIR/launcher.txt"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/marrow.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT
trap 'exit 130' INT TERM HUP

# ---------- talking to the player ----------
GUI=0
have() { command -v "$1" >/dev/null 2>&1; }
say() { printf '%s\n' "$*"; }
tell() { if [ "$GUI" = 1 ]; then zenity --info --no-markup --title="Marrow County" --width=420 --text="$1" 2>/dev/null; else say "$1"; fi; }
fail() { if [ "$GUI" = 1 ]; then zenity --error --no-markup --title="Marrow County" --width=420 --text="$1" 2>/dev/null; else say "$1" >&2; fi; return 1; }
ask() {
    if [ "$GUI" = 1 ]; then zenity --question --no-markup --title="Marrow County" --width=420 --text="$1" 2>/dev/null; return; fi
    printf '%s [y/N] ' "$1"; read -r yn || return 1; case $yn in [Yy]*) return 0 ;; esac; return 1
}

# ---------- settings, shared with the Windows launcher (launcher.txt) ----------
cfg() { v=; [ -f "$CFG" ] && v=$(tr -d '\r' <"$CFG" | sed -n "s/^$1=//p" | tail -n 1); printf '%s' "${v:-$2}"; }
setcfg() { { [ -f "$CFG" ] && tr -d '\r' <"$CFG" | grep -v "^$1="; printf '%s=%s\n' "$1" "$2"; } >"$TMP/cfg"; cat "$TMP/cfg" >"$CFG"; }
installed() { v=; [ -f "$DIR/version.txt" ] && v=$(tr -d '\r' <"$DIR/version.txt" | sed -n '/[^ ]/{s/^ *//;s/ *$//;p;q;}'); if [ -n "$v" ]; then printf '%s' "$v"; elif [ -f "$DIR/$GAME" ]; then printf older; else printf none; fi; }

# ---------- updates ----------
hash_of() { if have sha256sum; then sha256sum <"$1"; else shasum -a 256 <"$1"; fi | cut -c1-64; }
size_of() { wc -c <"$1" | tr -d ' '; }

# Updates may only touch the game's own files. Never saves, settings, backups or anything outside.
safe() {
    p=$1; [ -n "$p" ] && [ ${#p} -le 120 ] || return 1
    case $p in /* | */ | *//* | *\\* | *:* | *\** | *\?* | *\"* | *\<* | *\>* | *\|* | *"$NL"*) return 1 ;; esac
    case "/$p/" in */../* | */./* | *./* | *" /"*) return 1 ;; esac
    l=$(printf '%s' "$p" | tr 'A-Z' 'a-z')
    case $l in settings.txt | launcher.txt | crash.txt | saves/* | backups/* | "old versions"/*) return 1 ;; esac
    case $l in *.exe | *.txt | *.wav | *.png | *.dll) return 0 ;; esac; return 1
}

# fetch <name> <where to> <biggest it may be>
fetch() {
    WHY=; src=${FROM:-$(cfg source "$ONLINE")}
    case $src in
        [Hh][Tt][Tt][Pp][Ss]://*)
            url="${src%/}/$(printf '%s' "$1" | sed 's/%/%25/g;s/ /%20/g;s/#/%23/g')"
            if have curl; then curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 12 --max-time 900 --max-filesize "$3" -A MarrowLauncher -H 'Cache-Control: no-cache' -o "$2" "$url"
            elif have wget; then wget -q --https-only -T 20 -t 2 -U MarrowLauncher --no-cache -O "$2" "$url"
            else WHY="Error L12. This needs curl or wget. Install one of them with your package manager."; return 1; fi ;;
        [Hh][Tt][Tt][Pp]://*) WHY="Error L13. Use an https address. Plain http can be tampered with on the way."; return 1 ;;
        /*) cp -- "$src/$1" "$2" ;;
        *) cp -- "$DIR/$src/$1" "$2" ;;
    esac 2>"$TMP/err" || return 1
    [ "$(size_of "$2")" -le "$3" ]
}

# Reads update.txt into $TMP/files (hash|size|path), $NEW and $TMP/notes.
read_list() {
    tr -d '\r' <"$1" | sed '1s/^\xef\xbb\xbf//' >"$TMP/list"
    [ "$(sed -n '/[^ ]/{p;q;}' "$TMP/list")" = "MARROW-UPDATE 1" ] || { fail "Error L02. That is not a Marrow County update."; return 1; }
    NEW=$(sed -n '/^notes:$/q;s/^version=//p' "$TMP/list" | tail -n 1); sed -n '/^notes:$/q;s/^file=//p' "$TMP/list" >"$TMP/files"; sed '1,/^notes:$/d' "$TMP/list" >"$TMP/notes"
    [ -n "$NEW" ] && [ -s "$TMP/files" ] || { fail "Error L02. The update list is empty."; return 1; }
    while IFS='|' read -r h s p; do
        case $h in *[!0-9a-fA-F]*) h= ;; esac; case $s in '' | *[!0-9]*) h= ;; esac
        [ ${#h} -eq 64 ] && [ ${#s} -le 9 ] && [ "$s" -le 400000000 ] || { fail "Error L02. The update list is damaged."; return 1; }
        safe "$p" || { fail "Error L02. The update tries to write somewhere it should not: $p"; return 1; }
    done <"$TMP/files"
}
# Files that differ from what the update says they should be. The Windows launcher is left alone.
changed() {
    : >"$TMP/todo"
    while IFS='|' read -r h s p; do
        [ "$p" = "Marrow Launcher.exe" ] && continue; h=$(printf '%s' "$h" | tr 'A-F' 'a-f')
        if [ ! -f "$DIR/$p" ] || [ "$(size_of "$DIR/$p")" != "$s" ] || [ "$(hash_of "$DIR/$p")" != "$h" ]; then printf '%s|%s|%s\n' "$h" "$s" "$p" >>"$TMP/todo"; fi
    done <"$TMP/files"
}
# True when version $1 came before version $2.
older() { [ "$1" != "$2" ] || return 1; case "$1$2" in *[!0-9.]*) return 1 ;; esac; [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t . -k1,1n -k2,2n -k3,3n | head -n 1)" = "$1" ]; }

# Sets STATE to newest, newer, update or repair.
check() {
    STATE=; fetch update.txt "$TMP/update.txt" 2000000 || { fail "${WHY:-Error L01. Could not get the update list. Check your internet connection.}"; return 1; }
    read_list "$TMP/update.txt" || return 1; have_=$(installed)
    if older "$NEW" "$have_"; then STATE=newer; return 0; fi
    changed; if [ ! -s "$TMP/todo" ]; then STATE=newest; elif [ "$NEW" = "$have_" ]; then STATE=repair; else STATE=update; fi
}

running() { have pgrep && pgrep -f "Marrow County[.]exe" >/dev/null 2>&1; }

backup() {
    [ -d "$DIR/saves" ] && [ -n "$(ls -A "$DIR/saves" 2>/dev/null)" ] || return 2
    to="$DIR/backups/saves $(date '+%Y-%m-%d %H.%M.%S').000"; n=0; while [ -e "$to" ]; do n=$((n + 1)); to="${to%.*}.$(printf %03d $n)"; done
    mkdir -p "$to" && cp -p "$DIR/saves/"* "$to/" || return 1
    ls -1 "$DIR/backups" | grep '^saves ' | sort -r | tail -n +$((KEEP + 1)) | while IFS= read -r old; do rm -rf "$DIR/backups/$old"; done
}

# Puts the files from $1 (laid out like the game folder) in place, following the names in $2. Undoes it all if one fails.
swap() {
    : >"$TMP/done"
    while IFS= read -r p; do
        mkdir -p "$(dirname "$DIR/$p")"; rm -f "$DIR/$p.old"
        if { [ ! -f "$DIR/$p" ] || mv "$DIR/$p" "$DIR/$p.old"; } && cp "$1/$p" "$DIR/$p"; then printf '%s\n' "$p" >>"$TMP/done"
        else
            rm -f "$DIR/$p"; [ -f "$DIR/$p.old" ] && mv "$DIR/$p.old" "$DIR/$p"
            while IFS= read -r q; do rm -f "$DIR/$q"; [ -f "$DIR/$q.old" ] && mv "$DIR/$q.old" "$DIR/$q"; done <"$TMP/done"; return 1
        fi
    done <"$2"
    while IFS= read -r p; do rm -f "$DIR/$p.old"; done <"$2"
}

# Downloads everything first, checks it, then swaps.
install_() {
    running && { fail "Error L04. Close the game first, then update."; return 1; }
    rm -rf "$TMP/in"; mkdir -p "$TMP/in"; cut -d'|' -f3- "$TMP/todo" >"$TMP/names"; total=$(wc -l <"$TMP/names" | tr -d ' '); i=0
    while IFS='|' read -r h s p; do
        i=$((i + 1)); say "Getting $p ($i of $total)"; mkdir -p "$(dirname "$TMP/in/$p")"
        fetch "$p" "$TMP/in/$p" "$s" || { fail "${WHY:-Error L01. Could not download $p. Nothing was changed. Check your internet connection.}"; return 1; }
        [ "$(size_of "$TMP/in/$p")" = "$s" ] && [ "$(hash_of "$TMP/in/$p")" = "$h" ] || { fail "Error L03. $p arrived damaged. Nothing was changed. Try again."; return 1; }
    done <"$TMP/todo"
    backup; [ $? = 1 ] && { fail "Error L05. Could not back up your saves, so nothing was changed."; return 1; }
    was=$(installed); st="$DIR/backups/previous.new"; rm -rf "$st"; mkdir -p "$st/files" || { fail "Error L05. Cannot write in $DIR."; return 1; }; printf '%s' "$was" >"$st/info.txt"
    while IFS= read -r p; do if [ -f "$DIR/$p" ]; then mkdir -p "$(dirname "$st/files/$p")"; cp "$DIR/$p" "$st/files/$p" || { fail "Error L05. The disk may be full. Nothing was changed."; return 1; }; fi; done <"$TMP/names"
    swap "$TMP/in" "$TMP/names" || { rm -rf "$st"; fail "Error L05. Could not write the new files. The old version was put back."; return 1; }
    rm -rf "$DIR/backups/previous"; mv "$st" "$DIR/backups/previous"
}
update() {
    say "Looking for updates"; check || return 1
    case $STATE in
        newer) tell "You have a newer version than the one online." ;;
        newest) tell "You have the newest version, $NEW." ;;
        *) if install_; then tell "Now on version $NEW. Your saves were backed up first."; else return 1; fi ;;
    esac
}
previous() { [ -d "$DIR/backups/previous/files" ] && head -n 1 "$DIR/backups/previous/info.txt" 2>/dev/null | tr -d '\r'; }
go_back() {
    v=$(previous); [ -n "$v" ] || { fail "Error L07. There is no earlier version to go back to."; return 1; }; running && { fail "Error L04. Close the game first."; return 1; }
    ask "Put version $v back? Your saves are backed up first. A save made in the newer version may not open in the older one." || return 0
    backup; [ $? = 1 ] && { fail "Error L05. Could not back up your saves, so nothing was changed."; return 1; }; root="$DIR/backups/previous/files"
    (cd "$root" && find . -type f | sed 's|^\./||') | while IFS= read -r p; do safe "$p" && [ "$p" != "Marrow Launcher.exe" ] && printf '%s\n' "$p"; done >"$TMP/names"
    swap "$root" "$TMP/names" || { fail "Error L05. Could not put it back. Nothing was changed."; return 1; }
    grep -qx version.txt "$TMP/names" || rm -f "$DIR/version.txt"; rm -rf "$DIR/backups/previous"; tell "The earlier version is back."
}

# ---------- the game ----------
find_wine() { for w in "${MARROW_WINE:-}" wine wine64 wine-stable wine-development; do [ -n "$w" ] && have "$w" && { printf '%s' "$w"; return 0; }; done; return 1; }
wine_help() {
    c="Install Wine with your package manager."
    if have apt; then c="sudo apt install wine"; elif have dnf; then c="sudo dnf install wine"; elif have pacman; then c="sudo pacman -S wine wine-mono"; elif have zypper; then c="sudo zypper install wine"; fi
    fail "Error L11. The game needs Wine, which is free. Open a terminal and run:$NL$NL    $c$NL${NL}Then press Play again."
}
play() {
    [ -f "$DIR/$GAME" ] || { say "The game is not here yet, so it is downloaded first."; update || return 1; [ -f "$DIR/$GAME" ] || return 1; }
    running && { tell "The game is already open."; return 0; }; W=$(find_wine) || { wine_help; return 1; }
    # Its own small Windows folder, so nothing else you run in Wine is touched.
    WINEPREFIX=${MARROW_PREFIX:-${XDG_DATA_HOME:-$HOME/.local/share}/marrow-county/wine}; export WINEPREFIX; export WINEDEBUG=${WINEDEBUG:--all}
    if [ ! -f "$WINEPREFIX/system.reg" ]; then say "Getting Wine ready. This happens once and can take a few minutes. Say yes if it offers to install Mono."; mkdir -p "$WINEPREFIX"; "$W" wineboot -i || { fail "Error L11. Wine could not get ready."; return 1; }; fi
    say "Starting Marrow County"; cd "$DIR" || return 1; "$W" "$GAME"; code=$?
    [ $code = 0 ] || { fail "Error L06. The game stopped with an error ($code). If it never opened, Wine may be missing Mono: run  WINEPREFIX=\"$WINEPREFIX\" $W wineboot -u"; return 1; }
}

# ---------- time capsule: old versions, each in a folder of its own with its own saves ----------
HISTORY="https://raw.githubusercontent.com/kashton-sys/marrow-county-updates"
old_list() {
    fetch versions.txt "$TMP/versions" 200000 && [ "$(head -n 1 "$TMP/versions" | tr -d '\r')" = "MARROW-VERSIONS 1" ] || cp "$DIR/versions.txt" "$TMP/versions" 2>/dev/null || { fail "Error L09. Could not get the list of old versions. Check your internet connection."; return 1; }
    now=$(installed); : >"$TMP/olds"
    tr -d '\r' <"$TMP/versions" | sed 1d | while IFS='|' read -r n d w h a; do
        case $n in '' | .* | *. | *..* | *[!0-9A-Za-z.\ ]*) continue ;; esac; [ "$n" != "$now" ] && [ ${#h} -eq 64 ] || continue
        case $w in old/*..* | old/*/* | old/) continue ;; old/*) case $w in *[!0-9A-Za-z./-]*) continue ;; esac ;; *[!0-9a-f]*) continue ;; *) [ ${#w} -eq 40 ] || continue ;; esac
        printf '%s|%s|%s|%s|%s\n' "$n" "$d" "$w" "$h" "$a" >>"$TMP/olds"
    done; [ -s "$TMP/olds" ] || { fail "Error L09. There are no old versions in the list."; return 1; }
}
# Gets and plays one old version, by name. Runs in a subshell, so the real game folder is never the one being changed.
old_play() (
    line=$(awk -F'|' -v n="$1" '$1 == n { print; exit }' "$TMP/olds"); [ -n "$line" ] || { fail "Error L09. There is no old version called $1."; exit 1; }
    w=$(printf '%s' "$line" | cut -d'|' -f3); h=$(printf '%s' "$line" | cut -d'|' -f4 | tr 'A-F' 'a-f'); real=$DIR
    case $w in old/*) FROM=$(cfg source "$ONLINE"); case $FROM in [Hh][Tt][Tt][Pp]* | /*) ;; *) FROM="$DIR/$FROM" ;; esac; FROM="${FROM%/}/$w" ;; *) FROM="$HISTORY/$w" ;; esac
    DIR="$real/old versions/$1"; mkdir -p "$DIR" || { fail "Error L05. Cannot write in $real."; exit 1; }
    if [ ! -f "$DIR/update.txt" ] || [ "$(hash_of "$DIR/update.txt")" != "$h" ]; then
        fetch update.txt "$TMP/oldlist" 2000000 || { fail "${WHY:-Error L01. Could not get version $1. Check your internet connection.}"; exit 1; }
        [ "$(hash_of "$TMP/oldlist")" = "$h" ] || { fail "Error L03. Version $1 is not what it should be, so it was not installed."; exit 1; }
    else cp "$DIR/update.txt" "$TMP/oldlist"; fi
    read_list "$TMP/oldlist" || exit 1; changed; if [ -s "$TMP/todo" ]; then install_ || exit 1; fi; cp "$TMP/oldlist" "$DIR/update.txt"
    if [ -d "$real/sounds" ]; then mkdir -p "$DIR/sounds"; for s in "$real/sounds/"*.wav; do [ -f "$s" ] && [ ! -f "$DIR/sounds/${s##*/}" ] && cp "$s" "$DIR/sounds/"; done; fi
    if [ "${2:-}" = get ]; then say "Version $1 is in $DIR"; else play; fi
)
capsule() {
    old_list || return 1; warn="Not recommended for normal play. These are here to look back at. Old bugs are still in them, and you can only join friends on the same old version. Each has its own saves, so your real saves are never touched."
    if [ "$GUI" = 1 ]; then
        set --; while IFS='|' read -r n d w h a; do set -- "$@" "$n" "$d" "$a"; done <"$TMP/olds"
        n=$(zenity --list --title="Time capsule: old versions" --text="$warn" --width=640 --height=520 --column=Version --column=Date --column="What it brought" --ok-label=Play "$@" 2>/dev/null) || return 0
    else say "$warn"; awk -F'|' '{ printf "  %d  %s  %s  %s\n", NR, $1, $2, $5 }' "$TMP/olds"; printf 'Which one? (number, or Enter for none) '; read -r k || return 0; case $k in '' | *[!0-9]*) return 0 ;; esac; n=$(sed -n "${k}p" "$TMP/olds" | cut -d'|' -f1); fi
    [ -n "$n" ] && old_play "$n"
}

# ---------- everything else ----------
notes() { f="$DIR/Patch notes.txt"; [ -s "$TMP/notes" ] && f="$TMP/notes"; [ -f "$f" ] || { tell "No patch notes yet."; return; }; if [ "$GUI" = 1 ]; then zenity --text-info --title="Patch notes" --width=760 --height=560 --filename="$f" 2>/dev/null; else tr -d '\r' <"$f"; fi; }
guide() { f="$DIR/How to play.txt"; [ -f "$f" ] || { tell "The guide comes with the game. Update first."; return; }; if [ "$GUI" = 1 ]; then zenity --text-info --title="How to play" --width=760 --height=560 --filename="$f" 2>/dev/null; else tr -d '\r' <"$f"; fi; }
folder() { mkdir -p "$DIR/saves"; if have xdg-open; then xdg-open "$DIR" >/dev/null 2>&1; else tell "The game is in $DIR"; fi; }
share() {
    out="${XDG_DESKTOP_DIR:-$HOME}/Marrow County.tar.gz"; [ -d "$HOME/Desktop" ] && out="$HOME/Desktop/Marrow County.tar.gz"
    (cd "$DIR" && find . -type f | sed 's|^\./||') | while IFS= read -r p; do safe "$p" && printf '%s\n' "$p"; done >"$TMP/pack"; [ -f "$DIR/marrow-launcher.sh" ] && printf 'marrow-launcher.sh\n' >>"$TMP/pack"
    tar -czf "$out" -C "$DIR" -T "$TMP/pack" && tell "Made $out. Your saves are not in it."
}
shortcut() {
    d="${XDG_DATA_HOME:-$HOME/.local/share}/applications"; mkdir -p "$d"
    printf '[Desktop Entry]\nType=Application\nName=Marrow County\nComment=Marrow County, by kashkfc\nExec=sh "%s/marrow-launcher.sh"\nTerminal=false\nCategories=Game;\n' "$DIR" >"$d/marrow-county.desktop"; chmod +x "$d/marrow-county.desktop"
    if [ -d "$HOME/Desktop" ]; then cp "$d/marrow-county.desktop" "$HOME/Desktop/"; chmod +x "$HOME/Desktop/marrow-county.desktop"; fi; tell "Done. Look for Marrow County in your apps."
}
restore() {
    ls -1 "$DIR/backups" 2>/dev/null | grep '^saves ' | sort -r >"$TMP/baks"; [ -s "$TMP/baks" ] || { tell "No backups yet."; return; }
    if [ "$GUI" = 1 ]; then b=$(zenity --list --title="Restore saves" --width=460 --height=420 --column="Newest first" <"$TMP/baks" 2>/dev/null) || return 0
    else cat -n "$TMP/baks"; printf 'Which one? (number, or Enter for none) '; read -r k || return 0; case $k in '' | *[!0-9]*) return 0 ;; esac; b=$(sed -n "${k}p" "$TMP/baks"); fi
    [ -n "$b" ] && [ -d "$DIR/backups/$b" ] || return 0; running && { fail "Error L04. Close the game first."; return 1; }; ask "Replace your current saves with the ones from ${b#saves }? Your current saves are backed up first." || return 0
    rm -rf "$TMP/res"; cp -r "$DIR/backups/$b" "$TMP/res" && { backup; [ $? != 1 ]; } && mkdir -p "$DIR/saves" && cp "$TMP/res/"* "$DIR/saves/" && tell "Restored."
}
source_() {
    now=$(cfg source "$ONLINE"); if [ "$GUI" = 1 ]; then n=$(zenity --entry --title="Where updates come from" --width=560 --text="A folder on this PC, or a web address starting with https. Only use a place you trust." --entry-text="$now" 2>/dev/null) || return 0; else say "Now: $now"; printf 'New place (Enter keeps it): '; read -r n || return 0; fi
    [ -n "$n" ] && setcfg source "$n"
}

menu() {
    [ "$(cfg auto 1)" = 1 ] && { say "Looking for updates"; check; }
    while :; do
        v=$(installed); case $v in none) t="The game is not installed here yet" ;; older) t="An older version is installed" ;; *) t="Version $v, by kashkfc" ;; esac
        case ${STATE:-} in update) u="Update to version $NEW" ;; repair) u="Repair damaged or missing files" ;; newest) u="Check for updates (you have the newest)" ;; *) u="Check for updates" ;; esac; b=$(previous); [ -n "$b" ] && b="Go back to version $b"
        set -- "Play" "$u" "Patch notes" "How to play" "Back up my saves now" "Restore saves" "Make a copy for a friend" "Open the game folder" "Time capsule: old versions" "Add to my apps" "Change where updates come from"; [ -n "$b" ] && set -- "$@" "$b"
        if [ "$GUI" = 1 ]; then pick=$(zenity --list --hide-header --title="Marrow County" --text="$t" --width=460 --height=520 --column=x --ok-label=Go --cancel-label=Quit "$@" 2>/dev/null) || return 0; [ -n "$pick" ] || pick=Play
        else say ""; say "MARROW COUNTY   $t"; i=0; for x in "$@"; do i=$((i + 1)); say "  $i  $x"; done; say "  0  Quit"; printf '> '; read -r k || return 0; case $k in 0 | q | Q) return 0 ;; '' | *[!0-9]*) continue ;; esac; [ "$k" -le $# ] || continue; shift $((k - 1)); pick=$1; fi
        case $pick in
            Play) play; [ "$(cfg stay 0)" = 1 ] || return 0 ;; "$u") update; STATE=newest; [ -s "$TMP/todo" ] && [ "$(installed)" != "${NEW:-}" ] && STATE= ;; "Patch notes") notes ;; "How to play") guide ;;
            "Back up my saves now") backup; case $? in 0) tell "Your saves are backed up." ;; 2) tell "There are no saves to back up." ;; *) fail "Error L05. Could not back them up." ;; esac ;;
            "Restore saves") restore ;; "Make a copy for a friend") share ;; "Open the game folder") folder ;; "Time capsule: old versions") capsule ;; "Add to my apps") shortcut ;; "Change where updates come from") source_ ;; "$b") go_back; STATE= ;;
        esac
    done
}

[ "$(id -u)" = 0 ] && [ -z "${MARROW_ROOT_OK:-}" ] && { say "Do not run this as root. Run it as yourself."; exit 1; }
[ -w "$DIR" ] || { say "This folder cannot be written to: $DIR. Move the launcher into a folder of your own."; exit 1; }
case ${1:-} in
    play) play ;; update) update ;; back) go_back ;; old) if [ -n "${2:-}" ]; then old_list && old_play "$2" "${3:-}"; else capsule; fi ;; notes) notes ;; text) menu ;;
    check) check && say "$STATE $NEW" ;;
    backup) backup; case $? in 0) say "Your saves are backed up." ;; 2) say "There are no saves to back up." ;; *) exit 1 ;; esac ;;
    '') if have zenity && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then GUI=1; fi; menu ;;
    *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
