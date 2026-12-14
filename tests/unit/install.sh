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

# A first install pulls nothing: git's "Already up to date." read as if devvm had been
# installed before (hallway test of 2026-12-12); a second run updates
test_a_first_install_does_not_pull() {
    # A clone on a branch, as a user's is, even where the tests run from a detached commit
    # (CI checks out a pull request's merge commit, on no branch)
    git clone -q "$ROOT" "$TMP/src"
    git -C "$TMP/src" switch -q -C devvm-test
    git clone -q "$TMP/src" "$TMP/clone"
    cp "$ROOT/install.sh" "$TMP/clone/install.sh"
    DEVVM_BIN_DIR=$TMP/bin sh "$TMP/clone/install.sh" > "$TMP/out" 2>&1 ||
        fail "install.sh failed: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/out")" "up to date"
    assert_contains "$(cat "$TMP/out")" "Linked $TMP/bin/devvm"
    DEVVM_BIN_DIR=$TMP/bin sh "$TMP/clone/install.sh" > "$TMP/out" 2>&1 ||
        fail "install.sh failed: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "up to date"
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

# devvm --version (uellue-bot/devvm#16): the commit devvm runs from, its date, and
# whether it is a release, from the clone's own refs only, as werkstatt-update keeps them.
# A clone of two commits holds the devvm under test; nothing reaches a network.
version_clone() {
    mkdir "$TMP/v"
    cp "$DEVVM" "$TMP/v/devvm"
    git_q -C "$TMP/v" init -q -b main
    git_q -C "$TMP/v" add devvm
    GIT_COMMITTER_DATE=2026-12-01T10:00:00Z git_q -C "$TMP/v" commit -q -m one
    GIT_COMMITTER_DATE=2026-12-02T10:00:00Z git_q -C "$TMP/v" commit -q --allow-empty -m two
    git -C "$TMP/v" checkout -q --detach
}

test_version_of_a_release() {
    version_clone
    git -C "$TMP/v" update-ref refs/remotes/origin/stable HEAD
    local out head
    out=$("$TMP/v/devvm" --version)
    head=$(git -C "$TMP/v" rev-parse HEAD)
    assert_contains "$out" "devvm $head"
    assert_contains "$out" "2026-12-02"
    assert_contains "$out" "a release"
    assert_contains "$out" "werkstatt-update --status"
    # An older release, an ancestor of stable, is a release too
    git -C "$TMP/v" checkout -q --detach HEAD~1
    assert_contains "$("$TMP/v/devvm" --version)" "a release"
}

test_version_of_a_candidate() {
    version_clone
    git -C "$TMP/v" update-ref refs/remotes/origin/stable HEAD~1
    assert_contains "$("$TMP/v/devvm" --version)" "a candidate"
    # The release werkstatt-update took last counts before origin/stable
    git -C "$TMP/v" update-ref refs/werkstatt-update/release HEAD
    assert_contains "$("$TMP/v/devvm" --version)" "a release"
}

test_version_without_a_stable_branch() {
    version_clone
    assert_contains "$("$TMP/v/devvm" --version)" "not known"
}

test_version_needs_no_libvirt() {
    # Answered before the check of the prerequisites, which a fresh workstation fails
    version_clone
    mkdir "$TMP/bin"
    cat > "$TMP/bin/id" <<'EOF'
#!/bin/sh
case "$1" in -u) echo 1000 ;; -un) echo dev ;; *) echo dev users ;; esac
EOF
    chmod +x "$TMP/bin/id"
    PATH=$TMP/bin:$PATH "$TMP/v/devvm" --version > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/out")" "usermod"
    assert_fails "$TMP/v/devvm" --version extra
}

run_tests
