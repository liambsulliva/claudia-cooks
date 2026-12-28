#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# stands in for the helper, and answers every health check
cat > "$out/TurboFieldfareServer" <<'PERL'
#!/usr/bin/perl
use IO::Socket::INET;
my %options = @ARGV;
my $server = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => $options{"--port"}, Listen => 5, ReuseAddr => 1) or die;
while (my $client = $server->accept) {
    while (my $line = <$client>) { last if $line =~ /^\r?\n$/ }
    print $client "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok";
    close $client;
}
PERL
chmod +x "$out/TurboFieldfareServer"

cat > "$out/main.swift" <<'SWIFT'
import AppKit

actor MLXModelCache {
    static let shared = MLXModelCache()
    func unload() async { try? await Task.sleep(for: .milliseconds(200)) }
}

nonisolated enum TurboFieldfareModelStore {
    static let serverModelID = "fake"
    static let isHardwareSupported = true
    static let recommendedMaxContext = 4096
    static let modelDirectoryURL = URL(fileURLWithPath: CommandLine.arguments[1])
    static let pidFileURL = modelDirectoryURL.appendingPathComponent("helper.pid")
    static func isInstalled(at url: URL = modelDirectoryURL) -> Bool { true }
}

nonisolated enum TurboFieldfareError: Error {
    case unsupportedHardware, helperBinaryMissing, modelNotInstalled
    case serverStartFailed(String)
}

func helperID() -> pid_t? {
    (try? String(contentsOf: TurboFieldfareModelStore.pidFileURL, encoding: .utf8)).flatMap {
        pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
func isGone(_ pid: pid_t) async -> Bool {
    for _ in 0..<100 {
        if kill(pid, 0) != 0 { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

DispatchQueue.global().asyncAfter(deadline: .now() + 60) { fatalError("the helper took too long") }
let controller = TurboFieldfareServerController.shared

// a model switched away while the other one unloads starts no helper
let early = Task { try await controller.ensureRunning() }
try? await Task.sleep(for: .milliseconds(50))
await controller.stop()
if case .success = await early.result { preconditionFailure("a stopped start went on") }
precondition(helperID() == nil, "a stopped start left a helper")

// a stop ends the helper, and the next request starts another
_ = try await controller.ensureRunning()
let first = helperID()!
await controller.stop()
let firstIsGone = await isGone(first)
precondition(firstIsGone, "stop left the helper running")
_ = try await controller.ensureRunning()
let second = helperID()!
precondition(second != first)

// quitting ends it before the notification returns, with no task left to wait for
try? await Task.sleep(for: .milliseconds(100))
NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
precondition(helperID() == nil)
let secondIsGone = await isGone(second)
precondition(secondIsGone, "quitting left the helper running")
print("the helper stops with a model switch and with the app")
exit(0)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    "$root/claudia-cooks/Services/TurboFieldfare/FastReadingPreferenceStore.swift" \
    "$root/claudia-cooks/Services/TurboFieldfare/TurboFieldfareServerController.swift" "$out/main.swift" -o "$out/test"
"$out/test" "$out"

# the helper also leaves by itself when the app crashes
{
    echo 'import Darwin'
    echo 'import Foundation'
    sed -n '/^let parent = getppid()/,/^parentWatch.resume()/p' "$root/TurboFieldfareHelper/main.swift"
    echo 'dispatchMain()'
} > "$out/watch.swift"
grep -q '^parentWatch.resume()' "$out/watch.swift"
mkdir "$out/watch" && mv "$out/watch.swift" "$out/watch/main.swift"
swiftc -swift-version 6 "$out/watch/main.swift" -o "$out/watcher"
sh -c '"$1" >/dev/null 2>&1 & echo $! > "$2"; sleep 4; kill -0 $!' sh "$out/watcher" "$out/watcher.pid"
orphan=$(cat "$out/watcher.pid")
sleep 5
if kill -0 "$orphan" 2>/dev/null; then
    kill "$orphan"
    echo "the helper outlived its parent"
    exit 1
fi
echo "the helper leaves when the app crashes"
