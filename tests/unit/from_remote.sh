#!/bin/bash
# create --from: a VM from a Git remote, with the question whether its .devvm/ is trusted.
# The remotes are local bare repositories; libvirt and the VM are stubs, and the VM is
# started by a stub of the step that runs devvm again for the stored definition. A
# terminal is played with script(1) from util-linux.
# shellcheck disable=SC1090,SC2016,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

command -v script > /dev/null || { echo "  script (util-linux) is missing" >&2; exit 1; }

VM=d3vm
# The VM clones its work repository itself, so a path of this workstation cannot be one
WORK=https://example.invalid/o/work

# A remote $TMP/NAME.git whose .devvm/ prints d3-marker when sourced, from a working
# repository $TMP/NAME
make_remote() {   # NAME
    local w=$TMP/$1
    git_q init -q -b main "$w"
    mkdir "$w/.devvm"
    printf 'echo d3-marker\nproject_cmd_hello() { echo hello; }\n' > "$w/.devvm/commands.sh"
    printf 'echo d3-marker\nDEVVM_RAM_MB=2048\n' > "$w/.devvm/config.env"
    git_q -C "$w" add -A
    git_q -C "$w" commit -q -m one
    git_q clone -q --bare "$w" "$TMP/$1.git"
}

# A new commit on the remote NAME: FILE of .devvm/ gets LINE appended, or nothing
# changes in .devvm/ without FILE
remote_commit() {   # NAME MESSAGE [FILE LINE]
    local w=$TMP/$1
    if [ -n "${3:-}" ]; then
        echo "$4" >> "$w/.devvm/$3"
    else
        echo "$RANDOM" >> "$w/README"
    fi
    git_q -C "$w" add -A
    git_q -C "$w" commit -q -m "$2"
    git_q -C "$w" push -q "$TMP/$1.git" main
}

# devvm, sourced for VM d3vm, with libvirt stubbed: no VM exists; the step that makes the
# VM from the stored definition is logged to $TMP/calls instead of run
stub_from() {
    : > "$TMP/calls"
    virsh() {
        [ "$1" != -c ] || shift 2   # the libvirt that devvm names
        echo "virsh $*" >> "$TMP/calls"
        case "$1" in
            dominfo) return 1 ;;
            list) echo other; [ ! -e "$TMP/vm-made" ] || echo "$VM" ;;
        esac
    }
    virt-install() { echo "virt-install $*" >> "$TMP/calls"; }
    create_vm_from_definition() { echo "child $DEVVM_VM_NAME" >> "$TMP/calls"; : > "$TMP/vm-made"; }
}

# create with ARGS... without a terminal; must fail, output in $TMP/out
create_fails() {
    local rc
    set +e
    (set -e; cmd_create "$@" < /dev/null) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected create to fail (output: $(cat "$TMP/out"))"
}

# create with ARGS... in a pseudo-terminal, ANSWER typed at the question; output in
# $TMP/out, the exit status in $TMP/rc
in_terminal() {   # ANSWER ARGS...
    local answer=$1
    shift
    cat > "$TMP/drive.sh" <<EOF
set -e
TMP=$(printf %q "$TMP")
. $(printf %q "$DEVVM") -n $VM
$(declare -f stub_from)
stub_from
${EXTRA_STUBS:-}
cmd_create $(printf '%q ' "$@")
EOF
    set +e
    printf '%s\n' "$answer" | script -qec "bash $(printf %q "$TMP/drive.sh"); echo \"rc=\$?\" > $(printf %q "$TMP/rc")" /dev/null > "$TMP/out" 2>&1
    set -e
    [ -f "$TMP/rc" ] || fail "no exit status from the terminal run: $(cat "$TMP/out")"
}
rc_is() { assert_eq "$(cat "$TMP/rc")" "rc=$1" "exit status"; }

trusted_file() { echo "$HOME/.config/devvm/trusted-definitions"; }
definition() { echo "$TMP/pool/$VM.definition"; }

test_first_use_asks_and_yes_stores_the_definition() {
    make_remote r
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    out=$(cat "$TMP/out")
    assert_contains "$out" "Remote:     $TMP/r.git"
    assert_contains "$out" "Commit:     $(git -C "$TMP/r.git" rev-parse main)"
    assert_contains "$out" "commands.sh"
    assert_contains "$out" "config.env"
    assert_contains "$out" "Trust this definition and run it on this workstation? [y/N]"
    assert_not_contains "$out" d3-marker
    assert_contains "$(cat "$TMP/calls")" "child $VM"
    cmp "$(definition)/.devvm/commands.sh" "$TMP/r/.devvm/commands.sh" || fail "stored commands.sh differs"
    grep -q "^remote=$TMP/r.git$" "$(definition)/source" || fail "no remote in $(cat "$(definition)/source")"
    grep -q "	read$" "$(trusted_file)" || fail "answer not remembered: $(cat "$(trusted_file)")"
}

