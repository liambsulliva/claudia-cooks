#!/bin/sh
# a running countdown is redrawn once for every second it shows, and a still one once a minute
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import SwiftUI

let start = Date(timeIntervalSinceReferenceDate: 820_000_000.37)
func shown(_ date: Date, until end: Date) -> Int { Int(max(end.timeIntervalSince(date), 0).rounded(.up)) }
for length in [3.0, 90, 2.4, 0.3] {
    let end = start + length
    let seconds = SecondTicks(end: end).entries(from: start, mode: .normal).prefix(Int(length.rounded(.up)) + 1).map { shown($0, until: end) }
    precondition(seconds == Array((0...Int(length.rounded(.up))).reversed()), "\(length): \(seconds)")
}
let still = Array(SecondTicks(end: nil).entries(from: start, mode: .normal).prefix(3))
precondition(still == [start, start + 60, start + 120])
print("countdown ticks pass")
SWIFT
swiftc -swift-version 5 -default-isolation MainActor Views/SecondTicks.swift "$out/main.swift" -o "$out/test"
"$out/test"
