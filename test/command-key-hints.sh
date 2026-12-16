#!/bin/sh
# checks when holding ⌘ brings up the sidebar's recipe numbers, and when it hides them
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit

var failures = 0
func check(_ isTrue: Bool, _ what: String) {
    if !isTrue { failures += 1; print("FAIL \(what)") }
}
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

check(CommandKeyHold.isCommandAlone([.command]), "⌘ alone")
check(CommandKeyHold.isCommandAlone([.command, .capsLock]), "⌘ with caps lock on")
check(!CommandKeyHold.isCommandAlone([.command, .shift]), "⇧⌘")
check(!CommandKeyHold.isCommandAlone([]), "no keys")

var isDown = true
let hold = CommandKeyHold(delay: .milliseconds(150))

// a quick shortcut
hold.keysChanged { isDown }
await wait(30)
isDown = false
hold.keysChanged { isDown }
await wait(250)
check(!hold.isHeld, "a quick press showed the numbers")

// held, then released
isDown = true
hold.keysChanged { isDown }
check(!hold.isHeld, "showed at once")
await wait(400)
check(hold.isHeld, "a held key showed nothing")
isDown = false
hold.keysChanged { isDown }
check(!hold.isHeld, "a released key left the numbers up")

// a release that never reaches the app
isDown = true
hold.keysChanged { isDown }
await wait(400)
isDown = false
await wait(500)
check(!hold.isHeld, "a missed release left the numbers up")
isDown = true
hold.keysChanged { isDown }
await wait(400)
check(hold.isHeld, "holding again after a missed release showed nothing")

guard failures == 0 else { print("\(failures) failed"); exit(1) }
print("Holding ⌘ shows the numbers, and a quick press or a release hides them")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Utilities/CommandKeyHold.swift "$out/main.swift" -o "$out/test"
"$out/test"