test_no_makes_nothing() {
    make_remote r
    for answer in n "" yes Y; do
        in_terminal "$answer" --from "$TMP/r.git" --work $WORK
        rc_is 1
        out=$(cat "$TMP/out")
        assert_not_contains "$out" d3-marker
        assert_contains "$out" "Trust this definition"
        assert_not_contains "$(cat "$TMP/calls")" child
        assert_not_contains "$(cat "$TMP/calls")" virt-install
        [ ! -e "$(definition)" ] || fail "a definition was stored after: $answer"
        if [ -s "$(trusted_file)" ] && grep -qv '^#' "$(trusted_file)"; then
            fail "an answer was remembered after: $answer"
        fi
    done
    # Nothing but the fetched objects: no folder of a definition in the pool
    assert_eq "$(cd "$TMP/pool" && echo *)" definitions.git "pool after no"
}

test_no_terminal_stops_and_names_both_ways() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    create_fails --from "$TMP/r.git" --work $WORK
    out=$(cat "$TMP/out")
    assert_not_contains "$out" d3-marker
    assert_contains "$out" "no terminal"
    assert_contains "$out" "in a terminal"
    assert_contains "$out" "--trust-unread-definition"
    assert_not_contains "$(cat "$TMP/calls")" child
    [ ! -e "$(definition)" ] || fail "definition stored without a terminal"
}

test_y_does_not_answer_the_question() {
    make_remote r
    in_terminal y -y --from "$TMP/r.git" --work $WORK
    rc_is 1
    assert_not_contains "$(cat "$TMP/out")" d3-marker
    assert_not_contains "$(cat "$TMP/out")" "[y/N]"
    assert_contains "$(cat "$TMP/out")" "--trust-unread-definition"
    assert_not_contains "$(cat "$TMP/calls")" child
    # First user: at a terminal, say to leave out -y, not to use a terminal
    assert_contains "$(cat "$TMP/out")" "run it without -y"
    assert_not_contains "$(cat "$TMP/out")" "in a terminal"
    # Content already trusted: no question, with -y and without a terminal
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    . "$DEVVM" -n $VM; stub_from
    cmd_create -y --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "create -y failed: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/out")" "[y/N]"
    assert_contains "$(cat "$TMP/calls")" "child $VM"
}

test_trust_unread_definition() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 ||
        fail "create failed: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/out")" d3-marker
    assert_contains "$(cat "$TMP/calls")" "child $VM"
    grep -q "	unread$" "$(trusted_file)" || fail "not marked unread: $(cat "$(trusted_file)")"
}

test_same_definition_at_a_later_commit_asks_nothing() {
    make_remote r
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    remote_commit r "later"
    . "$DEVVM" -n $VM; stub_from
    cmd_create --from "$TMP/r.git/" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "asked again: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Remote:     $TMP/r.git"
    assert_contains "$(cat "$TMP/calls")" "child $VM"
}

test_changed_definition_shows_the_difference_and_asks() {
    make_remote r
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    remote_commit r "changed" commands.sh $'echo new-line-\e[31mred'
    in_terminal n --from "$TMP/r.git" --work $WORK
    rc_is 1
    out=$(cat "$TMP/out")
    assert_contains "$out" "+echo new-line-?[31mred"
    assert_not_contains "$out" $'\e[31m'
    assert_contains "$out" "Trust this definition"
    # The same content from another remote asks again
    git_q clone -q --bare "$TMP/r" "$TMP/other.git"
    in_terminal n --from "$TMP/other.git" --work $WORK
    rc_is 1
    assert_contains "$(cat "$TMP/out")" "Trust this definition"
}

# Review F2: a difference cut at its byte limit said nothing, and the hostile line behind
# it was neither shown nor named
test_a_cut_difference_says_so_above_the_question() {
    make_remote r
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    { for i in $(seq 1 280); do printf '# %0950d\n' "$i"; done; echo 'echo HIDDEN-BY-THE-CUT'; } >> "$TMP/r/.devvm/config.env"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m long
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    in_terminal n --from "$TMP/r.git" --work $WORK
    rc_is 1
    out=$(tr -d '\r' < "$TMP/out")
    assert_not_contains "$out" HIDDEN-BY-THE-CUT
    above=$(grep -B 3 'Trust this definition' <<< "$out")
    assert_contains "$above" "not shown"
    assert_contains "$above" "diff --text"
    # Cut by lines: also said above the question
    rm -rf "$(definition)"
    in_terminal y --trust-unread-definition --from "$TMP/r.git" --work $WORK
    rm -rf "$(definition)"
    for i in $(seq 1 400); do echo "# short $i"; done >> "$TMP/r/.devvm/config.env"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m many
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    in_terminal n --from "$TMP/r.git" --work $WORK
    above=$(tr -d '\r' < "$TMP/out" | grep -B 3 'Trust this definition')
    assert_contains "$above" "not shown"
}

