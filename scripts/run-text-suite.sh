#!/bin/sh
# runs every test of the recipe text on a Mac, from the model's reply to the page and back, and lists the ones that fail
# usage: scripts/run-text-suite.sh [name...], where a name such as chip or text-editing runs only the tests that contain it
set -u
root=$(cd "$(dirname "$0")/../test" && pwd)
cd "$root"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
ran=0
failed=

wanted() {
    [ $# -gt 1 ] || return 0
    script=$1
    shift
    for name in "$@"; do
        case $script in *"$name"*) return 0 ;; esac
    done
    return 1
}

for script in chip-*.sh edit-*.sh generation-parsing.sh markup-*.sh paper-*.sh real-output.sh recipe-*.sh rich-chips.sh section-edits.sh \
    servings-scaling.sh text-*.sh unit-conversion.sh word-diff.sh; do
    wanted "$script" "$@" || continue
    start=$(date +%s)
    ran=$((ran + 1))
    if sh "$root/$script" >"$log" 2>&1; then
        echo "pass  $script  $(($(date +%s) - start)) s"
    else
        echo "FAIL  $script"
        sed "/^20[0-9-]* [0-9:.]* test\[/d" "$log" | tail -30 | cut -c1-700 | sed "s/^/      /"
        failed="$failed $script"
    fi
done

[ "$ran" -gt 0 ] || { echo "no test matches $*"; exit 1; }
[ -z "$failed" ] || { echo "failed:$failed"; exit 1; }
echo "all $ran pass"
