#!/bin/bash
# reset (and so test) looks into the VM for work that the revert would delete, and asks.
# libvirt is replaced by stubs; the command devvm would run over SSH runs locally, in
# the test's HOME, which then plays the VM user's home folder.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# $TMP/state is libvirt's state of the VM; virsh logs its calls to $TMP/calls. SSH runs
# the command locally. confirm is replaced to log its question and answer ANSWER; the
# real one is tried in test_no_terminal.
stub_vm() {
    echo "${1:-running}" > "$TMP/state"
    : > "$TMP/calls"
    ANSWER=n
    require_vm() { :; }
    check_shares() { :; }
    snapshot_exists() { :; }
    sync_clock() { :; }
    has_managed_save() { [ -e "$TMP/saved" ]; }
    vm_state() { cat "$TMP/state"; }
    vm_ssh() { [ "$1" != -o ] || shift 2; bash -c "$1"; }
    virsh() { echo "$*" >> "$TMP/calls"; }
    [ -n "${2:-}" ] || confirm() { echo "confirm: $1 ($2)" >> "$TMP/calls"; [ "$ANSWER" = y ] || exit 1; }
}

reverted() { grep -q '^snapshot-revert' "$TMP/calls"; }

# A repository in the VM's home with a remote (a bare repository of its own) that has
# its first commit
vm_repo() {   # NAME
    git_q init -q --bare -b main "$TMP/remote-$1"
    git_q clone -q "$TMP/remote-$1" "$HOME/$1" 2> /dev/null
    git_q -C "$HOME/$1" checkout -q -b main 2> /dev/null || true
    git_q -C "$HOME/$1" commit -q --allow-empty -m first
    git_q -C "$HOME/$1" push -q origin main 2> /dev/null
}

test_nothing_to_lose() {
    . "$DEVVM"; stub_vm
    out=$(cmd_reset < /dev/null)
    assert_eq "$out" "Reverted $DEVVM_VM_NAME to snapshot clean"
    vm_repo clean
    out=$(cmd_reset < /dev/null)
    assert_not_contains "$out" "$HOME/clean"
    assert_not_contains "$(cat "$TMP/calls")" confirm
}

test_unpushed_commit_is_listed() {
    . "$DEVVM"; stub_vm
    vm_repo proj; touch "$TMP/saved"
    git_q -C "$HOME/proj" commit -q --allow-empty -m second
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: main: 1 commit on no remote"
    assert_contains "$(cat "$TMP/out")" "lost as well"
    ! reverted || fail "reverted although the answer was no"
    assert_not_contains "$(cat "$TMP/calls")" managedsave-remove
    git_q -C "$HOME/proj" checkout -q -b topic
    git_q -C "$HOME/proj" commit -q --allow-empty -m third
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: topic: 2 commits on no remote"
}

test_changed_files_in_a_linked_worktree() {
    . "$DEVVM"; stub_vm
    vm_repo proj
    mkdir -p "$HOME/wt"
    git_q -C "$HOME/proj" worktree add -q -b side "$HOME/wt/side"
    touch "$HOME/wt/side/a" "$HOME/wt/side/b"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/wt/side: 2 changed files"
}

# The shared checkout is the host's and not looked at (README), also where create linked
# it into the VM user's home at its host path (hallway test of 2026-12-12, bug 8)
test_the_shared_checkout_linked_into_home_is_not_looked_at() {
    . "$DEVVM"; stub_vm
    git_q init -q -b main "$TMP/shared"
    touch "$TMP/shared/changed"
    ln -s "$TMP/shared" "$HOME/p"
    vm_workspace() { echo "$TMP/shared"; }
    out=$(cmd_reset < /dev/null)
    assert_not_contains "$out" "changed file"
    vm_repo proj
    touch "$HOME/proj/a"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: 1 changed file"
    assert_not_contains "$(cat "$TMP/out")" "$HOME/p:"
}

test_repository_without_a_remote() {
    . "$DEVVM"; stub_vm
    git_q clone -q "$TMP/repo" "$HOME/vmrepo"
    git_q -C "$HOME/vmrepo" remote remove origin
    out=$(cmd_reset < /dev/null)   # its head is a commit the host has
    assert_not_contains "$out" vmrepo
    : > "$TMP/calls"
    git_q -C "$HOME/vmrepo" commit -q --allow-empty -m "only in the VM"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/vmrepo: main: not fetched to the host"
    ! reverted || fail "reverted"
}