# Review of 2026-12-02, finding V1: the content written must be the trusted tree, not an
# archive of the commit, which would fill $Format:%b$ with the commit's message
test_a_commit_message_does_not_become_code() {
    make_remote r
    echo '# stamp: $Format:%b$' >> "$TMP/r/.devvm/commands.sh"
    echo '.devvm/commands.sh export-subst' > "$TMP/r/.gitattributes"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m stamp
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    remote_commit r $'harmless\n\necho INJECTED-ON-WORKSTATION'
    # The attack works on an archive of the commit
    git -C "$TMP/r.git" archive main .devvm | tar -xO .devvm/commands.sh | grep -q INJECTED ||
        fail "the test's attack does not work on git archive"
    . "$DEVVM" -n $VM; stub_from
    cmd_create --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "asked: $(cat "$TMP/out")"
    grep -qxF '# stamp: $Format:%b$' "$(definition)/.devvm/commands.sh" || fail "stamp changed: $(cat "$(definition)/.devvm/commands.sh")"
    assert_not_contains "$(cat "$(definition)/.devvm/commands.sh")" INJECTED
    assert_not_contains "$(cat "$TMP/out")" INJECTED
}

test_a_link_in_the_definition_stops_before_the_question() {
    make_remote r
    rm "$TMP/r/.devvm/commands.sh"
    ln -s "$HOME/.bashrc" "$TMP/r/.devvm/commands.sh"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m link
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 1
    assert_contains "$(cat "$TMP/out")" "commands.sh"
    assert_contains "$(cat "$TMP/out")" "link"
    assert_not_contains "$(cat "$TMP/out")" "[y/N]"
    [ ! -e "$(definition)" ] || fail "definition stored"
    assert_not_contains "$(cat "$TMP/calls")" child
}

# Review F3: git diff shows a file with a NUL byte as "Binary files differ", which hid
# the line behind it from the question
test_a_nul_byte_or_invalid_utf8_stops_before_the_question() {
    make_remote r
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 0
    rm -rf "$(definition)"
    printf 'echo first\n\0\necho SOURCED-AFTER-NUL\n' >> "$TMP/r/.devvm/config.env"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m nul
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 1
    assert_contains "$(cat "$TMP/out")" "config.env"
    assert_contains "$(cat "$TMP/out")" "NUL"
    assert_not_contains "$(cat "$TMP/out")" "[y/N]"
    [ ! -e "$(definition)" ] || fail "definition stored"
    git_q -C "$TMP/r" reset -q --hard HEAD~1
    printf 'echo \377\376\n' >> "$TMP/r/.devvm/commands.sh"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m latin
    git_q -C "$TMP/r" push -q -f "$TMP/r.git" main
    in_terminal y --from "$TMP/r.git" --work $WORK
    rc_is 1
    assert_contains "$(cat "$TMP/out")" "commands.sh"
    assert_contains "$(cat "$TMP/out")" "UTF-8"
    [ ! -e "$(definition)" ] || fail "definition stored"
}

test_a_folder_definition_link_stops() {
    git_q init -q -b main "$TMP/r"
    ln -s /etc "$TMP/r/.devvm"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m link
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    . "$DEVVM" -n $VM; stub_from
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" ".devvm"
    [ ! -e "$(definition)" ] || fail "definition stored"
}

test_written_files_are_checked_against_the_tree() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    # A blob that comes out different from its id stops create and leaves nothing
    defs_blob() { echo tampered; }
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" "does not match"
    [ ! -e "$(definition)" ] || fail "definition stored"
    assert_not_contains "$(cat "$TMP/calls")" child
    assert_eq "$(cd "$TMP/pool" && echo .definition-*)" '.definition-*' "temporary folder left"
}

test_a_vm_that_was_not_made_leaves_no_definition() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    create_vm_from_definition() { return 3; }
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    [ ! -e "$(definition)" ] || fail "definition left without a VM"
    # When libvirt cannot say whether the VM exists, the definition stays
    virsh() { [ "$1" != -c ] || shift 2; case "$1" in dominfo|list) return 1 ;; esac; }
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    [ -e "$(definition)" ] || fail "definition removed although libvirt could not say"
}

