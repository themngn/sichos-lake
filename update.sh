#!/usr/bin/env bash
# Deploys this repo's config onto the machine and keeps it in step: the one
# place that knows where every file goes. install.sh/sichos-setup.sh are for
# the *first* install of a machine only (packages, COPRs, services,
# interactive choices) and call `update.sh install` for the config files;
# after that, the git hooks in githooks/ (enabled by `git config
# core.hooksPath githooks`, which install.sh sets; off per machine with
# `git config sichos.autodeploy false`) run `update.sh` after every commit,
# amend, pull/merge, rebase and branch switch.
#
#   ./update.sh [latest]       deploy HEAD and follow it again (unpins)
#   ./update.sh switch <rev>   deploy any commit/tag/branch without checking it
#                              out, and pin it: the hooks stop following HEAD
#                              until `latest`
#   ./update.sh back           switch to the version deployed before this one
#   ./update.sh list [n]       recent commits; * = deployed, H = HEAD
#   ./update.sh status         deployed version, pin, pending system changes,
#                              parked conflicts, drift of deployed files
#   ./update.sh system         apply system-level changes (sudo): SDDM,
#                              Plymouth, polkit, kernel-install, firewalld,
#                              the hotspot's udev rule and NetworkManager
#                              drop-in, root's zsh files; installs whatever
#                              packages.txt / sichos-packages.txt lists that
#                              the machine lacks (packages, COPRs, Flatpak
#                              remote/apps, services); removes RETIRED_PACKAGES
#   ./update.sh packages [--check] [--worktree]
#                              just the packages part of `system` (install.sh
#                              runs it); --check only lists what's missing,
#                              --worktree reads the uncommitted lists
#   ./update.sh try [--force] [paths...]
#                              deploy the repo's UNCOMMITTED changes to user
#                              config files now, to see them live (new files,
#                              edits, deletions); again after more edits; a
#                              file reverted in the repo goes back too
#   ./update.sh undo [--all [--yes]] [--force] [paths...]
#                              put what `try` deployed back to the deployed
#                              commit's version; --all also every other
#                              deployed file that differs from it (backed up
#                              as .bak, asks first)
#   ./update.sh install        first install: deploy every user config at HEAD
#                              (a differing existing file is kept as .bak)
#   ./update.sh mark [rev]     record <rev> (default HEAD) as deployed without
#                              copying anything
#   ./update.sh system mark [rev]   same for the system files
#   ./update.sh info [--fetch] one JSON line describing the deployed version
#                              (the Control Center's Version tile); --fetch
#                              refreshes origin first if the last fetch is
#                              over 10 minutes old
#
# How it decides what to touch: it remembers the deployed commit
# (~/.local/state/sichos/deployed-rev; system files separately in
# system-rev) and diffs that against the target, so only files that changed
# between the two are looked at, a missed or failed run is caught up by the
# next one, and running it twice changes nothing. Files always come from the
# committed tree (`git show`), never the working copy, so uncommitted
# experiments are never deployed. Per changed file:
#   - deployed copy already equal to the target version: left alone
#   - equal to the deployed version's file, or missing: replaced/created
#     atomically (temp file in the same directory + rename, so a hot-reload
#     never sees a half-written file), keeping git's exec bit
#   - anything else = local edits (a fix being tested live, a deliberate
#     local change): NEVER overwritten -- the target version is parked under
#     ~/.local/state/sichos/update-conflicts/<repo path> for a manual merge
#     and reported; the parked copy is dropped once the deployed file matches
#   - deleted/renamed in the repo: the deployed copy is removed only if it's
#     unmodified (install.sh never deletes, so removed files used to linger)
#   - install.sh's per-machine edits of deployed hypr files (--alt, --vm,
#     non-Firefox browser, the hyprlock/hyprpaper $HOME expansion) and the
#     settings the shell's own UI stores inside deployed files (kitty.conf's
#     background_opacity, hyprsunset.conf's schedule times, hypridle.conf's
#     listeners) are carried over, detected from the deployed copy itself --
#     no record of install options or settings is needed
#   - system-level files need sudo, which a git hook can't prompt for: the
#     hooks only say that `./update.sh system` has something to apply
#   - monitors.lua (per-machine) is never replaced once it exists, and
#     desktop-overrides/ (and, for `system`, root's zsh files and the
#     firewalld service) only update copies install.sh actually deployed
# `try` keeps a list of what it deployed (~/.local/state/sichos/live.tsv:
# repo path + checksum of the deployed file, or "deleted"): only files it
# put there (checksum still matches) or untouched ones are replaced by a later
# try/undo, and the hooks keep a still-uncommitted live file as it is (a note,
# not a conflict) and drop it from the list once a commit makes it match.
# A file that couldn't be written leaves the recorded version where it was,
# so the next run retries it. Output is also appended to
# ~/.local/state/sichos/update.log; problems (conflicts, pending system
# changes, a failed quickshell reload) also raise a desktop notification.
#
# Test knobs: SICHOS_SYSROOT=<dir> prefixes every system path, SICHOS_SUDO=""
# runs `system` without sudo (and skips its initramfs/firewall/boot-entry
# follow-ups, which only make sense on the real system).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Hooks run with GIT_DIR/GIT_INDEX_FILE/... set for the hook's repo; git -C
# below must resolve this checkout on its own.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX GIT_COMMON_DIR
git() { command git -C "$HERE" "$@"; }

STATE="${XDG_STATE_HOME:-$HOME/.local/state}/sichos"
STAMP="$STATE/deployed-rev"
SYS_STAMP="$STATE/system-rev"
PIN="$STATE/deployed-pinned"
HISTORY="$STATE/deploy-history"
CONFLICTS="$STATE/update-conflicts"
LOG="$STATE/update.log"
LIVE="$STATE/live.tsv"
mkdir -p "$STATE"

SYSROOT="${SICHOS_SYSROOT:-}"
SUDO="${SICHOS_SUDO-sudo}"
as_root() { if [ -n "$SUDO" ]; then "$SUDO" "$@"; else "$@"; fi; }

# The quickshell reload check and notifications only make sense against the
# real session, not a test run with HOME pointed elsewhere.
REAL_HOME=0
[ "$HOME" = "$(getent passwd "$(id -u)" | cut -d: -f6)" ] && REAL_HOME=1

die() { echo "update.sh: $*" >&2; exit 1; }
resolve() { git rev-parse --verify -q "$1^{commit}"; }
short() { git rev-parse --short "$1" 2>/dev/null || echo "${1:0:7}"; }
tilde() { echo "${1/#"$HOME"/\~}"; }
# $1 stamp file -> the recorded commit; 1 = none recorded, 2 = not in repo
read_stamp() {
    local rev
    [ -s "$1" ] || return 1
    rev="$(head -n1 "$1")"
    resolve "$rev" >/dev/null || return 2
    echo "$rev"
}
deployed_rev() { read_stamp "$STAMP"; }

notify_problem() {
    [ "$REAL_HOME" -eq 1 ] && command -v notify-send >/dev/null 2>&1 && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}${XDG_RUNTIME_DIR:-}" ] \
        && notify-send -a "SichOS update" -i dialog-warning "SichOS config update" "$1" 2>/dev/null
    return 0
}

lock() {
    # Two hooks can fire back to back (pull --rebase: post-checkout, then
    # post-rewrite); serialize instead of interleaving copies.
    exec 9>"$STATE/update.lock"
    flock -w 60 9 || die "another update is still running"
}

# $1 stamp file, $2 rev
write_stamp() {
    printf '%s\n' "$2" > "$1.tmp" && mv -f "$1.tmp" "$1" || return 1
    # A ref keeps the recorded commit from being garbage-collected if history
    # is rewritten (rebase/force-push), so the next diff still has its base.
    git update-ref "refs/sichos/$(basename "$1")" "$2" 2>/dev/null
    return 0
}
set_stamp() {
    write_stamp "$STAMP" "$1" || return 1
    printf '%s %s\n' "$(date -Is)" "$1" >> "$HISTORY"
}

# ---------------------------------------------------------------- mapping

