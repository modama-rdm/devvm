#!/bin/bash
# add-work: a further work repository in an agent machine made with create --from, and
# setup-dev's call of the enrolment with one --checkout/--upstream pair per repository
# (Werkstatt's change w2-several-repositories, D4 and D5; uellue-bot/devvm#7). The VM is a
# local shell: what devvm sends with vm_ssh runs there, with HOME as the VM user's.
# shellcheck disable=SC1090,SC2016,SC2030,SC2031,SC2034,SC2088,SC2317  # SC2317: stubs, called indirectly; SC2088: ~ is text devvm prints
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

VM=w2vm
UPSTREAM=https://github.com/me/project

# A VM made with create --agent --from, its definition stored, its checkout cloned
stored_vm() {   # [KIND]
    local d=$TMP/pool/$VM.definition
    mkdir -p "$d/.devvm"
    printf '%s\n' "# test" "remote=$UPSTREAM" "commit=0123456789012345678901234567890123456789" \
        "work=$UPSTREAM" "branch=" "repo=project" "agent=$([ "${1:-}" = ordinary ] && echo 0 || echo 1)" \
        "date=2026-12-04" "cloned=yes" > "$d/source"
    MARK='<agent-machine/>'
    [ "${1:-}" != ordinary ] || MARK=''
    export MARK
}
source_file() { cat "$TMP/pool/$VM.definition/source"; }

# A local repository that stands in for a remote: git clone in the "VM" reads it
make_remote() {   # NAME: prints its path
    local r=$TMP/remotes/$1
    git_q init -q -b main "$r"
    git_q -C "$r" commit -q --allow-empty -m "first of $1"
    git_q -C "$r" branch topic
    echo "$r"
}

load() {
    . "$DEVVM" -n $VM
    virsh() {
        [ "$1" != -c ] || shift 2
        case $1 in
            list) echo "$VM" ;;
            metadata) if [ -n "$MARK" ]; then echo "$MARK"; else echo "error: metadata not found: Requested metadata element is not present" >&2; return 1; fi ;;
            dominfo) printf 'CPU(s):         2\nMax memory:     2097152 KiB\n' ;;
        esac
    }
    require_vm() { :; }
    mkdir -p "$TMP/vmhome"
    vm_ssh() {
        local opts=()
        while [ "${1:-}" = -o ]; do opts+=("$1" "$2"); shift 2; done
        printf '%s\n' "$*" >> "$TMP/vm-commands"
        (cd "$TMP/vmhome" && HOME=$TMP/vmhome bash -c "$*")
    }
    vm_state() { echo running; }
    vm_ip() { echo 192.0.2.2; }   # an address for examples (RFC 5737), not a private one
    vm_workspace() { :; }
    list_snapshots() { :; }
    missing_shares() { :; }
}

# add-work as the script runs it, errexit on; output in $TMP/out, status in RC
add_work() {
    RC=0
    set +e
    (set -e; cmd_add_work "$@") > "$TMP/out" 2>&1 < /dev/null
    RC=$?
    set -e
}

test_add_work_clones_and_records_the_repository() {
    stored_vm
    lib=$(make_remote lib)
    load
    add_work "$lib"
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    [ -d "$TMP/vmhome/lib/.git" ] || fail "no checkout ~/lib: $(cat "$TMP/out")"
    assert_contains "$(source_file)" "added=$lib - yes"
    assert_contains "$(cat "$TMP/out")" "~/lib"
    assert_contains "$(cat "$TMP/out")" "setup-dev"
}

# Werkstatt's uellue-bot/werkstatt#46: werkstatt create runs setup-dev itself right after
test_add_work_without_the_next_hint() {
    stored_vm
    lib=$(make_remote lib)
    load
    DEVVM_NEXT_HINTS=0
    add_work "$lib"
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Cloned ~/lib"
    assert_not_contains "$(cat "$TMP/out")" "Next:"
}

test_add_work_takes_a_branch() {
    stored_vm
    lib=$(make_remote lib)
    load
    add_work "$lib" --branch topic
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    assert_eq "$(git -C "$TMP/vmhome/lib" rev-parse --abbrev-ref HEAD)" topic
    assert_contains "$(source_file)" "added=$lib topic yes"
}

test_status_lists_every_checkout_after_the_primary() {
    stored_vm
    lib=$(make_remote lib)
    crawler=$(make_remote crawler)
    load
    add_work "$lib"
    add_work "$crawler" --branch topic
    out=$(cmd_status)
    assert_contains "$out" "Workspace:  ~/project, cloned in the VM from $UPSTREAM
Added:      ~/lib, cloned in the VM from $lib
Added:      ~/crawler, cloned in the VM from $crawler, branch topic"
}

test_a_name_the_machine_holds_is_refused() {
    stored_vm
    lib=$(make_remote lib)
    other=$(make_remote other)
    mkdir -p "$TMP/remotes/x"
    git_q clone -q --bare "$other" "$TMP/remotes/x/project.git"
    git_q clone -q --bare "$lib" "$TMP/remotes/x/LIB"
    load
    add_work "$TMP/remotes/x/project.git"
    [ "$RC" != 0 ] || fail "the primary's name was taken: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "~/project"
    add_work "$lib"
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    add_work "$TMP/remotes/x/LIB"
    [ "$RC" != 0 ] || fail "a second lib was taken: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "~/lib"
    add_work "$lib"
    [ "$RC" != 0 ] || fail "the same repository was cloned twice: $(cat "$TMP/out")"
    assert_eq "$(grep -c '^added=' "$TMP/pool/$VM.definition/source")" 1
}