# A folder for the definition that cannot be made stops create by its own check, also
# without errexit: no VM is made without its definition, and nothing is written at /
# (the empty name of the folder). A commit without .devvm/: no check of written files
# would stop create later.
test_a_definition_that_cannot_be_stored_makes_no_vm() {
    git_q init -q -b main "$TMP/r"
    git_q -C "$TMP/r" commit -q --allow-empty -m empty
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    . "$DEVVM" -n $VM; stub_from
    mktemp() { case "$*" in *.definition-*) echo "mktemp: stub" >&2; return 1 ;; esac; command mktemp "$@"; }
    assert_fails cmd_create --from "$TMP/r.git" --work $WORK < /dev/null
    assert_contains "$(cat "$TMP/out")" "mktemp: stub"
    assert_not_contains "$(cat "$TMP/out")" "/.devvm"
    assert_not_contains "$(cat "$TMP/calls")" child
    [ ! -e "$(definition)" ] || fail "definition stored"
}

test_executable_bit_comes_from_the_mode() {
    make_remote r
    chmod +x "$TMP/r/.devvm/commands.sh"
    mkdir "$TMP/r/.devvm/sub"
    echo hi > "$TMP/r/.devvm/sub/file"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m modes
    git_q -C "$TMP/r" push -q "$TMP/r.git" main
    . "$DEVVM" -n $VM; stub_from
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    [ -x "$(definition)/.devvm/commands.sh" ] || fail "commands.sh not executable"
    [ ! -x "$(definition)/.devvm/config.env" ] || fail "config.env executable"
    assert_eq "$(cat "$(definition)/.devvm/sub/file")" hi "file in a folder"
}

test_a_commit_without_devvm_asks_nothing_and_stores_an_empty_definition() {
    git_q init -q -b main "$TMP/r"
    git_q -C "$TMP/r" commit -q --allow-empty -m empty
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    . "$DEVVM" -n $VM; stub_from
    cmd_create --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "no .devvm/"
    [ -d "$(definition)/.devvm" ] || fail "no empty definition"
    grep -q "^commit=$(git -C "$TMP/r.git" rev-parse main)$" "$(definition)/source" || fail "no commit stored"
    assert_contains "$(cat "$TMP/calls")" "child $VM"
}

# Review F4: two creates at once, one failed on definitions.git/shallow.lock. The fetch
# and the writes to the shared repository run under a lock of the pool.
test_the_fetch_holds_the_lock_of_the_definitions_repository() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    eval "orig_$(declare -f defs_net)"
    defs_net() {
        case " $* " in
            *" fetch "*) if flock -n "$TMP/pool/definitions.git/devvm.lock" true; then echo "fetch-unlocked" >> "$TMP/calls"; fi ;;
        esac
        orig_defs_net "$@"
    }
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/calls")" fetch-unlocked
}

# Second review: touch followed a link at the lock's path
test_a_link_at_the_lock_path_is_refused() {
    make_remote r
    mkdir -p "$TMP/pool/definitions.git"
    ln -s "$TMP/elsewhere" "$TMP/pool/definitions.git/devvm.lock"
    . "$DEVVM" -n $VM; stub_from
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" "devvm.lock"
    [ ! -e "$TMP/elsewhere" ] || fail "touch followed the link"
}

test_commit_option_and_default_branch() {
    make_remote r
    first=$(git -C "$TMP/r.git" rev-parse main)
    remote_commit r second commands.sh 'echo second'
    git_q -C "$TMP/r.git" branch other "$first"
    . "$DEVVM" -n $VM; stub_from
    cmd_create --trust-unread-definition --commit other --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 ||
        fail "$(cat "$TMP/out")"
    grep -q "^commit=$first$" "$(definition)/source" || fail "not the commit of branch other"
    # First user: the output says where the commit came from; --branch does not choose it
    assert_contains "$(cat "$TMP/out")" "Commit:     $first (other, given with --commit)"
    rm -rf "$(definition)"
    cmd_create --trust-unread-definition --branch topic --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 ||
        fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "(the head of main, the remote's default branch; --branch names the work branch only)"
    rm -rf "$(definition)"
    git -C "$TMP/r.git" symbolic-ref HEAD refs/heads/other
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK < /dev/null > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    grep -q "^commit=$first$" "$(definition)/source" || fail "not the commit of the default branch"
}

test_values_from_outside_that_begin_with_a_dash_are_refused() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    create_fails --trust-unread-definition --commit --upload-pack=touch --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" "--commit"
    # A default branch whose name the remote chooses
    git -C "$TMP/r.git" symbolic-ref HEAD refs/heads/-x
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" "default branch"
    [ ! -e "$(definition)" ] || fail "definition stored"
}

