#!/bin/bash
# Installing and updating from a clone that is checked out at a tag or commit, as the
# README recommends for a fixed version: there is nothing to pull, and that is no error.
# shellcheck disable=SC1090,SC2034
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# A clone of this checkout, on a detached HEAD; $TMP/bin is its DEVVM_BIN_DIR
detached_clone() {
    git clone -q "$ROOT" "$TMP/clone"
    git -C "$TMP/clone" checkout -q --detach
}

test_install_from_a_detached_clone() {
    detached_clone
    cp "$ROOT/install.sh" "$TMP/clone/install.sh"   # the script under test, committed or not
    DEVVM_BIN_DIR=$TMP/bin sh "$TMP/clone/install.sh" > "$TMP/out" 2>&1 ||
        fail "install.sh failed: $(cat "$TMP/out")"
    [ -L "$TMP/bin/devvm" ] || fail "no link in $TMP/bin"
    assert_contains "$(cat "$TMP/out")" "Linked $TMP/bin/devvm"
}

test_update_on_a_detached_clone() {
    . "$DEVVM"
    detached_clone
    HERE=$TMP/clone
    # Not in a condition: there, errexit would be off and a failed pull would go unnoticed
    set +e
    (set -e; cmd_update) >"$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -eq 0 ] || fail "update failed: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "devvm "
}

run_tests
