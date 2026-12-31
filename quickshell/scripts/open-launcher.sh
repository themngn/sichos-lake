#!/usr/bin/env bash
# SUPER+Q / SUPER+SHIFT+Q (hypr/keybindings.lua): toggle the launcher, or, if
# quickshell isn't running, start it and open the launcher once it answers.
#   open-launcher.sh Full|Apps
view=${1:-Full}

# Exits non-zero only when there's no running instance. A shell that is up but
# still loading answers "Target not found." with exit status 0, so it's never
# mistaken for a missing one and started twice.
quickshell ipc call launcher "toggle$view" && exit

# One starter at a time: a second press while the shell loads does nothing.
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/sichos-open-launcher.lock"
flock -n 9 || exit 0

# Same start as hypr/autostart.lua: through oled-text's launcher where it's
# installed. 9>&- so the shell doesn't keep holding the lock.
launch=$HOME/.local/lib/sichos-oled-text/launch
[ -x "$launch" ] || launch=
setsid $launch quickshell >/dev/null 2>&1 9>&- &

# open, not toggle: the call that gets through must not close it. Success
# prints nothing.
for _ in {1..100}; do
    sleep 0.1
    out=$(quickshell ipc call launcher "open$view" 2>&1) && [ -z "$out" ] && exit 0
done
exit 1