test_remotes_of_other_forms_are_refused_before_git() {
    . "$DEVVM" -n $VM; stub_from
    mkdir -p "$TMP/bin"
    printf '#!/bin/sh\necho "$*" >> %q\nexec /usr/bin/git "$@"\n' "$TMP/git.log" > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    PATH=$TMP/bin:$PATH
    for r in 'ext::sh -c touch% /tmp/x' -oProxyCommand=x 'relative/path' 'file:///tmp/x' \
             'https://-x/a' 'ssh://-oProxyCommand=x/a' 'git@-x:a' 'https://user:token@github.com/a/b'; do
        create_fails --trust-unread-definition --from "$r"
        assert_contains "$(cat "$TMP/out")" "--from"
        create_fails --trust-unread-definition --from /tmp/x --work "$r"
        assert_contains "$(cat "$TMP/out")" "--work"
    done
    [ ! -e "$TMP/git.log" ] || fail "git was called: $(cat "$TMP/git.log")"
}

test_work_remote_and_branch_never_reach_git_here() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    mkdir -p "$TMP/bin"
    printf '#!/bin/sh\necho "$*" >> %q\nexec /usr/bin/git "$@"\n' "$TMP/git.log" > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    PATH=$TMP/bin:$PATH
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK --work https://example.invalid/workowner/workrepo \
        --branch workbranch < /dev/null > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    [ -s "$TMP/git.log" ] || fail "the wrapper saw no git call"
    assert_not_contains "$(cat "$TMP/git.log")" workowner
    assert_not_contains "$(cat "$TMP/git.log")" workbranch
    grep -q '^work=https://example.invalid/workowner/workrepo$' "$(definition)/source" || fail "work not stored"
    grep -q '^branch=workbranch$' "$(definition)/source" || fail "branch not stored"
    grep -q '^repo=workrepo$' "$(definition)/source" || fail "repository name not stored"
}

# First user: a path of the workstation as the work repository cannot be cloned by the VM
test_a_path_as_work_repository_is_refused_before_anything_is_made() {
    make_remote r
    . "$DEVVM" -n $VM; stub_from
    create_fails --trust-unread-definition --from "$TMP/r.git"
    assert_contains "$(cat "$TMP/out")" "--work"
    assert_contains "$(cat "$TMP/out")" "the VM cannot reach"
    assert_not_contains "$(cat "$TMP/out")" Fetching
    create_fails --trust-unread-definition --from "$TMP/r.git" --work "$TMP/r.git"
    assert_contains "$(cat "$TMP/out")" "the VM cannot reach"
    assert_not_contains "$(cat "$TMP/calls")" child
    [ ! -e "$(definition)" ] || fail "definition stored"
}

test_n_is_required() {
    make_remote r
    . "$DEVVM"; stub_from
    create_fails --trust-unread-definition --from "$TMP/r.git" --work $WORK
    assert_contains "$(cat "$TMP/out")" "-n VM"
}

test_no_wait_is_refused() {
    . "$DEVVM" -n $VM; stub_from
    create_fails --no-wait --from /tmp/x
    assert_contains "$(cat "$TMP/out")" "--no-wait"
}

