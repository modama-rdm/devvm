#!/bin/bash
# The private-data check (tools/check_private_data.py, a copy of Werkstatt's) and the pre-push
# hook that runs it before tests/run.sh, in throwaway repositories
# shellcheck disable=SC1090,SC2016,SC2034,SC2317  # SC2317: called indirectly; SC2016: the stub's own $
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

test_the_checks_own_tests() {
    command -v python3 > /dev/null || skip "python3 is not installed"
    # No __pycache__ in tests/: its compiled examples would be found by the check itself
    PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s "$TESTS_DIR" -p check_private_data_test.py
}

# A project with the real hook and check, a stand-in for tests/run.sh that notes that it ran
# and whether it got GIT_DIR, a bare remote, and a clone of it with the hooks switched on
setup_project() {
    command -v python3 > /dev/null || skip "python3 is not installed"
    mkdir -p .githooks tools tests
    cp "$ROOT/.githooks/pre-push" .githooks/
    cp "$ROOT/tools/check_private_data.py" tools/
    printf '#!/bin/sh\necho ran >> "%s/ran"\nenv | grep -q "^GIT_DIR=" && echo GIT_DIR >> "%s/ran"\nexit "${STUB_STATUS:-0}"\n' \
        "$TMP" "$TMP" > tests/run.sh
    chmod +x tests/run.sh
    git_q add -A
    git_q commit -q -m project
    git_q clone -q --bare . "$TMP/remote.git"
    git_q clone -q "$TMP/remote.git" "$TMP/clone"
    cd "$TMP/clone"
    git_q config core.hooksPath .githooks
}

test_a_clean_push_runs_the_tests() {
    setup_project
    echo harmless > a.txt
    git_q add a.txt
    git_q commit -q -m harmless
    git_q push -q origin main 2> "$TMP/err"
    assert_eq "$(cat "$TMP/ran")" ran
    assert_contains "$(cat "$TMP/err")" "no private data found"
}

test_a_token_stops_the_push_before_the_tests() {
    setup_project
    token="gh""p_$(printf 'Z9%.0s' $(seq 18))"
    echo "key = $token" > a.txt
    git_q add a.txt
    git_q commit -q -m "a key"
    assert_fails git_q push -q origin main
    assert_contains "$(cat "$TMP/out")" "GitHub token"
    assert_not_contains "$(cat "$TMP/out")" "$token"
    [ ! -e "$TMP/ran" ] || fail "the tests ran after a finding"
    assert_eq "$(git_q -C "$TMP/remote.git" rev-parse main)" "$(git_q rev-parse HEAD~1)" "the remote is unchanged"
}

test_a_failing_run_stops_the_push() {
    setup_project
    echo harmless > a.txt
    git_q add a.txt
    git_q commit -q -m harmless
    STUB_STATUS=1 assert_fails git_q push -q origin main
    assert_eq "$(git_q -C "$TMP/remote.git" rev-parse main)" "$(git_q rev-parse HEAD~1)" "the remote is unchanged"
}

test_from_a_linked_worktree_the_tests_get_no_git_dir() {
    # git hands a hook in a linked worktree GIT_DIR; tests that inherit it change that
    # repository instead of their scratch ones
    setup_project
    git_q worktree add -q -b topic "$TMP/wt"
    cd "$TMP/wt"
    echo harmless > b.txt
    git_q add b.txt
    git_q commit -q -m harmless
    git_q push -q origin topic 2> /dev/null
    assert_eq "$(cat "$TMP/ran")" ran
}

run_tests
