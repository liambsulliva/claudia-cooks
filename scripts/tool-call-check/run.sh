#!/bin/sh
# counts how a custom model's tool calls do in the app's own edit path, keeping each raw reply, for score.mjs to read
# usage: run.sh model report-name job [job ...], where a job is cases:5, sets:3, recipes:1 or gemma, with the number of rounds
# THINK=1 leaves the model's thinking on, which the app turns off, and allows 6,000 more tokens for it
# SERVER=http://127.0.0.1:8099 sends the same prompts to a llama-server in place of MLX, for a GGUF file the app can't load
# SHARD and SHARDS split a job between processes, and BUILD=0 skips the build
# reports go to build/tool-call-check, and mlx-edit-check/run.sh has to run first, since this shares its packages, build and model
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
here="$root/scripts/tool-call-check"
shared="$root/build/mlx-edit-check"
work="$root/build/tool-call-check"
src="$work/Sources/MLXEditCheck"
mkdir -p "$work"
if [ "${BUILD:-1}" = 1 ]; then
    rm -rf "$src"
    mkdir -p "$src"
    cp "$root/scripts/mlx-edit-check/Package.swift" "$shared/Package.resolved" "$work/"
    cp "$shared"/Sources/MLXEditCheck/*.swift "$src/"
    cp "$here/main.swift" "$here/probe.swift" "$src/"
    # the client's prompts, parsing and settings stay as they are, apart from where its session comes from
    sed -e 's/ModelContainer/ProbeContainer/g' -e 's/MLXModelCache/ProbeModelCache/g' -e 's/= ChatSession(/= ProbeSession(/' \
        "$root/claudia-cooks/Services/MLX/MLXClient.swift" > "$src/MLXClient.swift"
    (cd "$work" && xcodebuild -quiet -scheme MLXEditCheck -configuration Release -destination "platform=macOS,arch=arm64" \
        -derivedDataPath "$work/derived" -clonedSourcePackagesDirPath "$shared/packages" -packageCachePath "$shared/package-cache" \
        -skipPackagePluginValidation -skipMacroValidation build >"$work/build.log" 2>&1) || {
        rg 'error:' "$work/build.log" | sort -u | head -n 30
        exit 3
    }
    cp "$root"/claudia-cooks/Resources/*.json "$work/derived/Build/Products/Release/"
fi
[ $# -gt 0 ] || exit 0
model=$1
name=$2
shift 2
# the same empty home as mlx-edit-check, which holds the model and keeps the user's recipes and settings out
CFFIXED_USER_HOME="$shared/home" HOME="$shared/home" HF_HOME="$shared/home/huggingface" \
    "$work/derived/Build/Products/Release/MLXEditCheck" "$root" "$model" "$work/$name.jsonl" "$@"