test_owner_of_the_address() {
    . "$DEVVM" -n $VM
    DEVVM_AGENT_ACCOUNT=uellue-bot
    out=$(remote_owner git@github.com:werkstatt-sandbox/sandbox)
    assert_contains "$out" "Owner:      werkstatt-sandbox"
    assert_not_contains "$out" agent
    for r in https://github.com/uellue-bot/sandbox ssh://git@github.com/Uellue-Bot/sandbox.git \
             git@github.com:uellue-bot/sandbox; do
        out=$(remote_owner "$r")
        assert_contains "$out" "agent account"
        assert_contains "$out" "written by agents"
        assert_contains "$out" "from upstream"
    done
    out=$(remote_owner https://gitlab.example.org/uellue-bot/sandbox)
    assert_contains "$out" "uellue-bot on gitlab.example.org, as far as the address shows"
    assert_not_contains "$out" "agent account"
    out=$(remote_owner /srv/git/sandbox.git)
    assert_contains "$out" "a folder of this workstation"
    DEVVM_AGENT_ACCOUNT=
    out=$(remote_owner https://github.com/uellue-bot/sandbox)
    assert_contains "$out" "Owner:      uellue-bot"
    assert_not_contains "$out" agent
}

# GitHub resolves . and .. in a path: the first part of such an address need not be the
# owner, so devvm cannot tell, and names no owner
test_owner_of_an_address_with_a_dot_part_cannot_be_told() {
    . "$DEVVM" -n $VM
    DEVVM_AGENT_ACCOUNT=uellue-bot
    local r
    for r in https://github.com/x/../uellue-bot/sandbox https://github.com/./uellue-bot/sandbox \
             ssh://git@github.com/x/../uellue-bot/sandbox git@github.com:x/../uellue-bot/sandbox \
             https://github.com/uellue-bot/../x/sandbox https://github.com/uellue-bot/sandbox/.. \
             https://gitlab.example.org/x/../uellue-bot/sandbox; do
        out=$(remote_owner "$r")
        assert_contains "$out" "Owner:      cannot tell"
        assert_not_contains "$out" "Owner:      x"
        assert_not_contains "$out" "Owner:      uellue-bot"
        assert_not_contains "$out" "agent account"
    done
}

# The question for the bot's fork, with the fetch from a GitHub address played by a
# local remote
test_question_for_the_agent_accounts_fork() {
    make_remote r
    echo "DEVVM_AGENT_ACCOUNT=uellue-bot" >> "$HOME/.config/devvm/site.env"
    EXTRA_STUBS="eval \"orig_\$(declare -f defs_net)\"
defs_net() { local a=(); for x in \"\$@\"; do [ \"\$x\" = https://github.com/uellue-bot/sandbox ] && x=$TMP/r.git; a+=(\"\$x\"); done; orig_defs_net \"\${a[@]}\"; }"
    in_terminal y --from https://github.com/uellue-bot/sandbox
    rc_is 0
    out=$(cat "$TMP/out")
    assert_contains "$out" "Remote:     https://github.com/uellue-bot/sandbox"
    assert_contains "$out" "Owner:      uellue-bot"
    assert_contains "$out" "agent account"
    assert_contains "$(cat "$TMP/calls")" "child $VM"
    # Trusted now: no question, but the owner and the warning are still said
    rm -rf "$(definition)"
    in_terminal n --from https://github.com/uellue-bot/sandbox
    rc_is 0
    assert_contains "$(cat "$TMP/out")" "agent account"
    assert_not_contains "$(cat "$TMP/out")" "[y/N]"
}

test_agent_account_from_site_env_only() {
    export DEVVM_AGENT_ACCOUNT=from-env
    mkdir .devvm
    echo "DEVVM_AGENT_ACCOUNT=from-project" > .devvm/config.env
    . "$DEVVM" -n $VM
    assert_eq "${DEVVM_AGENT_ACCOUNT:-}" "" "without the line in site.env"
    echo "DEVVM_AGENT_ACCOUNT=from-site" >> "$HOME/.config/devvm/site.env"
    . "$DEVVM" -n $VM
    assert_eq "$DEVVM_AGENT_ACCOUNT" from-site "with the line in site.env"
}

# Review F1: devvm's own helper variable, re-applied from the environment or set by a
# project's file, stood in for the site's line
test_agent_account_not_from_a_helper_variable() {
    out=$(export site_agent_account=from-env; . "$DEVVM" -n $VM; echo "[${DEVVM_AGENT_ACCOUNT:-}]")
    assert_eq "$out" "[]" "with site_agent_account in the environment"
    mkdir .devvm
    echo "site_agent_account=from-project" > .devvm/config.env
    out=$(. "$DEVVM" -n $VM; echo "[${DEVVM_AGENT_ACCOUNT:-}]")
    assert_eq "$out" "[]" "with site_agent_account in config.env"
    echo "DEVVM_AGENT_ACCOUNT=from-fake" > "$TMP/fake-site.env"
    echo "SITE_ENV=$TMP/fake-site.env" > .devvm/config.env
    out=$(. "$DEVVM" -n $VM 2>&1; echo "[${DEVVM_AGENT_ACCOUNT:-}]") || true
    assert_not_contains "$out" from-fake
}

# A stored definition for the VM: the VM made with --from
store_definition() {   # [with a .devvm/ that prints d3-marker]
    mkdir -p "$(definition)/.devvm"
    if [ -n "${1:-}" ]; then
        echo 'echo def-config' > "$(definition)/.devvm/config.env"
        echo 'echo def-commands' > "$(definition)/.devvm/commands.sh"
    fi
    printf '%s\n' "remote=https://example.invalid/o/defrepo" "commit=0123456789012345678901234567890123456789" \
        "tree=" "work=https://example.invalid/o/workrepo" "branch=topic" "repo=workrepo" "date=2026-12-03" \
        > "$(definition)/source"
}

# The current checkout has a .devvm/ that prints a marker
marked_checkout() {
    mkdir -p .devvm
    echo 'echo checkout-marker' > .devvm/config.env
    echo 'echo checkout-marker' > .devvm/commands.sh
}

test_later_commands_read_the_stored_definition_only() {
    marked_checkout
    store_definition with
    out=$(. "$DEVVM" -n $VM 2>&1)
    assert_not_contains "$out" checkout-marker
    assert_contains "$out" def-config
    assert_contains "$out" def-commands
}

# Bug 3 of the hallway test of 2026-12-12: DEVVM_POOL_DIR from the environment holds the
# definition; the machine named with -n is not taken for this checkout's
test_a_pool_from_the_environment_holds_the_definition() {
    marked_checkout
    store_definition with
    mv "$TMP/pool" "$TMP/envpool"
    mkdir "$TMP/pool"
    out=$(export DEVVM_POOL_DIR=$TMP/envpool; . "$DEVVM" -n $VM 2>&1; echo "def=$DEF_DIR")
    assert_not_contains "$out" checkout-marker
    assert_contains "$out" "def=$TMP/envpool/$VM.definition"
    RC=0
    DEVVM_POOL_DIR=$TMP/envpool bash "$DEVVM" -n $VM status > "$TMP/out" 2>&1 < /dev/null || RC=$?
    assert_not_contains "$(cat "$TMP/out")" "Address it by name"
}

test_later_commands_with_an_empty_definition_read_no_checkout() {
    marked_checkout
    store_definition
    out=$(. "$DEVVM" -n $VM 2>&1)
    assert_not_contains "$out" checkout-marker
    out=$(DEVVM_VM_NAME=$VM; export DEVVM_VM_NAME; . "$DEVVM" 2>&1)
    assert_not_contains "$out" checkout-marker
    out=$(. "$DEVVM" -n $VM; echo "share=$DEVVM_SHARE_WORKSPACE repo=$DEVVM_VM_REPO root=$REPO_ROOT")
    assert_contains "$out" "share=0 repo=workrepo root="
}

test_a_checkout_that_uses_the_vm_reads_only_the_definition() {
    store_definition
    echo $VM > "$(git rev-parse --absolute-git-dir)/devvm-vm"
    marked_checkout
    out=$(. "$DEVVM" 2>&1)
    assert_not_contains "$out" checkout-marker
}

test_the_branch_vm_made_from_a_remote_is_not_addressed_by_the_checkout() {
    id -nG | tr ' ' '\n' | grep -qx libvirt || skip "not in the libvirt group"
    command -v setfacl > /dev/null || skip "no setfacl (package acl), a prerequisite of devvm"
    store_definition
    echo "DEVVM_VM_NAME=$VM" > "$TMP/dot-config"
    mkdir .devvm
    cp "$TMP/dot-config" .devvm/config.env
    echo 'echo checkout-commands' > .devvm/commands.sh
    out=$(. "$DEVVM" status 2>&1) && fail "addressed: $out"
    assert_contains "$out" "-n $VM"
    assert_not_contains "$out" checkout-commands
}

test_status_shows_remote_and_commit() {
    store_definition
    . "$DEVVM" -n $VM
    require_vm() { :; }
    virsh() { case "$1" in dominfo) echo "CPU(s): 2" ;; domstate) echo running ;; esac; }
    vm_ip() { echo 192.0.2.1; }
    list_snapshots() { :; }
    missing_shares() { :; }
    vm_workspace() { :; }
    out=$(cmd_status)
    assert_contains "$out" "https://example.invalid/o/defrepo"
    assert_contains "$out" 0123456789012345678901234567890123456789
    assert_contains "$out" "Workspace:  ~/workrepo"
}

test_destroy_removes_the_definition() {
    store_definition
    . "$DEVVM" -n $VM
    require_vm() { :; }
    virsh() { :; }
    cmd_destroy -y > /dev/null
    [ ! -e "$(definition)" ] || fail "definition left"
}

test_push_and_fetch_refuse() {
    store_definition
    . "$DEVVM" -n $VM
    require_vm() { :; }
    vm_workspace() { :; }
    assert_fails cmd_push
    assert_contains "$(cat "$TMP/out")" "pushes by itself"
    assert_fails cmd_fetch
    assert_contains "$(cat "$TMP/out")" "pushes by itself"
}

test_test_with_a_reset_is_refused() {
    store_definition
    echo 'DEVVM_TEST_COMMAND=true' > "$(definition)/.devvm/config.env"
    . "$DEVVM" -n $VM
    require_vm() { :; }
    cmd_reset() { echo "reset" >> "$TMP/calls"; }
    vm_workspace() { :; }
    assert_fails cmd_test
    assert_contains "$(cat "$TMP/out")" "--no-reset"
    [ ! -e "$TMP/calls" ] || fail "reset before the refusal"
    vm_ssh() { echo "ssh $*" >> "$TMP/calls"; }
    cmd_test --no-reset arg
    assert_contains "$(cat "$TMP/calls")" '/workrepo\ \&\&\ true\ arg'
    assert_not_contains "$(cat "$TMP/calls")" reset
}

# The VM made from the stored definition: the work repository is cloned in the VM after
# wait and before the snapshot "clean"
stub_vm_create() {
    : > "$TMP/calls"
    image_entry "$DEVVM_IMAGE"
    mkdir -p "$BASE_DIR"
    : > "$BASE_IMAGE"
    virsh() { case "$1" in dominfo) return 1 ;; net-info) echo "Active: yes" ;; esac; }
    qemu-img() { qemu_img_info "$@" && return; : > "$DISK"; }
    virt-install() { :; }
    require_ip() { echo 192.0.2.1; }
    cmd_wait() { echo wait >> "$TMP/calls"; }
    cmd_snapshot() { echo "snapshot $*" >> "$TMP/calls"; }
    vm_ssh() { echo "ssh $*" >> "$TMP/calls"; }
}