test_detached_head_and_stashes_are_listed() {
    . "$DEVVM"; stub_vm
    vm_repo proj
    git_q -C "$HOME/proj" checkout -q --detach
    out=$(cmd_reset < /dev/null)   # detached at a commit on a branch: nothing to lose
    assert_not_contains "$out" proj
    git_q -C "$HOME/proj" commit -q --allow-empty -m one
    git_q -C "$HOME/proj" commit -q --allow-empty -m two
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: detached HEAD: 2 commits on no branch"
    git_q -C "$HOME/proj" checkout -q main
    git_q -C "$HOME/proj" branch -q -D -f detached 2> /dev/null || true
    echo x > "$HOME/proj/f"; git_q -C "$HOME/proj" add f
    git_q -C "$HOME/proj" stash -q
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: 1 stash"
    echo y > "$HOME/proj/g"; git_q -C "$HOME/proj" add g; git_q -C "$HOME/proj" stash -q
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/proj: 2 stashes"
}

test_a_repository_without_a_commit() {
    . "$DEVVM"; stub_vm
    git_q init -q -b main "$HOME/empty"
    out=$(cmd_reset < /dev/null)
    assert_eq "$out" "Reverted $DEVVM_VM_NAME to snapshot clean"
    touch "$HOME/empty/file"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/empty: 1 changed file"
    assert_not_contains "$(cat "$TMP/out")" "could not be read"
}

test_repository_without_a_remote_outside_a_host_repository() {
    mkdir "$TMP/elsewhere"
    cd "$TMP/elsewhere"
    export DEVVM_VM_NAME=d6x
    . "$DEVVM"; stub_vm
    git_q init -q -b main "$HOME/vmrepo"
    git_q -C "$HOME/vmrepo" commit -q --allow-empty -m one
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/vmrepo: main: cannot be compared"
}

test_a_branch_head_that_is_no_commit_id() {
    . "$DEVVM"; stub_vm
    mkdir "$TMP/bin"
    printf '#!/bin/sh\necho "$*" >> "%s/git.log"\nexec /usr/bin/git "$@"\n' "$TMP" > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    PATH=$TMP/bin:$PATH
    vm_ssh() { printf 'H\t/home/x/r\t--upload-pack=evil\tmain\nEND\n'; }
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "/home/x/r: main: could not be read"
    ! grep -q -e '--upload-pack=evil' "$TMP/git.log" 2> /dev/null || fail "the string reached git"
}

test_the_answer_is_yes() {
    . "$DEVVM"; stub_vm
    vm_repo proj
    git_q -C "$HOME/proj" commit -q --allow-empty -m second
    ANSWER=y
    out=$(cmd_reset)
    assert_contains "$out" "1 commit on no remote"
    assert_contains "$out" "Reverted"
    reverted || fail "not reverted"
    assert_contains "$(cat "$TMP/calls")" "confirm: "
}

test_no_terminal() {
    . "$DEVVM"; stub_vm running real_confirm
    vm_repo proj
    git_q -C "$HOME/proj" commit -q --allow-empty -m second
    assert_fails cmd_reset < /dev/null
    assert_contains "$(cat "$TMP/out")" "reset -y"
    ! reverted || fail "reverted without a terminal"
}

test_y_skips_the_question() {
    . "$DEVVM"; stub_vm
    vm_repo proj
    git_q -C "$HOME/proj" commit -q --allow-empty -m second
    out=$(cmd_reset -y < /dev/null)
    assert_contains "$out" "$HOME/proj: main: 1 commit on no remote"
    assert_not_contains "$(cat "$TMP/calls")" confirm
    reverted || fail "not reverted"
    # the snapshot name still follows
    : > "$TMP/calls"
    cmd_reset -y dev < /dev/null > /dev/null
    assert_contains "$(cat "$TMP/calls")" "--snapshotname dev"
}

test_a_vm_that_is_shut_off() {
    . "$DEVVM"; stub_vm "shut off"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "Cannot look into $DEVVM_VM_NAME: it is shut off"
    assert_contains "$(cat "$TMP/out")" "lost as well"
    assert_contains "$(cat "$TMP/calls")" "confirm: "
    ! reverted || fail "reverted"
    out=$(cmd_reset -y)
    assert_contains "$out" "Cannot look"
    reverted || fail "not reverted with -y"
}

test_ssh_fails() {
    . "$DEVVM"; stub_vm
    vm_ssh() { return 255; }
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "Cannot look into $DEVVM_VM_NAME"
    assert_contains "$(cat "$TMP/out")" "lost as well"
    assert_contains "$(cat "$TMP/calls")" "confirm: "
}

