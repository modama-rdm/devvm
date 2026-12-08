#!/bin/bash
# setup: the site settings it writes and what it checks on the way, with the answers on
# standard input.
# shellcheck disable=SC1090,SC2034,SC2317
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# $TMP is mode 0700 as mktemp makes it, which is what setup would find first
test_setup_names_the_folder_above_the_pool_that_others_cannot_search() {
    . "$DEVVM"
    chmod o+x "$TMP"
    mkdir -m 700 "$TMP/private"
    rm "$HOME/.config/devvm/site.env"
    out=$(printf '%s\n%s\n' "$TMP/private/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "$TMP/private"
    assert_contains "$out" "chmod o+x $TMP/private"
    assert_contains "$out" "outside the home folder"
    assert_not_contains "$out" "$TMP/private/pool is not"
}

test_setup_says_nothing_when_the_path_to_the_pool_is_searchable() {
    . "$DEVVM"
    chmod o+x "$TMP"
    rm "$HOME/.config/devvm/site.env"
    out=$(printf '%s\n%s\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_not_contains "$out" "chmod o+x"
}

run_tests