test_the_vm_clones_the_work_repository_before_the_snapshot() {
    store_definition
    . "$DEVVM" -n $VM
    stub_vm_create
    out=$(cmd_create 2>&1) || fail "$out"
    calls=$(cat "$TMP/calls")
    assert_contains "$calls" "git clone -b topic -- https://example.invalid/o/workrepo ~/workrepo"
    [ "$(grep -n clone "$TMP/calls" | cut -d: -f1)" -lt "$(grep -n snapshot "$TMP/calls" | cut -d: -f1)" ] ||
        fail "clone after the snapshot: $calls"
    assert_contains "$out" "$PROG -n $VM ssh"
    assert_not_contains "$out" " push "
}

test_a_failed_clone_ends_with_the_command_to_run() {
    store_definition
    . "$DEVVM" -n $VM
    stub_vm_create
    vm_ssh() { echo "ssh $*" >> "$TMP/calls"; echo "fatal: could not read Username" >&2; return 128; }
    set +e
    (set -e; cmd_create) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "create succeeded: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/calls")" "snapshot clean"
    assert_contains "$(cat "$TMP/out")" "without a checkout"
    assert_contains "$(cat "$TMP/out")" "git clone -b topic -- https://example.invalid/o/workrepo ~/workrepo"
    # First user: what git said, no guess at credentials; status claims no clone
    assert_contains "$(tail -n 4 "$TMP/out")" "git said: fatal: could not read Username"
    assert_not_contains "$(cat "$TMP/out")" credentials
    require_vm() { :; }
    virsh() { case "$1" in dominfo) echo "CPU(s): 2" ;; domstate) echo running ;; esac; }
    vm_ip() { echo 192.0.2.1; }
    list_snapshots() { :; }
    missing_shares() { :; }
    vm_workspace() { :; }
    out=$(cmd_status)
    assert_not_contains "$out" "cloned in the VM"
    assert_contains "$out" "not cloned"
}