test_a_remote_of_another_form_is_refused_before_anything_runs() {
    stored_vm
    load
    for r in 'ext::sh -c touch% x' 'file:///etc' "-u" "https://github.com/me/x;touch x" "relative/path"; do
        add_work "$r"
        [ "$RC" != 0 ] || fail "taken: $r"
    done
    [ ! -e "$TMP/vm-commands" ] || fail "something ran in the VM: $(cat "$TMP/vm-commands")"
    if [ -e "$TMP/vmhome/x" ] || [ -e x ]; then fail "a file x was made"; fi
    add_work "$(make_remote lib)" --branch '-x'
    [ "$RC" != 0 ] || fail "a branch starting with - was taken"
}

test_add_work_only_on_an_agent_machine_from_a_remote() {
    stored_vm ordinary
    load
    add_work "$(make_remote lib)"
    [ "$RC" != 0 ] || fail "add-work on an ordinary VM: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "agent machine"
    [ ! -d "$TMP/vmhome/lib" ] || fail "cloned"
}

test_a_failed_clone_is_recorded_and_can_be_tried_again() {
    stored_vm
    load
    add_work "$TMP/remotes/lib"
    [ "$RC" != 0 ] || fail "a clone of nothing passed: $(cat "$TMP/out")"
    assert_contains "$(source_file)" "added=$TMP/remotes/lib - no"
    out=$(cmd_status)
    assert_contains "$out" "Added:      ~/lib, not cloned: add-work could not clone $TMP/remotes/lib"
    make_remote lib > /dev/null
    add_work "$TMP/remotes/lib"
    assert_eq "$RC" 0 "the second add-work: $(cat "$TMP/out")"
    assert_contains "$(source_file)" "added=$TMP/remotes/lib - yes"
    assert_not_contains "$(source_file)" "added=$TMP/remotes/lib - no"
}

# Mutants that survived the review of w2: a stored line is checked again; a clone that worked
# is not tried again
test_a_stored_line_out_of_form_stops() {
    stored_vm
    load
    for line in 'added=ext::sh%20-c%20x - yes' 'added=/tmp/lib - maybe' 'added=/tmp/lib -x yes'; do
        stored_vm
        echo "$line" >> "$TMP/pool/$VM.definition/source"
        if out=$(cmd_status 2>&1); then fail "status took: $line"; fi
        assert_contains "$out" "not in its form"
        add_work "$(make_remote "r$RANDOM")"
        [ "$RC" != 0 ] || fail "add-work took: $line"
        assert_contains "$(cat "$TMP/out")" "not in its form"
    done
    [ ! -e "$TMP/vm-commands" ] || fail "something ran in the VM: $(cat "$TMP/vm-commands")"
}

test_a_clone_that_worked_is_not_tried_again() {
    stored_vm
    lib=$(make_remote lib)
    load
    add_work "$lib"
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    : > "$TMP/vm-commands"
    add_work "$lib"
    [ "$RC" != 0 ] || fail "the same repository was taken again"
    assert_contains "$(cat "$TMP/out")" "already has a checkout ~/lib"
    assert_eq "$(cat "$TMP/vm-commands")" "" "commands in the VM"
    assert_contains "$(source_file)" "added=$lib - yes"
}

# Review of w2, finding 4: a retried clone keeps its place, so that Werkstatt's rules_<n> still match
test_a_retried_clone_keeps_its_place() {
    stored_vm
    load
    add_work "$TMP/remotes/lib"
    [ "$RC" != 0 ] || fail "a clone of nothing passed"
    crawler=$(make_remote crawler)
    add_work "$crawler"
    assert_eq "$RC" 0 "add-work: $(cat "$TMP/out")"
    make_remote lib > /dev/null
    add_work "$TMP/remotes/lib"
    assert_eq "$RC" 0 "the second add-work: $(cat "$TMP/out")"
    assert_eq "$(sed -n 's/^added=//p' "$TMP/pool/$VM.definition/source")" "$TMP/remotes/lib - yes
$crawler - yes"
}

# D5: setup-dev's call gets one pair per repository, the definition's first
test_setup_dev_passes_a_pair_per_repository() {
    stored_vm
    lib=$(make_remote lib)
    crawler=$(make_remote crawler)
    load
    add_work "$lib"
    add_work "$crawler"
    # The stand-in enrolment records its arguments
    w=$TMP/enrol
    git_q init -q -b main "$w"
    mkdir "$w/bin"
    printf '#!/bin/bash\nprintf "arg=[%%s]\\n" "$@" > "$HOME/enrol-record"\n' > "$w/bin/enrol"
    chmod +x "$w/bin/enrol"
    git_q -C "$w" add -A
    git_q -C "$w" commit -q -m one
    commit=$(git -C "$w" rev-parse HEAD)
    ENROL_DIR=$TMP/vm/enrolment
    sudo() { "$@"; }
    chown() { :; }
    export -f sudo chown
    RC=0
    set +e
    (set -e; cmd_setup_dev --enrol-remote "$w" --enrol-commit "$commit" --enrol-script bin/enrol) > "$TMP/out" 2>&1 < /dev/null
    RC=$?
    set -e
    assert_eq "$RC" 0 "setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/vmhome/enrol-record")" "arg=[--checkout]
arg=[$TMP/vmhome/project]
arg=[--upstream]
arg=[$UPSTREAM]
arg=[--checkout]
arg=[$TMP/vmhome/lib]
arg=[--upstream]
arg=[$lib]
arg=[--checkout]
arg=[$TMP/vmhome/crawler]
arg=[--upstream]
arg=[$crawler]"
}

run_tests
