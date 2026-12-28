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
import Foundation
import TurboFieldfare

for setup in EngineSetup.allCases {
    let phone = setup.configuration
    precondition(phone.headPath == .logits, "\(setup) would refuse every recipe")
    precondition(phone.prefillPolicy == .chunked)
    precondition(!phone.readsExpertsDirectly || !phone.rdadviseEnabled, "\(setup) would read every expert twice")
    precondition(!phone.fastPrefill || (phone.prefillChunkTokens == 1024 && !phone.mapsExpertsWhileWriting))
}
precondition(EngineSetup.chosen == .fast24)
EngineSetup.direct32.save(recipeSeconds: 80)
EngineSetup.direct24.save(recipeSeconds: 70)
EngineSetup.direct24.save(recipeSeconds: nil)
let scores = UserDefaults.standard.dictionary(forKey: "engineScores1") as? [String: Double]
UserDefaults.standard.removeObject(forKey: "engineScores1")
precondition(scores == ["direct32": 80], "a setup that failed keeps its old score")
print("All \(EngineSetup.allCases.count) of the phone's engine setups allow sampling")
SWIFT
swiftc -swift-version 6 -parse-as-library -emit-library -static -emit-module -module-name TurboFieldfare \
    -emit-module-path "$out/TurboFieldfare.swiftmodule" -o "$out/libTurboFieldfare.a" "$out/policies.swift" \
    "$engine/Runtime/Configuration/RuntimeConfiguration.swift" "$engine/Runtime/Prefill/PrefillRuntimeConfig.swift"
swiftc -swift-version 5 -I "$out" -L "$out" -lTurboFieldfare claudia-cooks-ios/Engine/PhoneConfiguration.swift "$out/main.swift" -o "$out/check"
"$out/check"