test_a_broken_repository() {
    . "$DEVVM"; stub_vm
    mkdir -p "$HOME/broken/.git"
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "$HOME/broken: could not be read"
}

test_what_the_vm_says_is_data() {
    . "$DEVVM"; stub_vm
    vm_ssh() { printf 'W\t/home/x/\033[2Jr\t2\nEND\n'; }
    assert_fails cmd_reset
    case $(cat "$TMP/out") in *$'\033'*) fail "escape character reached the terminal" ;; esac
    assert_contains "$(cat "$TMP/out")" "2 changed files"
}

test_c1_controls_and_bidi_overrides_do_not_reach_the_terminal() {
    . "$DEVVM"; stub_vm
    local bad
    for bad in $'\xc2\x9b2J' $'\xe2\x80\xae'; do
        vm_ssh() { printf 'W\t/home/x/r%s\t2\nB\t/home/x/q\t1\tb%s\nEND\n' "$bad" "$bad"; }
        assert_fails cmd_reset
        case $(cat "$TMP/out") in *"$bad"*) fail "bytes of $bad reached the terminal" ;; esac
        assert_contains "$(cat "$TMP/out")" "2 changed files"
        assert_contains "$(cat "$TMP/out")" "1 commit on no remote"
    done
}

# What the VM sends is bounded in size, line length and time

test_a_huge_answer_is_not_printed() {
    . "$DEVVM"; stub_vm
    vm_ssh() { printf 'W\t/home/x/'; head -c 3000000 /dev/zero | tr '\0' a; printf '\t2\nEND\n'; }
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "Cannot look into $DEVVM_VM_NAME"
    [ "$(wc -c < "$TMP/out")" -lt 3000 ] || fail "$(wc -c < "$TMP/out") bytes printed"
}

test_endless_output_stops() {
    . "$DEVVM"; stub_vm
    vm_ssh() { yes "$(printf 'W\t/home/x/r\t1')"; }
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "Cannot look into $DEVVM_VM_NAME"
}

test_a_stalled_vm_is_cut_off() {
    . "$DEVVM"; stub_vm
    UNPUSHED_TIMEOUT=1
    # as vm_ssh does: the prefix runs in front of ssh
    vm_ssh() { ${SSH_PREFIX:-} bash -c 'printf "W\t/home/x/r\t1\n"; sleep 20'; }
    local t=$SECONDS
    assert_fails cmd_reset
    [ $((SECONDS - t)) -lt 10 ] || fail "took $((SECONDS - t)) s"
    assert_contains "$(cat "$TMP/out")" "Cannot look into $DEVVM_VM_NAME"
    ! reverted || fail "reverted"
}

test_vm_ssh_runs_the_prefix_before_ssh() {
    . "$DEVVM"
    # ssh -G, the probe of vm_ssh, gets a configuration that forwards nothing
    as_user() { case " $* " in *" -G "*) printf 'forwardagent no\nforwardx11 no\npermitlocalcommand no\n' ;; *) echo "$*" ;; esac; }
    require_ip() { echo 192.0.2.1; }
    KNOWN_HOSTS=$TMP/kh; touch "$KNOWN_HOSTS"
    assert_contains "$(SSH_PREFIX='timeout 5' vm_ssh true)" "timeout 5 ssh "
}

test_a_long_line_is_cut_and_spaces_are_squeezed() {
    . "$DEVVM"; stub_vm
    long=$(head -c 500 /dev/zero | tr '\0' b)
    vm_ssh() { printf 'W\t/home/x/%s\t2\nW\t/home/x/a%60sReverted\t1\nEND\n' "$long" ""; }
    assert_fails cmd_reset
    while IFS= read -r l; do [ ${#l} -le 205 ] || fail "line of ${#l} characters"; done < "$TMP/out"
    assert_not_contains "$(cat "$TMP/out")" "   "
}

test_at_most_20_lines() {
    . "$DEVVM"; stub_vm
    vm_ssh() { for i in $(seq 25); do printf 'W\t/home/x/r%s\t1\n' "$i"; done; echo END; }
    assert_fails cmd_reset
    assert_contains "$(cat "$TMP/out")" "/home/x/r20: 1 changed file"
    assert_not_contains "$(cat "$TMP/out")" "/home/x/r21"
    assert_contains "$(cat "$TMP/out")" "5 more lines not shown"
}

run_tests
