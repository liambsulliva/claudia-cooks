# compiles a page script with the shared page driver beside it
# usage: . test/lib/webkit/run-page.sh, then run_with_page main.swift [arguments]
. "$(dirname "$0")/lib/build-core.sh"

run_with_page() {
    page_main=$1
    shift
    swiftc $core_flags -I "$core" -L "$core" -lClaudiaCore -Xlinker -rpath -Xlinker "$core" \
        "$core_root"/test/lib/*.swift "$core_root"/test/lib/webkit/*.swift "$page_main" -o "$(dirname "$page_main")/test"
    (cd "$core_root/claudia-cooks" && "$(dirname "$page_main")/test" "$@")
}
