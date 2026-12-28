#!/bin/sh
# the phone's engine settings have to allow sampling, since recipes are written above temperature 0
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
engine=Packages/TurboFieldfareKit/Sources/TurboFieldfare
{
    awk '/^public enum RDAdvicePolicyMode/,/^}/' "$engine/Runtime/Inference/RealForwardRunner.swift"
    awk '/^public enum ExpertCachePolicy/,/^}/' "$engine/Infrastructure/Streaming/PreadExpertStreamer.swift"
} > "$out/policies.swift"
cat > "$out/main.swift" <<'SWIFT'
import TurboFieldfare

let phone = RuntimeConfiguration.phone
precondition(phone.headPath == .logits, "the engine would refuse every recipe")
precondition(phone.prefillPolicy == .chunked)
print("The phone's engine settings allow sampling with \(phone.expertCacheSlots) expert slots")
SWIFT
swiftc -swift-version 6 -parse-as-library -emit-library -static -emit-module -module-name TurboFieldfare \
    -emit-module-path "$out/TurboFieldfare.swiftmodule" -o "$out/libTurboFieldfare.a" "$out/policies.swift" \
    "$engine/Runtime/Configuration/RuntimeConfiguration.swift" "$engine/Runtime/Prefill/PrefillRuntimeConfig.swift"
swiftc -swift-version 5 -I "$out" -L "$out" -lTurboFieldfare claudia-cooks-ios/Engine/PhoneConfiguration.swift "$out/main.swift" -o "$out/check"
"$out/check"