# repo path -> deployed path (prints nothing for non-user-level files)
dest_for() {
    case "$1" in
        hypr/*/*) ;;   # only hypr/'s top level is config
        hypr/*) echo "$HOME/.config/hypr/${1#hypr/}" ;;
        quickshell/*) echo "$HOME/.config/quickshell/${1#quickshell/}" ;;
        kitty/kitty.conf) echo "$HOME/.config/kitty/kitty.conf" ;;
        qt6ct/qt6ct.conf) echo "$HOME/.config/qt6ct/qt6ct.conf" ;;
        hyprquickframe/theme.toml) echo "$HOME/.config/hyprquickframe/theme.toml" ;;
        fastfetch/*) echo "$HOME/.config/fastfetch/${1#fastfetch/}" ;;
        fontconfig/*) echo "$HOME/.config/fontconfig/${1#fontconfig/}" ;;
        nvim/init.lua) echo "$HOME/.config/nvim/init.lua" ;;
        themes/*) echo "$HOME/.local/share/themes/${1#themes/}" ;;
        applications/mimeapps.list) echo "$HOME/.local/share/applications/mimeapps.list" ;;
        applications/*.desktop) echo "$HOME/.local/share/applications/${1#applications/}" ;;
        desktop-overrides/*.desktop) echo "$HOME/.local/share/applications/${1#desktop-overrides/}" ;;
        autostart-overrides/*) echo "$HOME/.config/autostart/${1#autostart-overrides/}" ;;
        zsh/.zshrc) echo "$HOME/.zshrc" ;;
        zsh/.zsh_plugins.txt) echo "$HOME/.zsh_plugins.txt" ;;
        zsh/prompt.toml) echo "$HOME/.config/prompt.toml" ;;
        wallpaper/wallpaper.jpg) echo "$HOME/Pictures/wallpaper.jpg" ;;
    esac
}

# Whether a deployed path is skipped entirely: per-machine monitors.lua once
# it exists, and desktop overrides install.sh never deployed (they're
# conditional on the app being selected).
skipped() {
    local rel="$1" dest="$2"
    [ "$rel" = hypr/monitors.lua ] && [ -e "$dest" ] && return 0
    [[ "$rel" == desktop-overrides/* ]] && [ ! -e "$dest" ] && return 0
    return 1
}

# repo path -> system path. A file can map both ways (the wallpaper is also
# SDDM's background, zsh files are also root's). Keep in sync with
# install.sh's system steps.
sys_dest_for() {
    local d=""
    case "$1" in
        plymouth/unlock/*) d="/usr/share/plymouth/themes/unlock/${1#plymouth/unlock/}" ;;
        polkit/*) d="/etc/polkit-1/rules.d/${1#polkit/}" ;;
        sddm/sichos/*) d="/usr/share/sddm/themes/sichos/${1#sddm/sichos/}" ;;
        sddm/10-theme.conf) d="/etc/sddm.conf.d/10-theme.conf" ;;
        sddm/sysconfig-sddm) d="/etc/sysconfig/sddm" ;;
        kernel-install.d/*) d="/etc/kernel/install.d/${1#kernel-install.d/}" ;;
        firewalld/*) d="/etc/firewalld/services/${1#firewalld/}" ;;
        udev/*) d="/etc/udev/rules.d/${1#udev/}" ;;
        NetworkManager/*) d="/etc/NetworkManager/conf.d/${1#NetworkManager/}" ;;
        wallpaper/wallpaper.jpg) d="/usr/share/sddm/themes/sichos/background.jpg" ;;
        zsh/.zshrc) d="/root/.zshrc" ;;
        zsh/.zsh_plugins.txt) d="/root/.zsh_plugins.txt" ;;
        zsh/prompt.toml) d="/root/.config/prompt.toml" ;;
    esac
    [ -n "$d" ] && echo "$SYSROOT$d"
}
# Only updated where install.sh deployed them: root's zsh setup, and the
# LocalSend firewalld service (only installed with LocalSend + firewalld).
sys_conditional() { [[ "$1" == zsh/* || "$1" == firewalld/* ]]; }
# Whether `system` has anything to do for this repo path
sys_relevant() {
    [ -n "$(sys_dest_for "$1")" ] || [[ "$1" == cage/* ]]
}

# repo paths `system` would act on between $1 and $2, one per line
sys_changes() {
    local rel
    git diff --no-renames --name-only "$1" "$2" | while IFS= read -r rel; do
        if sys_relevant "$rel"; then echo "$rel"; fi
    done
}

# Adds the lock screen's screen-off listeners to hypridle.conf $1, the same
# text IdleSettings.qml writes (see patch_like_deployed's hypridle case)
add_locked_off() {
    local file="$1" lock t
    sed -i -E 's/hl\.dispatch\(hl\.dsp\.dpms\("(on|off)"\)\)/SichosDpms.\1()/g' "$file"
    lock="$(grep -B1 -E '^ *on-timeout *= *pidof hyprlock' "$file" | sed -n 's/^ *timeout *= *\([0-9]*\).*/\1/p' | head -1)"
    for t in 30 ${lock:+$((lock + 30))}; do
        printf '\nlistener {\n    timeout = %s\n' "$t"
        [ "$t" = 30 ] && printf '    ignore_inhibit = true\n'
        printf '    on-timeout = pgrep -x hyprlock >/dev/null && %s\n' "hyprctl eval 'SichosDpms.off()'"
        printf '    on-resume = %s\n}\n' "hyprctl eval 'SichosDpms.on()'"
    done >> "$file"
}