test_a_branch_that_does_not_exist_is_named() {
    store_definition
    . "$DEVVM" -n $VM
    stub_vm_create
    vm_ssh() { echo "Cloning into '/home/dev/workrepo'..."; echo "warning: Could not find remote branch topic to clone." >&2
               echo "fatal: Remote branch topic not found in upstream origin" >&2; return 128; }
    set +e
    (set -e; cmd_create) > "$TMP/out" 2>&1
    set -e
    assert_contains "$(cat "$TMP/out")" "The branch topic does not exist in https://example.invalid/o/workrepo"
}

test_a_relative_mount_is_refused() {
    store_definition
    echo 'DEVVM_MOUNTS="source=data,target=/data,type=bind"' > "$(definition)/.devvm/config.env"
    . "$DEVVM" -n $VM
    assert_fails plan_mounts
    assert_contains "$(cat "$TMP/out")" "no checkout"
}

# The whole script, in a checkout whose .devvm/ prints a marker: create --from reads it not
test_create_from_reads_no_file_of_the_current_folder() {
    id -nG | tr ' ' '\n' | grep -qx libvirt || skip "not in the libvirt group"
    command -v setfacl > /dev/null || skip "no setfacl (package acl), a prerequisite of devvm"
    marked_checkout
    make_remote r
    out=$("$DEVVM" -n d3-unit-$RANDOM create --from "$TMP/r.git" --work $WORK < /dev/null 2>&1) && fail "created: $out"
    assert_not_contains "$out" checkout-marker
    assert_not_contains "$out" d3-marker
    assert_contains "$out" "--trust-unread-definition"
}

run_tests
