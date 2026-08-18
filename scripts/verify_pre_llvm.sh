#!/bin/sh
set -eu
cache_dir="${CRYSTAL_CACHE_DIR:-/tmp/alice-crystal-cache}"
CRYSTAL_CACHE_DIR="$cache_dir" crystal tool format --check src spec
CRYSTAL_CACHE_DIR="$cache_dir" crystal spec
CRYSTAL_CACHE_DIR="$cache_dir" crystal build src/alice.cr -o /tmp/alice-pre-llvm
/tmp/alice-pre-llvm check tests/fixtures/pre_llvm_smoke.alice
/tmp/alice-pre-llvm resolve .
/tmp/alice-pre-llvm check-lock .
/tmp/alice-pre-llvm bundle . /tmp/alice-pre-llvm.alb
/tmp/alice-pre-llvm verify-bundle /tmp/alice-pre-llvm.alb
cc -std=c11 -Wall -Werror -Isrc/alice/runtime/embed src/alice/runtime/embed/alice_runtime.c tests/integration/embed_runtime.c -o /tmp/alice-embed-smoke
/tmp/alice-embed-smoke
cc -std=c11 -Wall -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -Isrc/alice/runtime/embed src/alice/runtime/embed/alice_runtime.c tests/integration/embed_runtime.c -o /tmp/alice-embed-sanitize
ASAN_OPTIONS=detect_leaks=0 /tmp/alice-embed-sanitize