# Re-applies install.sh's deploy-time edits of hypr files, and settings the
# shell's UI keeps in deployed files, to $2 (a staged copy of repo file $1),
# detecting them from $3 (the deployed copy). Keep in sync with install.sh's
# hypr/browser steps and the UI code named below.
patch_like_deployed() {
    local rel="$1" file="$2" ref="$3" id
    case "$rel" in
        hypr/hyprlock.conf|hypr/hyprpaper.conf)
            sed -i "s|\$HOME|$HOME|g" "$file" ;;
        hypr/keybindings.lua)
            if [ -f "$ref" ] && grep -q '^local mainMod = "ALT"' "$ref"; then
                sed -i 's/local mainMod = "SUPER"/local mainMod = "ALT"/' "$file"
            fi ;;
        hypr/env.lua)
            if [ -f "$ref" ] && grep -q 'WLR_RENDERER' "$ref" && ! grep -q 'WLR_RENDERER' "$file"; then
                sed -i '/hl\.env("HYPRCURSOR_SIZE"/a hl.env("WLR_RENDERER", "pixman")\nhl.env("LIBGL_ALWAYS_SOFTWARE", "1")' "$file"
            fi ;;
        kitty/kitty.conf)
            # Runtime state, not config: the bar's transparency toggle
            # (toggle-transparency.py) rewrites this line in the deployed file
            if [ -f "$ref" ]; then
                id="$(grep -m1 '^background_opacity ' "$ref")"
                [ -n "$id" ] && sed -i "s|^background_opacity .*|$id|" "$file"
            fi ;;
        hypr/hyprsunset.conf)
            # The Night Light schedule: SunsetPopup.qml rewrites the
            # "time = H:MM" values in place, in file order (day, night)
            if [ -f "$ref" ]; then
                id="$(grep -oE 'time *= *[0-9]{1,2}:[0-9]{2}' "$ref" | sed 's/.*= *//' | paste -sd' ')"
                [ -n "$id" ] && awk -v times="$id" '
                    BEGIN { n = split(times, t, " ") }
                    i < n && match($0, /time *= *[0-9]+:[0-9][0-9]/) {
                        $0 = substr($0, 1, RSTART - 1) "time = " t[++i] substr($0, RSTART + RLENGTH)
                    }
                    { print }' "$file" > "$file.tmp" && mv -f "$file.tmp" "$file"
            fi ;;
        hypr/hypridle.conf)
            # Everything from the first listener block on is owned by the idle
            # idle timers (IdleSettings.qml regenerates it): keep the deployed one
            if [ -f "$ref" ] && grep -q '^listener *{' "$ref"; then
                # Listeners written before the lock screen's own screen-off
                # (IdleSettings._lockedOff) get it added, and the toggling
                # dpms("off") replaced. Only when the staged version has it:
                # rendering an older rev must still match what it deployed.
                id=""
                if grep -q 'pgrep -x hyprlock' "$file" && ! grep -q 'pgrep -x hyprlock' "$ref"; then id=1; fi
                { sed '/^listener *{/,$d' "$file"; sed -n '/^listener *{/,$p' "$ref"; } > "$file.tmp" && mv -f "$file.tmp" "$file"
                [ -n "$id" ] && add_locked_off "$file"
            fi ;;
        hypr/programs.lua)
            if [ -f "$ref" ]; then
                id="$(sed -n 's/^M\.browser *= "flatpak run \([^"]*\)".*/\1/p' "$ref")"
                [ -n "$id" ] && sed -i "s|M.browser     = \"firefox\"|M.browser     = \"flatpak run $id\"|" "$file"
            fi ;;
    esac
    return 0
}

# $1 rev, $2 repo path, $3 deployed path (for patch detection), $4 output file
# -> the file as it would look deployed; fails if it doesn't exist at rev
render() {
    git cat-file -e "$1:$2" 2>/dev/null || return 1
    git show "$1:$2" > "$4" || return 1
    patch_like_deployed "$2" "$4" "$3"
}

# Whether deployed file $3 is still repo file $2 as of rev $1 (scratch file
# $4): as install.sh would have left it, or as a plain copy without its
# deploy-time edits (hand-copied files, e.g. hyprlock.conf with a literal
# $HOME, seen on a second machine).
unmodified_since() {
    local rev="$1" rel="$2" dest="$3" tmp="$4"
    render "$rev" "$rel" "$dest" "$tmp" || return 1
    cmp -s "$tmp" "$dest" && return 0
    git show "$rev:$rel" > "$tmp" && cmp -s "$tmp" "$dest"
}

file_mode() { [ "$(git ls-tree "$1" -- "$2" | cut -c1-6)" = 100755 ] && echo 755 || echo 644; }

# $1 staged file, $2 dest, $3 mode [, $4 = "root"]: temp file in the same
# directory + rename, so readers only ever see the old or the new file
write_atomic() {
    local src="$1" dest="$2" mode="$3" run=() dir tmp
    [ "${4:-}" = root ] && [ -n "$SUDO" ] && run=("$SUDO")
    dir="$(dirname "$dest")"
    "${run[@]}" mkdir -p "$dir" || return 1
    tmp="$("${run[@]}" mktemp "$dir/.$(basename "$dest").sichos.XXXXXX")" || return 1
    if "${run[@]}" cp "$src" "$tmp" && "${run[@]}" chmod "$mode" "$tmp" && "${run[@]}" mv -f "$tmp" "$dest"; then
        return 0
    fi
    "${run[@]}" rm -f "$tmp"
    return 1
}

# ------------------------------------------------- live (`try`) bookkeeping

declare -A LIVE_SHA=()
sha_of() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
load_live() {
    local rel sum
    LIVE_SHA=()
    [ -f "$LIVE" ] || return 0
    while IFS=$'\t' read -r rel sum; do
        [ -n "$rel" ] && LIVE_SHA[$rel]="$sum"
    done < "$LIVE"
}
save_live() {
    local rel
    if [ ${#LIVE_SHA[@]} -eq 0 ]; then rm -f "$LIVE"; return 0; fi
    for rel in "${!LIVE_SHA[@]}"; do printf '%s\t%s\n' "$rel" "${LIVE_SHA[$rel]}"; done | sort > "$LIVE.tmp" \
        && mv -f "$LIVE.tmp" "$LIVE"
}
# Whether the deployed file is still exactly what `try` put there
live_ours() {
    local rel="$1" dest="$2" rec="${LIVE_SHA[$1]:-}"
    [ -n "$rec" ] || return 1
    if [ "$rec" = deleted ]; then [ ! -e "$dest" ]; else [ -f "$dest" ] && [ "$(sha_of "$dest")" = "$rec" ]; fi
}

# ------------------------------------------------------------- user files

declare -a CHANGED=() WARN=() ERRORS=() NOTES=() PROBLEMS=()
QS_CHANGED=0 QS_NEW=0

deploy_file() {
    local rel="$1" dest new="$WORK/new" old="$WORK/old"
    dest="$(dest_for "$rel")"
    [ -z "$dest" ] && return 0
    skipped "$rel" "$dest" && return 0

    render "$TO" "$rel" "$dest" "$new" || { ERRORS+=("can't read $rel at $(short "$TO")"); return; }
    if [ -f "$dest" ] && cmp -s "$new" "$dest"; then
        rm -f "$CONFLICTS/$rel"
        unset 'LIVE_SHA[$rel]'   # a tried change, now committed
        return 0
    fi
    # Still the uncommitted version `try` deployed: that's work in progress,
    # not a conflict -- it stays live until committed or undone.
    if live_ours "$rel" "$dest"; then
        NOTES+=("kept live (uncommitted, ./update.sh try): $(tilde "$dest")")
        return 0
    fi
    if [ -e "$dest" ]; then
        # Not in the deployed version at all = a file of the user's own sits
        # where the repo now adds one: also local, also kept.
        if ! unmodified_since "$FROM" "$rel" "$dest" "$old"; then
            mkdir -p "$CONFLICTS/$(dirname "$rel")" && cp "$new" "$CONFLICTS/$rel"
            WARN+=("$(tilde "$dest") has local edits, kept; $(short "$TO")'s version: $(tilde "$CONFLICTS/$rel")")
            return 0
        fi
    fi
    local created=0
    [ -e "$dest" ] || created=1
    if write_atomic "$new" "$dest" "$(file_mode "$TO" "$rel")"; then
        rm -f "$CONFLICTS/$rel"
        CHANGED+=("$(tilde "$dest")")
        if [[ "$rel" == quickshell/*.qml || "$rel" == quickshell/*.js ]]; then
            QS_CHANGED=1
            [ "$created" -eq 1 ] && QS_NEW=1
        fi
    else
        ERRORS+=("couldn't write $(tilde "$dest")")
    fi
}

remove_file() {
    local rel="$1" dest old="$WORK/old"
    dest="$(dest_for "$rel")"
    if [ -n "$dest" ] && [ "${LIVE_SHA[$rel]:-}" = deleted ] && [ ! -e "$dest" ]; then
        unset 'LIVE_SHA[$rel]'   # a tried deletion, now committed
        return 0
    fi
    { [ -z "$dest" ] || [ ! -e "$dest" ]; } && return 0
    [ "$rel" = hypr/monitors.lua ] && return 0
    rm -f "$CONFLICTS/$rel"
    if live_ours "$rel" "$dest"; then
        NOTES+=("kept live (uncommitted, ./update.sh try): $(tilde "$dest")")
        return 0
    fi
    if unmodified_since "$FROM" "$rel" "$dest" "$old"; then
        if rm -f "$dest"; then
            CHANGED+=("removed $(tilde "$dest")")
            [[ "$rel" == quickshell/*.qml || "$rel" == quickshell/*.js ]] && QS_CHANGED=1
        else
            ERRORS+=("couldn't remove $(tilde "$dest")")
        fi
    else
        WARN+=("$rel is gone in $(short "$TO"), but $(tilde "$dest") has local edits; kept")
    fi
}

# Drops parked user-file versions that are no longer needed: the deployed
# file was merged by hand (now equals the parked or the target version), or
# the file is gone from the target version. (system/ is swept by `system`.)
sweep_conflicts() {
    local f rel dest
    [ -d "$CONFLICTS" ] || return 0
    while IFS= read -r -d '' f; do
        rel="${f#"$CONFLICTS"/}"
        [[ "$rel" == system/* ]] && continue
        dest="$(dest_for "$rel")"
        if [ -z "$dest" ] || ! git cat-file -e "$TO:$rel" 2>/dev/null \
            || { [ -f "$dest" ] && cmp -s "$f" "$dest"; } \
            || { render "$TO" "$rel" "$dest" "$WORK/sweep" && [ -f "$dest" ] && cmp -s "$WORK/sweep" "$dest"; }; then
            rm -f "$f"
        fi
    done < <(find "$CONFLICTS" -type f -print0)
    find "$CONFLICTS" -mindepth 1 -type d -empty -delete 2>/dev/null
    return 0
}

# quickshell hot-reloads when a file it loaded changes content, so the copies
# above already make it reload -- possibly mid-copy, on a half-copied tree,
# which fails or (a missing singleton) loads with ReferenceErrors. A file it
# never loaded isn't watched: creating one triggers nothing, so a new
# singleton landing after the file using it was never picked up (seen with
# SichosVersion.qml). Hence new files are written first (apply()), and when
# any was created an explicit reload follows the copies. The log tells
# whether the final reload worked ("Configuration Loaded" after the last
# "Reloading configuration..."). Touching shell.qml does NOT reload (no
# content change); reloads on request go through ShellState's "shell" IPC
# target.
QS_LOG="" QS_ID="" QS_MARK=0 QS_RESULT=""
qs_log_lines() { LANG=C.UTF-8 quickshell log "$QS_LOG" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'; }
qs_watch_start() {
    QS_LOG=""
    [ "$REAL_HOME" -eq 1 ] && command -v quickshell >/dev/null && pgrep -x quickshell >/dev/null 2>&1 || return 0
    # The instance running the deployed config, not the newest log: a
    # throwaway `quickshell -p test.qml` has one too. --all because plain
    # `list` only shows instances on the caller's own Wayland display, and a
    # hook run over SSH (or from an editor's terminal) has none.
    local cfg="$HOME/.config/quickshell/shell.qml"
    QS_ID="$(LANG=C.UTF-8 quickshell list --all 2>/dev/null | awk -v cfg="$cfg" '
        /^Instance / { id = $2; sub(/:$/, "", id) }
        /^ *Config path: / { sub(/^ *Config path: /, ""); if ($0 == cfg) { print id; exit } }')"
    [ -n "$QS_ID" ] && [ -f "/run/user/$(id -u)/quickshell/by-id/$QS_ID/log.qslog" ] || return 0
    QS_LOG="/run/user/$(id -u)/quickshell/by-id/$QS_ID/log.qslog"
    QS_MARK="$(qs_log_lines | wc -l)"
}
# Waits (up to ~$1 s) for the reloads since QS_MARK to settle; echoes ok,
# failed:<cause>, or nothing if no reload happened.
qs_watch_result() {
    local i last="" out seg
    for ((i = 0; i < $1 * 2; i++)); do
        sleep 0.5
        out="$(qs_log_lines | tail -n +"$((QS_MARK + 1))")"
        grep -q 'Reloading configuration' <<< "$out" || continue
        seg="$(awk '/Reloading configuration/ { buf = "" } { buf = buf $0 "\n" } END { printf "%s", buf }' <<< "$out")"
        # Settled = the last reload has a verdict and nothing new for 0.5s
        if grep -q 'Configuration Loaded' <<< "$seg"; then
            [ "$last" = "$out" ] && { echo ok; return; }
        elif grep -q 'Failed to load configuration' <<< "$seg"; then
            # "ERROR: Failed to load configuration" + "ERROR:   caused by <file>[l:c]: <why>"
            [ "$last" = "$out" ] && { echo "failed:$(grep -m1 'caused by' <<< "$seg" | sed 's/.*caused by *//')"; return; }
        fi
        last="$out"
    done
}
qs_reload_now() {
    # --any-display (selects the default config; --id excludes it): the
    # instance-on-my-display filter applies to ipc too
    LANG=C.UTF-8 quickshell ipc --any-display call shell reload >/dev/null 2>&1
}
qs_check_reload() {
    local r
    [ -n "$QS_LOG" ] || return 0
    if [ "$QS_NEW" -eq 1 ]; then
        qs_watch_result 2 >/dev/null   # let the copies' own reloads settle first
        QS_MARK="$(qs_log_lines | wc -l)"
        qs_reload_now
    fi
    r="$(qs_watch_result 8)"
    if [[ "$r" == failed:* ]]; then
        QS_MARK="$(qs_log_lines | wc -l)"
        qs_reload_now && r="$(qs_watch_result 8)"
    fi
    case "$r" in
        ok|"") QS_RESULT=ok ;;
        failed:*) QS_RESULT="quickshell failed to reload, still running the previous config: ${r#failed:}" ;;
    esac
}

# $1 header; prints the collected lines
report() {
    local l
    echo "$1"
    for l in "${CHANGED[@]}"; do echo "  $l"; done
    for l in "${WARN[@]}"; do echo "  ! $l"; done
    for l in "${ERRORS[@]}"; do echo "  ERROR: $l"; done
    for l in "${NOTES[@]}"; do echo "  ($l)"; done
    return 0
}

# Deploys FROM -> TO (globals) and records TO as deployed unless a write failed.
apply() {
    local label="$1" status path rel n_sys=0
    local -a added=() deleted=()
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT

    load_live
    sweep_conflicts
    if [ "$FROM" != "$TO" ]; then
        while IFS= read -r -d '' status && IFS= read -r -d '' path; do
            case "$status" in
                D) deleted+=("$path") ;;
                *) added+=("$path") ;;
            esac
        done < <(git diff --no-renames --name-status -z "$FROM" "$TO")

        # Only .qml/.js changes reload quickshell; scripts are run on demand
        printf '%s\n' "${added[@]}" "${deleted[@]}" | grep -qE '^quickshell/.*\.(qml|js)$' && qs_watch_start

        # New files first: not watched yet, so they reload nothing, and the
        # reloads the changed files set off already see them. Then Theme.qml:
        # a reload that picks up modules using new tokens before the new
        # Theme floods the log with `Unable to assign [undefined]`.
        local -a fresh=() existing=()
        for rel in "${added[@]}"; do
            path="$(dest_for "$rel")"
            if [ -n "$path" ] && [ ! -e "$path" ]; then fresh+=("$rel"); else existing+=("$rel"); fi
        done
        for rel in "${fresh[@]}"; do deploy_file "$rel"; done
        for rel in "${existing[@]}"; do [ "$rel" = quickshell/modules/Theme.qml ] && deploy_file "$rel"; done
        for rel in "${existing[@]}"; do [ "$rel" = quickshell/modules/Theme.qml ] || deploy_file "$rel"; done
        for rel in "${deleted[@]}"; do remove_file "$rel"; done
        [ "$QS_CHANGED" -eq 1 ] && qs_check_reload

        for rel in "${added[@]}" "${deleted[@]}"; do sys_relevant "$rel" && n_sys=$((n_sys + 1)); done
        if printf '%s\n' "${added[@]}" "${deleted[@]}" | grep -qxE 'install\.sh|sichos-setup\.sh'; then
            NOTES+=("install.sh/sichos-setup.sh changed: first-install only, nothing to do here unless it added a step this machine wants")
        fi
        printf '%s\n' "${CHANGED[@]}" | grep -q 'kitty\.conf' && NOTES+=("restart kitty to pick up its config")
        printf '%s\n' "${CHANGED[@]}" | grep -q 'wallpaper\.jpg' && NOTES+=("restart hyprpaper to show the new wallpaper")
    fi

    save_live
    if [ ${#ERRORS[@]} -eq 0 ] && [ "$(deployed_rev 2>/dev/null)" != "$TO" ]; then
        set_stamp "$TO" && poke_shell || ERRORS+=("couldn't record the deployed version")
        # System files in step with FROM and none changed: still in step at TO
        if [ "$n_sys" -eq 0 ] && [ "$(read_stamp "$SYS_STAMP" 2>/dev/null)" = "$FROM" ]; then
            write_stamp "$SYS_STAMP" "$TO"
        fi
    fi
    [ ${#ERRORS[@]} -gt 0 ] && NOTES+=("deployed version left at $(short "$FROM"); re-run ./update.sh to retry")
    if [ -n "$QS_RESULT" ] && [ "$QS_RESULT" != ok ]; then
        WARN+=("$QS_RESULT"); PROBLEMS+=("$QS_RESULT")
    fi
    # A retired package's daemon is stopped right away; `system` removes it
    local r pending
    for r in $(retired_installed); do pkill -x -u "$(id -u)" -- "$r" 2>/dev/null; done
    # Everything `system` would do now (pending system files, missing
    # packages/COPRs/Flatpaks/services, retired packages): said on every run
    # in the terminal, offered as a notification with an Install button only
    # when it changes (offer_system)
    if [ ${#ERRORS[@]} -eq 0 ]; then
        pending="$(sys_pending "$TO")"
        if [ -n "$pending" ]; then
            WARN+=("system update pending, ./update.sh system (asks for sudo): $(paste -sd';' <<< "$pending" | sed 's/;/; /g')")
            offer_system "$pending"
        else
            rm -f "$OFFERED"
        fi
    fi

    [ "$FROM" != "$TO" ] && report "sichos config $(date '+%F %T'): $(short "$FROM") -> $(short "$TO")${label:+ ($label)}" | tee -a "$LOG"
    local n_conf
    n_conf="$(printf '%s\n' "${WARN[@]}" | grep -c 'has local edits')"
    [ "$n_conf" -gt 0 ] && PROBLEMS+=("$n_conf file(s) with local edits kept, new version parked (./update.sh status)")
    [ ${#ERRORS[@]} -gt 0 ] && PROBLEMS+=("${#ERRORS[@]} file(s) couldn't be written, will retry")
    [ ${#PROBLEMS[@]} -gt 0 ] && notify_problem "$(short "$FROM") → $(short "$TO"): $(printf '%s; ' "${PROBLEMS[@]}" | sed 's/; $//')"
    [ ${#ERRORS[@]} -eq 0 ]
}

need_stamp() {
    local rc
    FROM="$(deployed_rev)"; rc=$?
    case $rc in
        0) return 0 ;;
        1) die "no deployed version recorded yet. If ~/.config already matches this checkout: ./update.sh mark (or ./update.sh install for a full deploy)" ;;
        *) die "the recorded deployed version $(head -n1 "$STAMP") isn't in this repo. Check ./update.sh status, then ./update.sh mark <the rev it really is>" ;;
    esac
}

cmd_latest() {
    lock; need_stamp
    TO="$(resolve HEAD)" || die "no HEAD"
    rm -f "$PIN"
    apply "latest"
}

cmd_switch() {
    [ -n "${1:-}" ] || die "usage: ./update.sh switch <commit|tag|branch>"
    lock; need_stamp
    TO="$(resolve "$1")" || die "unknown revision: $1"
    load_live
    if [ ${#LIVE_SHA[@]} -gt 0 ] && [ "$TO" != "$(resolve HEAD)" ]; then
        die "${#LIVE_SHA[@]} uncommitted file(s) are live from ./update.sh try -- commit them or ./update.sh undo first"
    fi
    if [ "$TO" = "$(resolve HEAD)" ]; then rm -f "$PIN"; else printf '%s\n' "$1" > "$PIN"; fi
    apply "switch $([[ "$1" =~ ^[0-9a-f]{40}$ ]] && short "$1" || echo "$1")" || return 1
    [ -f "$PIN" ] && echo "  pinned: hooks won't follow HEAD until ./update.sh latest"
    return 0
}

cmd_back() {
    local cur prev
    cur="$(deployed_rev)" || die "no deployed version recorded"
    # The newest history entry that isn't the current version
    prev="$(tac "$HISTORY" 2>/dev/null | awk -v cur="$cur" '$2 != cur { print $2; exit }')"
    [ -n "$prev" ] || die "no earlier deployed version in $(tilde "$HISTORY")"
    cmd_switch "$prev"
}

# Called by githooks/sichos-deploy. Never fails the git command.
cmd_hook() {
    if [ -f "$PIN" ]; then
        echo "sichos: config pinned to $(cat "$PIN"); not following HEAD (./update.sh latest to follow it again)"
        return 0
    fi
    if ! deployed_rev >/dev/null; then
        echo "sichos: no deployed version recorded, nothing auto-deployed (see ./update.sh status)"
        return 0
    fi
    cmd_latest
    return 0
}

cmd_mark() {
    local rev
    lock
    rev="$(resolve "${1:-HEAD}")" || die "unknown revision: ${1:-HEAD}"
    set_stamp "$rev" || die "couldn't write $STAMP"
    rm -f "$PIN"
    poke_shell
    echo "recorded $(short "$rev") as the deployed version"
}

# First install: every user config at HEAD, whatever is deployed. A differing
# existing file is kept as <name>.bak (it's not ours to merge yet), but the
# carry-overs still apply, so re-running it keeps --alt, Night Light times...
cmd_install() {
    local rel dest n=0 dirty
    lock
    TO="$(resolve HEAD)" || die "no HEAD"
    WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
    while IFS= read -r -d '' rel; do
        dest="$(dest_for "$rel")"
        [ -z "$dest" ] && continue
        # Optional per-app overrides are install.sh's call (only for selected apps)
        [[ "$rel" == desktop-overrides/* ]] && continue
        skipped "$rel" "$dest" && continue
        render "$TO" "$rel" "$dest" "$WORK/new" || { ERRORS+=("can't read $rel"); continue; }
        [ -f "$dest" ] && cmp -s "$WORK/new" "$dest" && continue
        if [ -e "$dest" ]; then
            cp -p "$dest" "$dest.bak" && echo "    backed up existing $(tilde "$dest") as $(basename "$dest").bak"
        fi
        if write_atomic "$WORK/new" "$dest" "$(file_mode "$TO" "$rel")"; then
            rm -f "$CONFLICTS/$rel"; n=$((n + 1))
        else
            ERRORS+=("couldn't write $(tilde "$dest")")
        fi
    done < <(git ls-tree -r -z --name-only "$TO")
    echo "    $n file(s) installed from $(short "$TO")"
    dirty="$(git status --porcelain -- hypr quickshell kitty qt6ct hyprquickframe fastfetch fontconfig nvim themes autostart-overrides zsh wallpaper)"
    [ -n "$dirty" ] && echo "    note: uncommitted changes in the repo aren't deployed (commit them; the hook deploys them)"
    if [ ${#ERRORS[@]} -gt 0 ]; then
        printf '    ERROR: %s\n' "${ERRORS[@]}"
        return 1
    fi
    set_stamp "$TO" && rm -f "$PIN"
}

# ------------------------------------------------------------ try / undo

# The working tree's version of $1, as it would be deployed, into $3 ($2 =
# the deployed path, for the carry-overs)
render_worktree() {
    cp "$HERE/$1" "$3" && patch_like_deployed "$1" "$3" "$2"
}

try_file() {
    local rel="$1" dest new="$WORK/new" base="$WORK/base" ours=0 mode=644
    dest="$(dest_for "$rel")"
    [ -z "$dest" ] && return 0
    skipped "$rel" "$dest" && return 0
    if [ ! -e "$dest" ] || live_ours "$rel" "$dest" || unmodified_since "$TO" "$rel" "$dest" "$base"; then ours=1; fi

    if [ -f "$HERE/$rel" ]; then
        render_worktree "$rel" "$dest" "$new" || { ERRORS+=("can't read $rel"); return; }
        if [ -f "$dest" ] && cmp -s "$new" "$dest"; then
            # Already live; or back to the committed version (reverted in the repo)
            if render "$TO" "$rel" "$dest" "$base" && cmp -s "$base" "$dest"; then unset 'LIVE_SHA[$rel]'
            else LIVE_SHA[$rel]="$(sha_of "$dest")"; fi
            return 0
        fi
        if [ "$ours" -eq 0 ]; then
            if [ "$FORCE" -eq 0 ]; then
                WARN+=("$(tilde "$dest") has local edits not from the repo, kept (./update.sh try --force $rel replaces it, backup as .bak)")
                return 0
            fi
            cp -p "$dest" "$dest.bak" && NOTES+=("backed up $(tilde "$dest") as $(basename "$dest").bak")
        fi
        [ -x "$HERE/$rel" ] && mode=755
        local created=0
        [ -e "$dest" ] || created=1
        if ! write_atomic "$new" "$dest" "$mode"; then ERRORS+=("couldn't write $(tilde "$dest")"); return; fi
        if render "$TO" "$rel" "$dest" "$base" && cmp -s "$base" "$dest"; then
            unset 'LIVE_SHA[$rel]'; CHANGED+=("restored $(tilde "$dest") (as committed)")
        else
            LIVE_SHA[$rel]="$(sha_of "$dest")"; CHANGED+=("$(tilde "$dest")")
        fi
        if [[ "$rel" == quickshell/*.qml || "$rel" == quickshell/*.js ]]; then
            QS_CHANGED=1; [ "$created" -eq 1 ] && QS_NEW=1
        fi
    else
        # Deleted in the working tree
        [ -e "$dest" ] || { [ -n "${LIVE_SHA[$rel]:-}" ] || LIVE_SHA[$rel]=deleted; return 0; }
        if [ "$ours" -eq 0 ]; then
            if [ "$FORCE" -eq 0 ]; then
                WARN+=("$(tilde "$dest") has local edits not from the repo, kept although $rel is deleted (try --force removes it, backup as .bak)")
                return 0
            fi
            cp -p "$dest" "$dest.bak"
        fi
        if rm -f "$dest"; then
            LIVE_SHA[$rel]=deleted; CHANGED+=("removed $(tilde "$dest")")
            [[ "$rel" == quickshell/*.qml || "$rel" == quickshell/*.js ]] && QS_CHANGED=1
        else
            ERRORS+=("couldn't remove $(tilde "$dest")")
        fi
    fi
}

FORCE=0
cmd_try() {
    local rel path n_sys=0
    local -a paths=() cand=() fresh=() existing=()
    for a in "$@"; do case "$a" in --force) FORCE=1 ;; *) paths+=("$a") ;; esac; done
    lock; need_stamp
    TO="$(resolve HEAD)" || die "no HEAD"
    [ -f "$PIN" ] && die "the config is pinned to $(cat "$PIN"); try works on top of HEAD -- ./update.sh latest first"
    [ "$FROM" = "$TO" ] || die "deployed is $(short "$FROM"), HEAD is $(short "$TO") -- ./update.sh first, then try"
    WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
    load_live

    # Uncommitted changes (tracked + new untracked files), plus everything
    # live from an earlier try (it may have been reverted since)
    mapfile -t cand < <({
        git diff --name-only HEAD -- "${paths[@]}"
        git ls-files --others --exclude-standard -- "${paths[@]}"
        for rel in "${!LIVE_SHA[@]}"; do
            if [ ${#paths[@]} -eq 0 ]; then echo "$rel"; else for path in "${paths[@]}"; do [[ "$rel" == "${path%/}"* ]] && echo "$rel"; done; fi
        done
    } | sort -u)
    for rel in "${cand[@]}"; do
        sys_relevant "$rel" && n_sys=$((n_sys + 1))
        path="$(dest_for "$rel")"
        [ -z "$path" ] && continue
        if [ ! -e "$path" ] && [ -f "$HERE/$rel" ]; then fresh+=("$rel"); else existing+=("$rel"); fi
    done
    if printf '%s\n' "${fresh[@]}" "${existing[@]}" | grep -qE '^quickshell/.*\.(qml|js)$'; then qs_watch_start; fi
    # Same order as apply(): new files, Theme.qml, the rest
    for rel in "${fresh[@]}"; do try_file "$rel"; done
    for rel in "${existing[@]}"; do [ "$rel" = quickshell/modules/Theme.qml ] && try_file "$rel"; done
    for rel in "${existing[@]}"; do [ "$rel" = quickshell/modules/Theme.qml ] || try_file "$rel"; done
    [ "$QS_CHANGED" -eq 1 ] && qs_check_reload
    if [ -n "$QS_RESULT" ] && [ "$QS_RESULT" != ok ]; then WARN+=("$QS_RESULT"); fi
    [ "$n_sys" -gt 0 ] && NOTES+=("$n_sys system-level file(s) changed too: try doesn't deploy those (they need sudo; commit, then ./update.sh system)")
    save_live
    if [ ${#CHANGED[@]} -eq 0 ] && [ ${#WARN[@]} -eq 0 ] && [ ${#ERRORS[@]} -eq 0 ]; then
        echo "nothing to try: no uncommitted changes to deployed config files${paths[*]:+ under ${paths[*]}}"
    else
        report "sichos try $(date '+%F %T') (on $(short "$TO"), ${#LIVE_SHA[@]} file(s) live)" | tee -a "$LOG"
    fi
    poke_shell
    [ ${#ERRORS[@]} -eq 0 ]
}

undo_file() {
    local rel="$1" drift="$2" dest base="$WORK/base" mode
    dest="$(dest_for "$rel")"
    [ -z "$dest" ] && { unset 'LIVE_SHA[$rel]'; return 0; }
    if [ "$drift" -eq 0 ] && ! live_ours "$rel" "$dest" && [ "$FORCE" -eq 0 ]; then
        WARN+=("$(tilde "$dest") was edited after try, kept (./update.sh undo --force $rel replaces it, backup as .bak)")
        return 0
    fi
    # Anything that isn't exactly what try put there gets a backup
    if [ -e "$dest" ] && { [ "$drift" -eq 1 ] || ! live_ours "$rel" "$dest"; }; then
        cp -p "$dest" "$dest.bak" && NOTES+=("backed up $(tilde "$dest") as $(basename "$dest").bak")
    fi
    if render "$FROM" "$rel" "$dest" "$base"; then
        mode="$(file_mode "$FROM" "$rel")"
        if [ -f "$dest" ] && cmp -s "$base" "$dest"; then :
        elif write_atomic "$base" "$dest" "$mode"; then CHANGED+=("restored $(tilde "$dest")")
        else ERRORS+=("couldn't write $(tilde "$dest")"); return; fi
    elif [ -e "$dest" ]; then
        if rm -f "$dest"; then CHANGED+=("removed $(tilde "$dest")"); else ERRORS+=("couldn't remove $(tilde "$dest")"); return; fi
    fi
    [[ "$rel" == quickshell/*.qml || "$rel" == quickshell/*.js ]] && QS_CHANGED=1
    unset 'LIVE_SHA[$rel]'
}

cmd_undo() {
    local all=0 yes=0 rel dest path ans
    local -a paths=() targets=() drift=()
    for a in "$@"; do
        case "$a" in --all) all=1 ;; --yes|-y) yes=1 ;; --force) FORCE=1 ;; *) paths+=("$a") ;; esac
    done
    lock; need_stamp
    TO="$FROM"
    WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
    load_live
    for rel in "${!LIVE_SHA[@]}"; do
        if [ ${#paths[@]} -eq 0 ]; then targets+=("$rel")
        else for path in "${paths[@]}"; do [[ "$rel" == "${path%/}"* ]] && targets+=("$rel"); done; fi
    done
    if [ "$all" -eq 1 ]; then
        # Every other deployed file that isn't the deployed commit's version
        while IFS= read -r -d '' rel; do
            [ -n "${LIVE_SHA[$rel]:-}" ] && continue
            dest="$(dest_for "$rel")"
            [ -z "$dest" ] && continue
            skipped "$rel" "$dest" && continue
            [ "$rel" = hypr/monitors.lua ] && continue
            if [ ${#paths[@]} -gt 0 ]; then
                local hit=0; for path in "${paths[@]}"; do [[ "$rel" == "${path%/}"* ]] && hit=1; done
                [ "$hit" -eq 1 ] || continue
            fi
            if [ ! -e "$dest" ] || ! unmodified_since "$FROM" "$rel" "$dest" "$WORK/f"; then drift+=("$rel"); fi
        done < <(git ls-tree -r -z --name-only "$FROM" -- "${paths[@]}")
        if [ ${#drift[@]} -gt 0 ]; then
            echo "Not from ./update.sh try, but differ from $(short "$FROM") (each gets a .bak first):"
            for rel in "${drift[@]}"; do dest="$(dest_for "$rel")"; echo "  $([ -e "$dest" ] && echo modified || echo missing)  $(tilde "$dest")"; done
            if [ "$yes" -eq 0 ]; then
                [ -t 0 ] || die "re-run with --yes to replace these"
                read -r -p "Replace them with $(short "$FROM")'s version? [y/N] " ans
                [[ "$ans" == [yY]* ]] || { echo "left as they are"; drift=(); }
            fi
        fi
    fi
    if [ ${#targets[@]} -eq 0 ] && [ ${#drift[@]} -eq 0 ]; then
        echo "nothing to undo${paths[*]:+ under ${paths[*]}}"; return 0
    fi
    if printf '%s\n' "${targets[@]}" "${drift[@]}" | grep -qE '^quickshell/.*\.(qml|js)$'; then qs_watch_start; fi
    for rel in "${targets[@]}"; do undo_file "$rel" 0; done
    for rel in "${drift[@]}"; do undo_file "$rel" 1; done
    [ "$QS_CHANGED" -eq 1 ] && qs_check_reload
    if [ -n "$QS_RESULT" ] && [ "$QS_RESULT" != ok ]; then WARN+=("$QS_RESULT"); fi
    save_live
    report "sichos undo $(date '+%F %T') (back to $(short "$FROM"))" | tee -a "$LOG"
    poke_shell
    [ ${#ERRORS[@]} -eq 0 ]
}

# ----------------------------------------------------------- system files

declare -A SYS_ACTIONS=()

# $1 dest -> its content into $2 (root-readable files too); 1 = doesn't exist
sys_read() {
    as_root test -e "$1" || return 1
    as_root cat "$1" > "$2"
}

sys_deploy_file() {
    local rel="$1" dest new="$WORK/new" old="$WORK/old" cur="$WORK/cur"
    dest="$(sys_dest_for "$rel")"
    [ -z "$dest" ] && return 0
    if sys_read "$dest" "$cur"; then
        git show "$TO:$rel" > "$new" || { ERRORS+=("can't read $rel at $(short "$TO")"); return; }
        if cmp -s "$new" "$cur"; then rm -f "$CONFLICTS/system/$rel"; return 0; fi
        if ! git show "$FROM:$rel" > "$old" 2>/dev/null || ! cmp -s "$old" "$cur"; then
            mkdir -p "$CONFLICTS/system/$(dirname "$rel")" && cp "$new" "$CONFLICTS/system/$rel"
            WARN+=("$dest has local edits, kept; $(short "$TO")'s version: $(tilde "$CONFLICTS/system/$rel")")
            return 0
        fi
    else
        sys_conditional "$rel" && return 0
        git show "$TO:$rel" > "$new" || { ERRORS+=("can't read $rel at $(short "$TO")"); return; }
    fi
    if write_atomic "$new" "$dest" "$(file_mode "$TO" "$rel")" root; then
        rm -f "$CONFLICTS/system/$rel"
        CHANGED+=("$dest")
        case "$rel" in
            plymouth/*) SYS_ACTIONS[plymouth]=1 ;;
            kernel-install.d/*) SYS_ACTIONS[bootentries]=1 ;;
            firewalld/*) SYS_ACTIONS[firewalld]=1 ;;
            udev/*) SYS_ACTIONS[udev]=1 ;;
            NetworkManager/*) SYS_ACTIONS[nmconf]=1 ;;
            sddm/*|wallpaper/*) SYS_ACTIONS[sddm]=1 ;;
        esac
    else
        ERRORS+=("couldn't write $dest")
    fi
}

sys_remove_file() {
    local rel="$1" dest old="$WORK/old" cur="$WORK/cur"
    dest="$(sys_dest_for "$rel")"
    [ -z "$dest" ] && return 0
    rm -f "$CONFLICTS/system/$rel"
    sys_read "$dest" "$cur" || return 0
    if git show "$FROM:$rel" > "$old" 2>/dev/null && cmp -s "$old" "$cur"; then
        if as_root rm -f "$dest"; then CHANGED+=("removed $dest"); else ERRORS+=("couldn't remove $dest"); fi
    else
        WARN+=("$rel is gone in $(short "$TO"), but $dest has local edits; kept")
    fi
}

# Packages SichOS used to install that are gone for good (not just dropped
# from packages.txt, which leaves them installed): `./update.sh system`
# removes them from machines that still have them. sichos-gamepad = the old
# controller overlay daemon (Guide button -> launcher), retired 2026-11-14.
RETIRED_PACKAGES=(sichos-gamepad)
retired_installed() {
    local p
    for p in "${RETIRED_PACKAGES[@]}"; do rpm -q "$p" >/dev/null 2>&1 && echo "$p"; done
    return 0
}

sys_retired() {
    local -a pk=()
    mapfile -t pk < <(retired_installed)
    [ ${#pk[@]} -eq 0 ] && return 0
    if [ -n "$SYSROOT" ]; then NOTES+=("would remove retired packages: ${pk[*]}"); return 0; fi
    # Each is also a daemon of the same name: stop a running copy first
    local p
    for p in "${pk[@]}"; do pkill -x -u "$(id -u)" -- "$p" 2>/dev/null; done
    if as_root dnf remove -y "${pk[@]}"; then CHANGED+=("removed retired packages: ${pk[*]}")
    else ERRORS+=("dnf remove ${pk[*]} failed"); fi
}

# packages.txt entries (first word of each non-comment line) at $1
# ------------------------------------------------- packages (target state)
#
# packages.txt + sichos-packages.txt describe what every machine should have
# (see the latter's header). Unlike the config files, which are diffed
# between commits, these are compared against the machine itself: whatever
# is missing gets installed, whether it's new in the list, failed last
# time or was removed by hand. Nothing is ever removed for leaving a list.
PKG_LIST=sichos-packages.txt

# $1 a commit, or "worktree" for the checkout's uncommitted files
pkg_file() {
    if [ "$1" = worktree ]; then cat "$HERE/$2" 2>/dev/null; else git show "$1:$2" 2>/dev/null; fi
}
pkg_cond() {
    case "$1" in
        flatpak) command -v flatpak >/dev/null ;;
        btrfs) [ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ] ;;
        *) echo "update.sh: $PKG_LIST: unknown condition '@when $1'" >&2; return 1 ;;
    esac
}
# Every item that applies to this machine, one "<kind> <arg>" per line
# (flatpak-remote: "<kind> <name> <url>"), in install order: COPRs before
# dnf, the Flatpak remote before apps.
pkg_items() {
    local src="$1" kind args a cond=1
    {
        pkg_file "$src" packages.txt | grep -v '^\s*#' | grep -v '^\s*$' | awk '{ print "dnf " $1 }'
        pkg_file "$src" "$PKG_LIST" | sed 's/#.*//' | while read -r kind args; do
            case "$kind" in
                "") ;;
                @always) cond=1 ;;
                @when) if pkg_cond "$args"; then cond=1; else cond=0; fi ;;
                *)
                    [ "$cond" -eq 1 ] || continue
                    case "$kind" in
                        flatpak-remote) echo "$kind $args" ;;
                        copr|dnf|flatpak|service|user-service) for a in $args; do echo "$kind $a"; done ;;
                        *) echo "update.sh: $PKG_LIST: unknown kind '$kind'" >&2 ;;
                    esac ;;
            esac
        done
    } | awk '!seen[$0]++ {
            split("copr dnf flatpak-remote flatpak service user-service", k, " ")
            for (i in k) if (k[i] == $1) print i "\t" NR "\t" $0 }' \
      | sort -n -k1,1 -k2,2 | cut -f3-
}

copr_repo_file() { echo "$SYSROOT/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:${1%%/*}:${1#*/}.repo"; }

# The items from pkg_items $1 that this machine lacks, same format. A user
# unit is only checked when a systemd --user manager is reachable (not from
# a bare TTY/su), so an unanswerable check never counts as missing.
pkg_missing() {
    local -a dnf=() items=()
    local kind arg rest f state remotes="" apps="" user_ok=0
    mapfile -t items < <(pkg_items "$1")
    for f in "${items[@]}"; do [[ "$f" == "dnf "* ]] && dnf+=("${f#dnf }"); done
    command -v flatpak >/dev/null && {
        remotes="$(flatpak remotes --system --columns=name 2>/dev/null)"
        apps="$(flatpak list --system --columns=application 2>/dev/null)"
    }
    systemctl --user show-environment >/dev/null 2>&1 && user_ok=1
    # One rpm call for the lot; "no package provides X" = missing (also
    # right for names that are a Provides, not a package name). LC_ALL=C:
    # rpm translates that line (uk_UA: "жоден з пакунків не надає X"), and a
    # message the sed doesn't match would read as installed
    [ ${#dnf[@]} -gt 0 ] && LC_ALL=C rpm -q --whatprovides "${dnf[@]}" 2>/dev/null | sed -n 's/^no package provides \(.*\)$/dnf \1/p'
    for f in "${items[@]}"; do
        read -r kind arg rest <<< "$f"
        case "$kind" in
            copr) f="$(copr_repo_file "$arg")"; [ -f "$f" ] && grep -q '^enabled=1' "$f" || echo "copr $arg" ;;
            flatpak-remote) grep -qx "$arg" <<< "$remotes" || echo "$kind $arg $rest" ;;
            flatpak) grep -qx "$arg" <<< "$apps" || echo "flatpak $arg" ;;
            service|user-service)
                if [ "$kind" = service ]; then state="$(systemctl is-enabled "$arg" 2>/dev/null)"
                else [ "$user_ok" -eq 1 ] || continue; state="$(systemctl --user is-enabled "$arg" 2>/dev/null)"; fi
                case "$state" in enabled|enabled-runtime|static|alias|indirect|generated|linked) ;; *) echo "$kind $arg" ;; esac ;;
        esac
    done
}

packages_at() {
    git show "$1:packages.txt" 2>/dev/null | grep -v '^\s*#' | grep -v '^\s*$' | awk '{ print $1 }' | sort -u
}

sys_packages() {
    local -a miss=() coprs=() dnf=() remotes=() fl=() svc=() usvc=() gone=()
    local kind arg rest
    mapfile -t gone < <(comm -23 <(packages_at "$FROM") <(packages_at "$TO"))
    [ ${#gone[@]} -gt 0 ] && NOTES+=("dropped from packages.txt, left installed: ${gone[*]}")
    mapfile -t miss < <(pkg_missing "$TO")
    [ ${#miss[@]} -eq 0 ] && return 0
    if [ -n "$SYSROOT" ]; then
        NOTES+=("would install: $(printf '%s, ' "${miss[@]}" | sed 's/, $//')"); return 0
    fi
    for arg in "${miss[@]}"; do
        read -r kind arg rest <<< "$arg"
        case "$kind" in
            copr) coprs+=("$arg") ;;
            dnf) dnf+=("$arg") ;;
            flatpak-remote) remotes+=("$arg $rest") ;;
            flatpak) fl+=("$arg") ;;
            service) svc+=("$arg") ;;
            user-service) usvc+=("$arg") ;;
        esac
    done
    # In order, each step only once the one it depends on worked (a COPR
    # before its packages, the remote before its apps)
    for arg in "${coprs[@]}"; do
        if as_root dnf copr enable -y "$arg"; then CHANGED+=("enabled COPR $arg"); else ERRORS+=("dnf copr enable $arg failed"); fi
    done
    if [ ${#dnf[@]} -gt 0 ]; then
        if as_root dnf install -y "${dnf[@]}"; then CHANGED+=("installed packages: ${dnf[*]}"); else ERRORS+=("dnf install ${dnf[*]} failed"); fi
    fi
    for arg in "${remotes[@]}"; do
        read -r kind rest <<< "$arg"
        if as_root flatpak remote-add --system --if-not-exists "$kind" "$rest"; then CHANGED+=("added Flatpak remote $kind"); else ERRORS+=("flatpak remote-add $kind failed"); fi
    done
    if [ ${#fl[@]} -gt 0 ]; then
        if as_root flatpak install --system -y --noninteractive flathub "${fl[@]}"; then CHANGED+=("installed Flatpaks: ${fl[*]}"); else ERRORS+=("flatpak install ${fl[*]} failed"); fi
    fi
    if [ ${#svc[@]} -gt 0 ]; then
        if as_root systemctl enable --now "${svc[@]}"; then CHANGED+=("enabled ${svc[*]}"); else ERRORS+=("systemctl enable ${svc[*]} failed"); fi
    fi
    # User units: no root, and only start with the next uwsm session (their
    # ConditionEnvironment=WAYLAND_DISPLAY, see autostart.lua)
    if [ ${#usvc[@]} -gt 0 ]; then
        if systemctl --user enable "${usvc[@]}"; then CHANGED+=("enabled user units ${usvc[*]}"); else ERRORS+=("systemctl --user enable ${usvc[*]} failed"); fi
    fi
}

# What `system` would do for deployed commit $1, one human-readable line
# per kind; empty = nothing
sys_pending() {
    local sys f n miss
    if sys="$(read_stamp "$SYS_STAMP")"; then
        f="$(sys_changes "$sys" "$1")"
        n="$(grep -c . <<< "$f")"
        [ "$n" -gt 0 ] && echo "$n system file(s) changed: $(paste -sd' ' <<< "$f")"
    fi
    miss="$(pkg_missing "$1" | awk '{ print $1 " " $2 }' | paste -sd',' | sed 's/,/, /g')"
    [ -n "$miss" ] && echo "missing: $miss"
    f="$(retired_installed | paste -sd' ')"
    [ -n "$f" ] && echo "retired, to remove: $f"
    return 0
}

# A desktop notification with an Install button that opens a terminal
# running `update.sh system` (sudo wants a terminal; dnf's progress shows
# there too). Once per distinct pending set ($OFFERED), not per commit, and
# only from inside the graphical session -- over SSH the terminal line is it.
OFFERED="$STATE/system-offered"
offer_system() {
    [ "$(cat "$OFFERED" 2>/dev/null)" = "$1" ] && return 0
    [ "$REAL_HOME" -eq 1 ] && [ -n "${WAYLAND_DISPLAY:-}" ] && command -v notify-send >/dev/null && command -v kitty >/dev/null || return 0
    printf '%s\n' "$1" > "$OFFERED"
    # "default" too: the toast shows only named actions as buttons, and a
    # click on the toast body or its hub entry runs "default" -- so the
    # install is still one click away after the toast itself is gone.
    # notify-send -A blocks until the notification is answered: fully
    # detached (own session, no inherited fds -- fd 9 is update.lock, which
    # would block every later run, and the hook's stdout would keep git
    # waiting)
    setsid bash -c '
        a="$(notify-send -a "SichOS update" -i system-software-install -A install=Install -A default=Install \
            "SichOS: system update pending" "$2")"
        { [ "$a" = install ] || [ "$a" = default ]; } && exec kitty --hold --title "SichOS system update" "$1" system
    ' _ "$HERE/update.sh" "$1" </dev/null >/dev/null 2>&1 9>&- &
}

# The follow-ups install.sh does after copying each group
sys_followups() {
    local real=1
    { [ -n "$SYSROOT" ] || [ -z "$SUDO" ]; } && real=0
    if [ -n "${SYS_ACTIONS[plymouth]:-}" ]; then
        if [ "$real" -eq 0 ]; then NOTES+=("would rebuild the initramfs (plymouth-set-default-theme -R unlock)")
        elif as_root plymouth-set-default-theme -R unlock; then CHANGED+=("Plymouth theme applied, initramfs rebuilt")
        else ERRORS+=("plymouth-set-default-theme -R unlock failed"); fi
    fi
    if [ -n "${SYS_ACTIONS[bootentries]:-}" ]; then
        # Same retitle as install.sh's GRUB branding step (see its comment
        # for why the glob has to expand inside the root shell)
        if [ "$real" -eq 0 ]; then NOTES+=("would retitle the existing boot entries")
        else
            # shellcheck disable=SC2016
            as_root bash -c '. /etc/os-release; for e in /boot/loader/entries/*.conf; do [ -f "$e" ] && sed -i "s/^title ${NAME} /title SichOS /" "$e"; done' \
                && CHANGED+=("boot entries retitled") || ERRORS+=("retitling boot entries failed")
        fi
    fi
    if [ -n "${SYS_ACTIONS[firewalld]:-}" ] && [ "$real" -eq 1 ] && systemctl is-active --quiet firewalld; then
        as_root firewall-cmd --reload >/dev/null && CHANGED+=("firewalld reloaded") || ERRORS+=("firewall-cmd --reload failed")
    fi
    # Same as install.sh's "==> Hotspot" step: NM re-reads conf.d first, so
    # the hotspot interface the udev rule then adds starts out unmanaged.
    if [ -n "${SYS_ACTIONS[nmconf]:-}" ]; then
        if [ "$real" -eq 0 ]; then NOTES+=("would reload NetworkManager's configuration")
        elif as_root nmcli general reload conf; then CHANGED+=("NetworkManager configuration reloaded")
        else ERRORS+=("nmcli general reload conf failed"); fi
    fi
    if [ -n "${SYS_ACTIONS[udev]:-}" ]; then
        if [ "$real" -eq 0 ]; then NOTES+=("would reload udev rules and re-run them for the Wi-Fi cards, pen tablets and /dev/uinput")
        elif as_root udevadm control --reload-rules && as_root udevadm trigger --action=add --subsystem-match=net --property-match=DEVTYPE=wlan \
            && as_root udevadm trigger --action=change --subsystem-match=input --property-match=ID_INPUT_TABLET=1 \
            && as_root udevadm trigger --action=change --name-match=uinput; then
            CHANGED+=("udev rules reloaded")
        else ERRORS+=("reloading udev rules failed"); fi
    fi
    [ -n "${SYS_ACTIONS[sddm]:-}" ] && NOTES+=("the login screen picks this up at the next login (or sudo systemctl restart sddm)")
    return 0
}

cmd_system() {
    local rel status path rc
    local -a added=() deleted=()
    if [ "${1:-}" = mark ]; then
        lock
        rel="$(resolve "${2:-HEAD}")" || die "unknown revision: ${2:-HEAD}"
        write_stamp "$SYS_STAMP" "$rel" || die "couldn't write $SYS_STAMP"
        echo "recorded $(short "$rel") as the system files' version"
        return 0
    fi
    lock
    need_stamp; TO="$FROM"   # system files follow the deployed config version
    FROM="$(read_stamp "$SYS_STAMP")"; rc=$?
    [ $rc -eq 1 ] && die "no system version recorded yet. If the system files match a commit (e.g. right after install.sh): ./update.sh system mark [rev]"
    [ $rc -ne 0 ] && die "the recorded system version isn't in this repo: ./update.sh system mark <the rev it really is>"
    if [ -z "$(sys_changes "$FROM" "$TO")" ] && [ -z "$(retired_installed)" ] && [ -z "$(pkg_missing "$TO")" ]; then
        # Nothing system-level between the two: just move the version along
        [ "$FROM" = "$TO" ] || write_stamp "$SYS_STAMP" "$TO"
        rm -f "$OFFERED"
        echo "system is up to date ($(short "$TO")): system files, packages, services"; return 0
    fi
    if [ -n "$SUDO" ]; then "$SUDO" -v || die "needs sudo"; fi
    WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

    while IFS= read -r -d '' status && IFS= read -r -d '' path; do
        case "$status" in D) deleted+=("$path") ;; *) added+=("$path") ;; esac
    done < <(git diff --no-renames --name-status -z "$FROM" "$TO")
    for rel in "${added[@]}"; do sys_deploy_file "$rel"; done
    for rel in "${deleted[@]}"; do sys_remove_file "$rel"; done
    sys_packages
    sys_retired
    printf '%s\n' "${added[@]}" "${deleted[@]}" | grep -q '^cage/' \
        && NOTES+=("cage/ changed: the patched cage comes from the mdukhota/test1 COPR -- rebuild it there")
    sys_followups

    if [ ${#ERRORS[@]} -eq 0 ]; then
        write_stamp "$SYS_STAMP" "$TO" && poke_shell || ERRORS+=("couldn't record the system version")
        rm -f "$OFFERED"
    fi
    [ ${#ERRORS[@]} -gt 0 ] && NOTES+=("system version left at $(short "$FROM"); re-run ./update.sh system to retry")
    report "sichos system $(date '+%F %T'): $(short "$FROM") -> $(short "$TO")" | tee -a "$LOG"
    [ ${#ERRORS[@]} -eq 0 ]
}

# Installs whatever packages.txt / sichos-packages.txt list that this
# machine lacks -- `system` without the system files. Works before anything
# is deployed (install.sh runs it; then it reads HEAD), otherwise reads the
# deployed commit. --check only lists what's missing; --worktree reads the
# checkout's uncommitted lists instead (to try an edit to them).
cmd_packages() {
    local check=0 src="" a
    for a in "$@"; do
        case "$a" in --check) check=1 ;; --worktree) src=worktree ;; *) die "packages: unknown option $a" ;; esac
    done
    [ -n "$src" ] || src="$(deployed_rev 2>/dev/null)" || src="$(resolve HEAD)" || die "no HEAD"
    if [ "$check" -eq 1 ]; then
        a="$(pkg_missing "$src")"
        if [ -n "$a" ]; then echo "$a"; return 1; fi
        echo "nothing missing"; return 0
    fi
    lock
    if [ -z "$(pkg_missing "$src")" ]; then echo "packages: nothing missing"; return 0; fi
    if [ -n "$SUDO" ]; then "$SUDO" -v || die "needs sudo"; fi
    FROM="$src" TO="$src"
    sys_packages
    report "sichos packages $(date '+%F %T')" | tee -a "$LOG"
    [ ${#ERRORS[@]} -eq 0 ]
}

# ------------------------------------------------------------- read-only

# Tells a running Control Center to re-read `info` (SichosVersion.qml): its
# FileViews can't see the stamps change, they're replaced by rename.
poke_shell() {
    [ "$REAL_HOME" -eq 1 ] && command -v quickshell >/dev/null || return 0
    (LANG=C.UTF-8 timeout 3 quickshell ipc --any-display call sichosversion refresh >/dev/null 2>&1 &)
    return 0
}

cmd_info() {
    local head dep sys branch upstream ab="" ahead="" behind="" fetched=0 n_conf=0 sys_pending="" hooks=1 deployed_at="" tag=""
    local fh
    fh="$(git rev-parse --git-path FETCH_HEAD)"; [[ "$fh" = /* ]] || fh="$HERE/$fh"
    if [ "${1:-}" = --fetch ] && git rev-parse -q --verify '@{u}' >/dev/null; then
        if [ ! -f "$fh" ] || [ $(( $(date +%s) - $(stat -c %Y "$fh") )) -gt 600 ]; then
            # Background-safe: no hooks run on fetch, and a dead network just times out
            GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=5" \
                timeout 20 command git -C "$HERE" fetch -q 2>/dev/null
        fi
    fi
    head="$(resolve HEAD)"
    dep="$(deployed_rev 2>/dev/null)"
    sys="$(read_stamp "$SYS_STAMP" 2>/dev/null)"
    branch="$(git symbolic-ref --short -q HEAD)"
    upstream="$(git rev-parse --abbrev-ref -q '@{u}' 2>/dev/null)"
    if [ -n "$upstream" ]; then
        ab="$(git rev-list --left-right --count "HEAD...@{u}" 2>/dev/null)"
        ahead="${ab%%[[:space:]]*}"; behind="${ab##*[[:space:]]}"
    fi
    [ -f "$fh" ] && fetched="$(stat -c %Y "$fh")"
    [ -d "$CONFLICTS" ] && n_conf="$(find "$CONFLICTS" -type f | wc -l)"
    # Everything `system` would do: changed system files, missing list
    # items, retired packages (the same things `status` lists)
    [ -n "$sys" ] && [ -n "$dep" ] && sys_pending="$(sys_changes "$sys" "$dep" | wc -l)"
    [ -n "$dep" ] && sys_pending=$(( ${sys_pending:-0} + $(pkg_missing "$dep" | wc -l) + $(retired_installed | wc -l) ))
    { [ "$(git config core.hooksPath)" = githooks ] && [ "$(git config --bool sichos.autodeploy)" != false ]; } || hooks=0
    [ -n "$dep" ] && deployed_at="$(awk -v r="$dep" '$2 == r { t = $1 } END { print t }' "$HISTORY" 2>/dev/null)"
    [ -n "$dep" ] && tag="$(git describe --tags --exact-match "$dep" 2>/dev/null)"
    python3 -c 'import json, sys; a = sys.argv[1:]; print(json.dumps(dict(zip(a[0::2], a[1::2]))))' \
        repo "$HERE" host "$(hostname)" branch "$branch" \
        head "$(short "$head")" head_subject "$(git log -1 --format=%s "$head")" \
        deployed "${dep:+$(short "$dep")}" \
        deployed_subject "${dep:+$(git log -1 --format=%s "$dep")}" \
        deployed_date "${dep:+$(git log -1 --format=%cI "$dep")}" \
        deployed_at "$deployed_at" tag "$tag" \
        deployed_branches "${dep:+$(git branch --format='%(refname:short)' --contains "$dep" 2>/dev/null | paste -sd' ')}" \
        pinned "$(cat "$PIN" 2>/dev/null)" \
        behind_head "${dep:+$(git rev-list --count "$dep..$head" 2>/dev/null)}" \
        upstream "$upstream" ahead "$ahead" behind "$behind" fetched "$fetched" \
        dirty "$(git status --porcelain 2>/dev/null | wc -l)" \
        conflicts "$n_conf" system "${sys:+$(short "$sys")}" system_pending "$sys_pending" hooks "$hooks" \
        live "$( [ -f "$LIVE" ] && wc -l < "$LIVE" || echo 0)"
}

cmd_list() {
    local n="${1:-15}" dep head full rest m h
    dep="$(deployed_rev 2>/dev/null)"; head="$(resolve HEAD)"
    git log -n "$n" --topo-order --format='%H %h %ad%d %s' --date=short "$head" ${dep:+"$dep"} |
    while read -r full rest; do
        m=" "; [ "$full" = "$dep" ] && m="*"
        h=" "; [ "$full" = "$head" ] && h="H"
        echo "$m$h $rest"
    done
}

cmd_status() {
    local dep sys head rel dest f n=0
    head="$(resolve HEAD)"
    if dep="$(deployed_rev)"; then
        echo "deployed: $(git log -1 --format='%h %ad %s' --date=short "$dep")"
    else
        dep=""
        echo "deployed: unknown (./update.sh mark <rev> once ~/.config matches a commit)"
    fi
    echo "HEAD:     $(git log -1 --format='%h %ad %s' --date=short "$head")"
    if [ -f "$PIN" ]; then echo "pinned to $(cat "$PIN") (hooks don't follow HEAD)"
    elif [ -n "$dep" ] && [ "$dep" != "$head" ]; then echo "not at HEAD (./update.sh to deploy it)"; fi
    [ "$(git config core.hooksPath)" = githooks ] || echo "auto-deploy hooks: not enabled (git config core.hooksPath githooks)"
    [ "$(git config --bool sichos.autodeploy)" = false ] && echo "auto-deploy hooks: off (git config sichos.autodeploy)"

    if sys="$(read_stamp "$SYS_STAMP")"; then
        if [ -n "$dep" ] && [ "$sys" != "$dep" ]; then
            f="$(sys_changes "$sys" "$dep")"
            if [ -n "$f" ]; then
                echo "system files at $(short "$sys"); changed since:"
                sed 's/^/  /' <<< "$f"
                echo "  -> ./update.sh system"
            fi
        fi
    else
        echo "system files: no version recorded (./update.sh system mark <rev> once they match a commit)"
    fi
    if [ -n "$dep" ]; then
        f="$(pkg_missing "$dep")"
        if [ -n "$f" ]; then
            echo "missing from packages.txt / $PKG_LIST:"
            sed 's/^/  /' <<< "$f"
            echo "  -> ./update.sh system"
        fi
        f="$(retired_installed)"
        [ -n "$f" ] && echo "retired, still installed: $(paste -sd' ' <<< "$f") -> ./update.sh system"
    fi

    load_live
    if [ ${#LIVE_SHA[@]} -gt 0 ]; then
        echo "live from ./update.sh try (uncommitted; commit them or ./update.sh undo):"
        for rel in $(printf '%s\n' "${!LIVE_SHA[@]}" | sort); do
            dest="$(dest_for "$rel")"
            if live_ours "$rel" "$dest"; then f=""; else f="  (edited since)"; fi
            [ "${LIVE_SHA[$rel]}" = deleted ] && f=" (deleted)$f"
            echo "  $(tilde "$dest")$f"
        done
    fi
    if [ -d "$CONFLICTS" ] && [ -n "$(find "$CONFLICTS" -type f -print -quit)" ]; then
        echo "parked versions waiting for a manual merge:"
        find "$CONFLICTS" -type f | sort | while read -r f; do
            rel="${f#"$CONFLICTS"/}"
            if [[ "$rel" == system/* ]]; then dest="$(sys_dest_for "${rel#system/}")"; else dest="$(tilde "$(dest_for "$rel")")"; fi
            echo "  $dest  <-  $(tilde "$f")"
        done
    fi

    [ -n "$dep" ] || return 0
    WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
    echo "deployed files that differ from $(short "$dep"):"
    while IFS= read -r -d '' rel; do
        dest="$(dest_for "$rel")"
        [ -z "$dest" ] && continue
        skipped "$rel" "$dest" && continue
        [ -n "${LIVE_SHA[$rel]:-}" ] && continue
        if [ ! -e "$dest" ]; then
            echo "  missing   $(tilde "$dest")"; n=$((n + 1))
        elif git cat-file -e "$dep:$rel" 2>/dev/null && ! unmodified_since "$dep" "$rel" "$dest" "$WORK/f"; then
            echo "  modified  $(tilde "$dest")"; n=$((n + 1))
        fi
    done < <(git ls-tree -r -z --name-only "$dep")
    [ "$n" -eq 0 ] && echo "  none"
    [ "$n" -gt 0 ] && echo "  (./update.sh undo --all puts these back, with backups)"
    return 0
}

# Lets the Version tile find this checkout (the deployed config doesn't
# know where its repo lives). Main checkout only, never a worktree's copy.
if [ "$(git rev-parse --git-dir 2>/dev/null)" = "$(git rev-parse --git-common-dir 2>/dev/null)" ] \
    && [ "$(cat "$STATE/repo" 2>/dev/null)" != "$HERE" ]; then
    printf '%s\n' "$HERE" > "$STATE/repo"
fi

case "${1:-latest}" in
    latest) cmd_latest ;;
    switch) cmd_switch "${2:-}" ;;
    back) cmd_back ;;
    list) cmd_list "${2:-}" ;;
    status) cmd_status ;;
    system) cmd_system "${2:-}" "${3:-}" ;;
    packages) shift; cmd_packages "$@" ;;
    install) cmd_install ;;
    info) cmd_info "${2:-}" ;;
    try) shift; cmd_try "$@" ;;
    undo) shift; cmd_undo "$@" ;;
    mark) cmd_mark "${2:-}" ;;
    --hook) cmd_hook ;;
    -h|--help|help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' ;;
    *) die "unknown command: $1 (see ./update.sh --help)" ;;
esac
