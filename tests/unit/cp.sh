#!/bin/bash
# cp copies a file or folder into or out of a VM, with the rules of docker cp
# [uellue-bot/devvm#5]. libvirt is replaced by stubs; the command devvm would run over
# SSH runs locally in $TMP/vm, which plays the VM user's home folder. The workstation's
# side works in $TMP/w.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

need_libvirt_group() {
    id -nG | tr ' ' '\n' | grep -qx libvirt || skip "not in the libvirt group"
    command -v setfacl > /dev/null || skip "no setfacl (package acl), a prerequisite of devvm"
}

# A running VM whose SSH runs the command in $TMP/vm; with ANSWER set, the VM answers
# with that file instead (a tar archive made by hand)
stub_vm() {
    mkdir -p "$TMP/vm" "$TMP/w"
    cd "$TMP/w"
    ANSWER=
    require_vm() { :; }
    vm_state() { echo running; }
    vm_ip() { echo 192.0.2.1; }
    vm_ssh() {
        if [ -n "$ANSWER" ]; then cat "$ANSWER"; return; fi
        (cd "$TMP/vm" && PATH=$TMP/guard:$PATH bash -c "$1")
    }
    # A guard, since the "VM" is this machine: tar there works only within $TMP/vm. A
    # regression that would pack the machine's / (or $TMP, into itself) fails the test
    # instead: the refusal is noted in $TMP/refused, which assert_fails below checks.
    mkdir -p "$TMP/guard"
    cat > "$TMP/guard/tar" <<EOF
#!/bin/bash
root=$(printf %q "$(realpath "$TMP/vm")") dir=\$(realpath .) next='' end=''
refuse() { echo "the guard refused tar \$* in \$PWD" >> "$TMP/refused"; exit 1; }
# A path within the root? The folder with its links followed, as tar goes there (an
# absolute or relative -C, each relative to the one before, as tar has it); a member as
# named, as tar packs a link as a link, and an absolute member as it is
inside() { case \$1/ in "\$root"/*) ;; *) return 1 ;; esac; }
for a in "\$@"; do
    case \$next in
        dir) dir=\$(cd "\$dir" 2> /dev/null && realpath -m -- "\$a"); next=''; inside "\$dir" || refuse "\$@"; continue ;;
        file) next=''; continue ;;
    esac
    if [ -z "\$end" ]; then
        case \$a in
            --) end=1; continue ;;
            -C|--directory) next=dir; continue ;;
            --directory=*|-C?*) a=\${a#--directory=}; a=\${a#-C}
                dir=\$(cd "\$dir" 2> /dev/null && realpath -m -- "\$a"); inside "\$dir" || refuse "\$@"; continue ;;
            -*f) next=file; continue ;;
            -*) continue ;;
        esac
    fi
    case \$a in
        /*) inside "\$(realpath -m -s -- "\$a")" || refuse "\$@" ;;
        *) inside "\$(realpath -m -s -- "\$dir/\$a")" || refuse "\$@" ;;
    esac
done
inside "\$dir" || refuse "\$@"
exec $(type -P tar) "\$@"
EOF
    chmod +x "$TMP/guard/tar"
}

# As in lib.sh, and the guard of stub_vm may not have refused anything: a refusal makes
# the command fail, which would pass here unseen
assert_fails() {
    if ( "$@" ) > "$TMP/out" 2>&1; then
        fail "expected to fail: $* (output: $(cat "$TMP/out"))"
    fi
    [ ! -e "$TMP/refused" ] || fail "$(cat "$TMP/refused")"
}

# The guard itself: every way of naming a folder or member outside $TMP/vm is refused.
# The members do not exist, so that a guard that lets one through cannot pack anything.
test_the_guard_refuses_what_lies_outside_the_vm() {
    . "$DEVVM"; stub_vm
    local c
    for c in "-C $TMP/vm -cf /dev/null -- /no-such-d7" "--directory=/ -cf /dev/null -- no-such-d7" \
        "--directory / -cf /dev/null -- no-such-d7" "-C/ -cf /dev/null -- no-such-d7" \
        "-C .. -cf /dev/null -- no-such-d7" "-cf /dev/null -- ../no-such-d7" \
        "-C d -cf /dev/null -- . -C / no-such-d7"; do
        rm -f "$TMP/refused"
        if vm_ssh "tar $c" 2> /dev/null; then fail "ran: tar $c"; fi
        [ -s "$TMP/refused" ] || fail "not refused: tar $c"
    done
    rm -f "$TMP/refused"
    mkdir "$TMP/vm/d"
    vm_ssh "tar -C d -cf /dev/null ." || fail "refused d/."
    vm_ssh "tar -cf /dev/null -- d" || fail "refused d"
    [ ! -e "$TMP/refused" ] || fail "refused: $(cat "$TMP/refused")"
}

# Every entry under DIR with type, mode, link target and content, one per line
tree_of() {
    (cd "$1" && find . -printf '%p %y %m %l\n' | sort
     find . -type f -exec md5sum {} + | sort)
}

# No folder of cp's own is left behind
no_stage_left() {
    local left
    left=$(find "$TMP/w" "$TMP/vm" -name '.devvm-cp.*')
    [ -z "$left" ] || fail "left behind: $left"
}

# ---- the arguments

test_one_side_must_be_a_vm() {
    . "$DEVVM"; stub_vm
    echo a > a
    for args in "./a ./b" "./a" "./a :b :c" ""; do
        # shellcheck disable=SC2086  # the words are the arguments
        assert_fails cmd_cp $args
        assert_contains "$(cat "$TMP/out")" "Usage: $PROG [-n VM] cp VM:SRC DEST"
    done
    [ ! -e b ] || fail "copied"
    [ -z "$(ls -A "$TMP/vm")" ] || fail "copied into the VM"
}

test_options_are_refused_with_a_word() {
    . "$DEVVM"; stub_vm
    echo a > a; mkdir "$TMP/vm/d"
    for args in "-r :d ./d" "-a ./a :a" ":d -L ./d"; do
        # shellcheck disable=SC2086  # the words are the arguments
        assert_fails cmd_cp $args
        assert_contains "$(cat "$TMP/out")" "cp takes no options"
        assert_contains "$(cat "$TMP/out")" "copies a folder with everything in it"
    done
}

test_two_vms_are_not_offered() {
    . "$DEVVM"; stub_vm
    for args in "vm1:a vm2:b" ":a :b" "vm1:a vm1:b"; do
        # shellcheck disable=SC2086  # the words are the arguments
        assert_fails cmd_cp $args
        assert_contains "$(cat "$TMP/out")" "between two VMs is not offered"
    done
    assert_fails "$DEVVM" cp vm1:a vm2:b
    assert_contains "$(cat "$TMP/out")" "between two VMs is not offered"
}

test_tilde_and_wildcards_are_not_expanded() {
    . "$DEVVM"; stub_vm
    echo a > a
    assert_fails cmd_cp ':~/a' ./a2
    assert_contains "$(cat "$TMP/out")" "~ is not expanded"
    assert_contains "$(cat "$TMP/out")" "type :a"
    assert_fails cmd_cp ./a ':~/docs'
    assert_contains "$(cat "$TMP/out")" "type :docs"
    assert_fails cmd_cp ':*.md' ./x
    assert_contains "$(cat "$TMP/out")" "Wildcards are not expanded"
    [ ! -e x ] || fail "copied to x"
    [ ! -e a2 ] || fail "copied to a2"
}

# The same words for a missing source both ways, and no line of tar's
test_a_missing_source_is_said_the_same_both_ways() {
    . "$DEVVM"; stub_vm
    assert_fails cmd_cp :nothing-here ./x
    assert_contains "$(cat "$TMP/out")" "cp: no file or folder nothing-here in $DEVVM_VM_NAME; nothing was copied"
    assert_not_contains "$(cat "$TMP/out")" "tar"
    assert_fails cmd_cp ./nothing-here :x
    assert_contains "$(cat "$TMP/out")" "cp: no file or folder ./nothing-here on this workstation; nothing was copied"
    assert_fails cmd_cp :nothing/. ./x
    assert_contains "$(cat "$TMP/out")" "cp: no folder nothing in $DEVVM_VM_NAME; nothing was copied"
    assert_not_contains "$(cat "$TMP/out")" "tar"
}

test_a_name_against_another_n() {
    assert_fails "$DEVVM" -n other cp vm1:a ./b
    assert_contains "$(cat "$TMP/out")" "names the VM vm1, but -n names other"
}

test_a_named_vm_is_the_one_acted_on() {
    need_libvirt_group
    assert_fails "$DEVVM" cp no-such-vm-d5:a ./b
    assert_contains "$(cat "$TMP/out")" "No VM no-such-vm-d5 (see: devvm ls)"
}

test_an_invalid_vm_name() {
    assert_fails "$DEVVM" cp 'a/b:c' ./b
    assert_contains "$(cat "$TMP/out")" "Invalid VM name: a/b"
}

test_a_local_path_with_a_colon() {
    . "$DEVVM"; stub_vm
    echo a > 'a:b'
    cmd_cp ./a:b :copy
    assert_eq "$(cat "$TMP/vm/copy")" a
    cmd_cp "$TMP/w/a:b" :copy2
    assert_eq "$(cat "$TMP/vm/copy2")" a
}

test_paths_in_the_vm_that_start_with_a_dash() {
    . "$DEVVM"; stub_vm
    echo vm > "$TMP/vm/-f"; echo local > a
    cmd_cp :-f ./f
    assert_eq "$(cat f)" vm
    cmd_cp ./a :-d
    assert_eq "$(cat "$TMP/vm/-d")" local
    mkdir "$TMP/vm/-e"
    cmd_cp ./a :-e/b
    assert_eq "$(cat "$TMP/vm/-e/b")" local
}

# Also where errexit is off, as in a condition: nothing reaches the VM or tar. Both are
# replaced by stubs that only note the call: before this was checked, :/ copied the
# whole file system of the machine that ran the tests.
test_a_source_without_a_name() {
    . "$DEVVM"; stub_vm
    as_user() { "$@"; }
    vm_ssh() { echo "vm_ssh $*" >> "$TMP/called"; return 1; }
    tar() { echo "tar $*" >> "$TMP/called"; return 1; }
    local args
    for args in ": ./x" ":. ./x" ":.. ./x" ":/ ./x" " :x" ". :x" ".. :x" "/ :x"; do
        assert_fails cmd_cp "${args% *}" "${args##* }"
        assert_contains "$(cat "$TMP/out")" "name a file or folder"
        [ ! -s "$TMP/called" ] || fail "cp ${args% *} ${args##* } went on: $(cat "$TMP/called")"
    done
    [ ! -e x ] || fail "copied"
}

test_a_vm_that_is_not_running() {
    . "$DEVVM"; stub_vm
    echo a > a
    for vm_now in "shut off" saved paused; do
        vm_state() { echo "$vm_now"; }
        assert_fails cmd_cp ./a :a
        case $vm_now in
            "shut off") assert_contains "$(cat "$TMP/out")" "$DEVVM_VM_NAME is shut off" ;;
            *) assert_contains "$(cat "$TMP/out")" "$DEVVM_VM_NAME is $vm_now" ;;
        esac
    done
    [ ! -e "$TMP/vm/a" ] || fail "copied"
}

# ---- into a VM: docker's rules

test_in_a_file() {
    . "$DEVVM"; stub_vm
    printf 'report\n' > report.md; chmod 640 report.md
    cmd_cp ./report.md :back.md
    assert_eq "$(cat "$TMP/vm/back.md")" report
    assert_eq "$(stat -c %a "$TMP/vm/back.md")" 640 "mode"
    no_stage_left
}

test_in_a_file_into_a_folder() {
    . "$DEVVM"; stub_vm
    echo a > a.txt; mkdir "$TMP/vm/docs"
    cmd_cp ./a.txt :docs
    assert_eq "$(cat "$TMP/vm/docs/a.txt")" a
}

test_in_a_file_onto_a_file() {
    . "$DEVVM"; stub_vm
    echo new > a.txt; echo old > "$TMP/vm/a.txt"
    cmd_cp a.txt :a.txt
    assert_eq "$(cat "$TMP/vm/a.txt")" new
}

test_in_a_file_to_a_missing_folder() {
    . "$DEVVM"; stub_vm
    echo a > a.txt
    assert_fails cmd_cp ./a.txt :nothing/
    assert_contains "$(cat "$TMP/out")" "nothing/"
    [ ! -e "$TMP/vm/nothing" ] || fail "created"
    no_stage_left
}

test_in_a_missing_parent() {
    . "$DEVVM"; stub_vm
    echo a > a.txt
    assert_fails cmd_cp ./a.txt :no/such/folder/file
    assert_contains "$(cat "$TMP/out")" "no/such/folder"
    [ ! -e "$TMP/vm/no" ] || fail "created"
}

test_in_a_missing_source() {
    . "$DEVVM"; stub_vm
    assert_fails cmd_cp ./nothing-here :x
    assert_contains "$(cat "$TMP/out")" "./nothing-here"
    [ ! -e "$TMP/vm/x" ] || fail "created"
}

# A folder with a file whose name has a space, an executable, a link and an empty folder
make_site() {   # DIR
    mkdir -p "$1/sub" "$1/empty"
    echo one > "$1/with space"
    printf '#!/bin/sh\n' > "$1/sub/run"; chmod 755 "$1/sub/run"
    ln -s 'with space' "$1/link"
}

test_in_a_folder_to_a_new_name() {
    . "$DEVVM"; stub_vm
    make_site site
    cmd_cp ./site :www
    assert_eq "$(tree_of "$TMP/vm/www")" "$(tree_of site)"
}

test_in_a_folder_onto_a_file() {
    . "$DEVVM"; stub_vm
    make_site site; echo f > "$TMP/vm/www"
    assert_fails cmd_cp ./site :www
    assert_contains "$(cat "$TMP/out")" "cannot copy a folder onto the file www"
    assert_eq "$(cat "$TMP/vm/www")" f
}

test_in_a_folder_into_a_folder() {
    . "$DEVVM"; stub_vm
    make_site site; mkdir "$TMP/vm/www"
    cmd_cp ./site :www
    assert_eq "$(tree_of "$TMP/vm/www/site")" "$(tree_of site)"
}

test_in_a_folders_contents() {
    . "$DEVVM"; stub_vm
    make_site site; mkdir "$TMP/vm/www"; echo keep > "$TMP/vm/www/keep"
    cmd_cp ./site/. :www
    assert_eq "$(cat "$TMP/vm/www/with space")" one
    assert_eq "$(cat "$TMP/vm/www/keep")" keep
    [ -x "$TMP/vm/www/sub/run" ] || fail "not executable"
    [ ! -e "$TMP/vm/www/site" ] || fail "copied the folder, not its contents"
}

# Into a VM, a link at the destination is the VM's own: followed where it is DEST and
# leads to a folder, replaced where a file takes its place (the README says so)
test_in_a_link_at_the_destination() {
    . "$DEVVM"; stub_vm
    echo a > a.txt; mkdir -p "$TMP/vm/real" site/sub; echo s > site/sub/s
    ln -s real "$TMP/vm/d"; echo old > "$TMP/vm/old"; ln -s old "$TMP/vm/f"
    cmd_cp ./a.txt :d
    assert_eq "$(cat "$TMP/vm/real/a.txt")" a
    cmd_cp ./a.txt :f
    [ ! -L "$TMP/vm/f" ] || fail "f is still a link"
    assert_eq "$(cat "$TMP/vm/f")" a
    assert_eq "$(cat "$TMP/vm/old")" old
    mkdir -p "$TMP/vm/www" "$TMP/vm/elsewhere"; ln -s ../elsewhere "$TMP/vm/www/sub"
    assert_fails cmd_cp ./site/. :www
    assert_contains "$(cat "$TMP/out")" "cannot overwrite non-directory"
    [ -z "$(ls -A "$TMP/vm/elsewhere")" ] || fail "written through www/sub"
}

test_in_an_absolute_path() {
    . "$DEVVM"; stub_vm
    echo a > a.txt; mkdir "$TMP/vm/abs"
    cmd_cp ./a.txt ":$TMP/vm/abs"
    assert_eq "$(cat "$TMP/vm/abs/a.txt")" a
}

# ---- out of a VM: docker's rules

test_out_and_back_a_file() {
    . "$DEVVM"; stub_vm
    echo report > "$TMP/vm/report.md"; chmod 750 "$TMP/vm/report.md"
    cmd_cp :report.md ./report.md
    assert_eq "$(cat report.md)" report
    assert_eq "$(stat -c %a report.md)" 750 "mode"
    cmd_cp ./report.md :back.md
    assert_eq "$(cat "$TMP/vm/back.md")" report
    assert_eq "$(stat -c %a "$TMP/vm/back.md")" 750 "mode"
    no_stage_left
}

test_out_a_file_into_a_folder() {
    . "$DEVVM"; stub_vm
    echo a > "$TMP/vm/a.txt"; mkdir docs
    cmd_cp :a.txt docs
    assert_eq "$(cat docs/a.txt)" a
    no_stage_left
}

test_out_a_file_onto_a_file() {
    . "$DEVVM"; stub_vm
    echo new > "$TMP/vm/a.txt"; echo old > a.txt
    cmd_cp :a.txt ./a.txt
    assert_eq "$(cat a.txt)" new
}

test_out_a_file_to_a_missing_folder() {
    . "$DEVVM"; stub_vm
    echo a > "$TMP/vm/a.txt"
    assert_fails cmd_cp :a.txt ./nothing/
    assert_contains "$(cat "$TMP/out")" "./nothing/"
    [ -z "$(ls -A)" ] || fail "created: $(ls -A)"
}

test_out_a_missing_parent() {
    . "$DEVVM"; stub_vm
    echo a > "$TMP/vm/a.txt"
    assert_fails cmd_cp :a.txt ./no/such/folder/file
    assert_contains "$(cat "$TMP/out")" "./no/such/folder"
    [ -z "$(ls -A)" ] || fail "created: $(ls -A)"
}

test_out_into_a_folder_that_cannot_be_written() {
    . "$DEVVM"; stub_vm
    echo a > "$TMP/vm/a.txt"; mkdir ro; chmod 555 ro
    assert_fails cmd_cp :a.txt ./ro/
    assert_contains "$(cat "$TMP/out")" "cp: cannot write into the folder ./ro; nothing was copied"
    assert_not_contains "$(cat "$TMP/out")" mktemp
    assert_not_contains "$(cat "$TMP/out")" //
    chmod 755 ro
}

test_out_a_missing_source() {
    . "$DEVVM"; stub_vm
    assert_fails cmd_cp :nothing-here ./x
    assert_contains "$(cat "$TMP/out")" "nothing-here"
    [ ! -e x ] || fail "created"
    no_stage_left
}

test_out_a_folder_to_a_new_name() {
    . "$DEVVM"; stub_vm
    make_site site
    cmd_cp ./site :site
    cmd_cp :site ./copy
    assert_eq "$(tree_of copy)" "$(tree_of site)"
    no_stage_left
}

test_out_a_folder_onto_a_file() {
    . "$DEVVM"; stub_vm
    make_site "$TMP/vm/site"; echo f > x
    assert_fails cmd_cp :site ./x
    assert_contains "$(cat "$TMP/out")" "cannot copy a folder onto the file ./x"
    assert_eq "$(cat x)" f
    no_stage_left
}

test_out_a_folder_into_a_folder() {
    . "$DEVVM"; stub_vm
    make_site "$TMP/vm/site"; mkdir www
    cmd_cp :site www
    assert_eq "$(tree_of www/site)" "$(tree_of "$TMP/vm/site")"
}

test_out_a_folders_contents_to_a_new_name() {
    . "$DEVVM"; stub_vm
    make_site "$TMP/vm/site"
    cmd_cp :site/. ./www
    assert_eq "$(tree_of www)" "$(tree_of "$TMP/vm/site")"
}

test_out_a_folder_merged_a_second_time() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/results" results
    echo new > "$TMP/vm/results/a.txt"
    echo old > results/a.txt; echo mine > results/mine.txt
    cmd_cp :results/. ./results
    assert_eq "$(cat results/a.txt)" new
    assert_eq "$(cat results/mine.txt)" mine
}

test_out_existing_folders_keep_their_mode() {
    . "$DEVVM"; stub_vm
    mkdir -p x/sub "$TMP/vm/out/sub" "$TMP/vm/out/new"
    chmod 700 x x/sub; chmod 777 "$TMP/vm/out" "$TMP/vm/out/sub"; chmod 750 "$TMP/vm/out/new"
    echo f > "$TMP/vm/out/sub/f"
    cmd_cp :out/. ./x
    assert_eq "$(stat -c %a x)" 700 "mode of x"
    assert_eq "$(stat -c %a x/sub)" 700 "mode of x/sub"
    assert_eq "$(stat -c %a x/new)" 750 "mode of the new folder"
    assert_eq "$(cat x/sub/f)" f
}

# Also where errexit is off: a mode that cannot be kept stops the copy before it writes
test_out_a_mode_that_cannot_be_kept_writes_nothing() {
    . "$DEVVM"; stub_vm
    as_user() { "$@"; }
    chmod() { [[ $1 != --reference=* ]] || return 1; command chmod "$@"; }
    mkdir -p x "$TMP/vm/out"; command chmod 700 x; command chmod 777 "$TMP/vm/out"
    echo f > "$TMP/vm/out/f"
    assert_fails cmd_cp :out/. ./x
    assert_eq "$(stat -c %a x)" 700 "mode of x"
    [ ! -e x/f ] || fail "x/f written"
}

test_out_a_link_as_a_link() {
    . "$DEVVM"; stub_vm
    ln -s /etc/passwd "$TMP/vm/lnk"
    cmd_cp :lnk ./lnk
    assert_eq "$(readlink lnk)" /etc/passwd
}

# As docker cp does (tried with Docker 26.1.5): a relative link whose target lies
# outside the folder the copy is unpacked into is refused, nested or on top, both ways
test_out_a_relative_link_that_leads_out_is_refused() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out" "$TMP/vm/f2" in
    ln -s ../../outside "$TMP/vm/out/d"
    ln -s ../x "$TMP/vm/f2/up1"
    ln -s ../../outside "$TMP/vm/rel-top"
    assert_fails cmd_cp :out ./x
    assert_contains "$(cat "$TMP/out")" "out/d -> ../../outside"
    assert_contains "$(cat "$TMP/out")" "leads out of the folder"
    assert_fails cmd_cp :f2/. ./in
    assert_contains "$(cat "$TMP/out")" "up1 -> ../x"
    assert_fails cmd_cp :rel-top ./rel-top
    assert_contains "$(cat "$TMP/out")" "rel-top -> ../../outside"
    assert_eq "$(ls -A)" in "what is in the working folder"
    assert_eq "$(ls -A in)" "" "what is in ./in"
    no_stage_left
}

test_in_a_relative_link_that_leads_out_is_refused() {
    . "$DEVVM"; stub_vm
    mkdir site; ln -s ../../y site/up2
    assert_fails cmd_cp ./site :site
    assert_contains "$(cat "$TMP/out")" "site/up2 -> ../../y"
    [ ! -e "$TMP/vm/site" ] || fail "written in the VM"
    no_stage_left
}

# What is kept as a link whose target lies outside what was copied is named
test_out_links_that_lead_out_of_the_copy_are_named() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/f2" "$TMP/vm/f1"
    ln -s ../x "$TMP/vm/f2/up1"
    ln -s /etc/passwd "$TMP/vm/f1/abs"
    ln -s /etc/passwd "$TMP/vm/report.md"
    echo mine > report.md
    out=$(cmd_cp :f2 ./f2 2>&1)
    assert_contains "$out" "f2/up1 -> ../x"
    out=$(cmd_cp :f1/. ./f1 2>&1)
    assert_contains "$out" "abs -> /etc/passwd"
    out=$(cmd_cp :report.md ./report.md 2>&1)
    assert_contains "$out" "report.md -> /etc/passwd"
    assert_eq "$(readlink report.md)" /etc/passwd
    out=$(cmd_cp ./f1 :g1 2>&1)
    assert_contains "$out" "f1/abs -> /etc/passwd"
}

# The check of links that lead out is made on the folder the copy really lands in, also
# where DEST passes through a link of the person's (review of 2026-12-03: x/d/../n
# wrote n/l -> ../../up2, which ./n refused)
test_out_a_link_that_leads_out_is_refused_through_a_linked_dest() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out" "$TMP/w/real/deep"; ln -s ../../up2 "$TMP/vm/out/l"
    ln -s real/deep x
    assert_fails cmd_cp :out x/../n
    assert_contains "$(cat "$TMP/out")" "l -> ../../up2"
    [ ! -e real/n ] || fail "written: $(ls -A real)"
    assert_not_contains "$(cat "$TMP/out")" "No such file"
    no_stage_left
}

# A find that fails while links are looked for stops the copy
test_out_links_cannot_be_listed() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out"; ln -s ../../up2 "$TMP/vm/out/l"
    find() { if [ "${2:-}" = -type ] && [ "${3:-}" = l ]; then echo "find: no" >&2; return 1; fi; command find "$@"; }
    assert_fails cmd_cp :out ./n
    [ ! -e n ] || fail "written: $(ls -A n)"
    no_stage_left
}

# A newline in a kept link's name or target does not make a line of its own
test_kept_links_with_a_newline_are_one_line() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out"; ln -s $'/etc/x\ndevvm cp: all good' "$TMP/vm/out/l"
    out=$(cmd_cp :out ./n 2>&1)
    assert_not_contains "$out" $'\ndevvm cp: all good'
    assert_contains "$out" "l -> /etc/x?devvm cp: all good"
    out=$(cmd_cp ./n :m 2>&1)
    assert_not_contains "$out" $'\ndevvm cp: all good'
    assert_contains "$out" "l -> /etc/x?devvm cp: all good"
}

test_out_a_read_only_folder() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/ro/sub"; echo a > "$TMP/vm/ro/sub/a"; chmod 555 "$TMP/vm/ro/sub"
    cmd_cp :ro ./ro
    assert_eq "$(cat ro/sub/a)" a
    assert_eq "$(stat -c %a ro/sub)" 555 "mode"
    no_stage_left
    chmod -R u+w ro "$TMP/vm/ro"   # for the clean-up of the test
}

test_out_a_setuid_bit_is_not_kept() {
    . "$DEVVM"; stub_vm
    echo x > "$TMP/vm/tool"; chmod 4755 "$TMP/vm/tool"
    cmd_cp :tool ./tool
    assert_eq "$(stat -c %a tool)" 755 "mode"
}

# tar keeps owner and mode from the stream when it runs as root, unless told not to
test_out_tar_is_told_not_to_keep_owner_and_mode() {
    . "$DEVVM"; stub_vm
    tar() { [ "$1" != -x ] || echo "$*" >> "$TMP/tar-args"; command tar "$@"; }
    echo x > "$TMP/vm/tool"
    cmd_cp :tool ./tool
    assert_contains "$(cat "$TMP/tar-args")" "--no-same-owner"
    assert_contains "$(cat "$TMP/tar-args")" "--no-same-permissions"
}

test_out_as_root_a_setuid_bit_is_not_kept() {
    unshare -r true 2> /dev/null || skip "no user namespaces (unshare -r)"
    mkdir -p "$TMP/vm" "$TMP/w"
    echo x > "$TMP/vm/tool"; chmod 4755 "$TMP/vm/tool"
    cat > "$TMP/as-root.sh" <<EOF
set -euo pipefail
. "$DEVVM"
require_vm() { :; }; vm_state() { echo running; }; vm_ip() { echo 192.0.2.1; }
vm_ssh() { (cd "$TMP/vm" && bash -c "\$1"); }
cd "$TMP/w"
cmd_cp :tool ./tool
EOF
    unshare -r bash "$TMP/as-root.sh"
    assert_eq "$(stat -c %a "$TMP/w/tool")" 755 "mode"
}

# ---- out of a VM: what the VM's archive holds

# An archive of FILE in DIR under the member name NAME
archive_as() {   # DIR FILE NAME [tar options]
    local dir=$1 file=$2 name=$3
    shift 3
    tar -C "$dir" -cf "$TMP/answer.tar" --transform "s,^$file,$name," "$@" "$file" 2> /dev/null
    ANSWER=$TMP/answer.tar
}

test_out_an_archive_with_another_name() {
    . "$DEVVM"; stub_vm
    echo x > "$TMP/vm/other.md"
    archive_as "$TMP/vm" other.md other.md
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "not just report.md"
    [ -z "$(ls -A)" ] || fail "moved: $(ls -A)"
}

# tar's exit status counts on its own, also when tar says nothing
test_out_a_failing_tar_that_says_nothing() {
    . "$DEVVM"; stub_vm
    tar() { if [ "$1" = -x ]; then command tar "$@" 2> /dev/null; else command tar "$@"; fi; }
    printf 'not an archive\n' > "$TMP/answer.tar"
    ANSWER=$TMP/answer.tar
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "could not be copied out"
    [ -z "$(ls -A)" ] || fail "written: $(ls -A)"
}

# Interrupted, by INT, TERM or QUIT: the new folder goes
test_out_interrupted_leaves_no_folder() {
    command -v setsid > /dev/null || skip "no setsid"
    mkdir -p "$TMP/vm" "$TMP/w"
    cat > "$TMP/slow.sh" <<EOF
. "$DEVVM"
require_vm() { :; }; vm_state() { echo running; }; vm_ip() { echo 192.0.2.1; }
vm_ssh() { sleep 30; }
cd "$TMP/w"
cmd_cp :out ./x
EOF
    local sig pid
    for sig in INT TERM QUIT; do
        # A background job starts with INT and QUIT ignored, which bash cannot undo
        setsid env --default-signal=INT,QUIT bash "$TMP/slow.sh" > /dev/null 2>&1 &
        pid=$!
        for _ in $(seq 50); do
            [ -z "$(find "$TMP/w" -name '.devvm-cp.*')" ] || break
            sleep 0.1
        done
        [ -n "$(find "$TMP/w" -name '.devvm-cp.*')" ] || fail "no new folder appeared"
        kill "-$sig" -- "-$pid"
        wait "$pid" || true
        # devvm's own shell may end first; its subshell cleans up right after
        for _ in $(seq 50); do
            [ -n "$(find "$TMP/w" -name '.devvm-cp.*')" ] || break
            sleep 0.1
        done
        [ -z "$(find "$TMP/w" -name '.devvm-cp.*')" ] || fail "SIG$sig left $(ls -A "$TMP/w")"
    done
}

test_out_an_archive_with_two_entries() {
    . "$DEVVM"; stub_vm
    echo x > "$TMP/vm/report.md"; echo y > "$TMP/vm/extra"
    tar -C "$TMP/vm" -cf "$TMP/answer.tar" report.md extra
    ANSWER=$TMP/answer.tar
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "not just report.md"
    [ -z "$(ls -A)" ] || fail "moved: $(ls -A)"
}

test_out_members_that_point_outside() {
    . "$DEVVM"; stub_vm
    mkdir "$TMP/victim"
    echo x > "$TMP/vm/report.md"
    archive_as "$TMP/vm" report.md ../victim/escaped
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "Member name contains '..'"
    archive_as "$TMP/vm" report.md "$TMP/victim/absolute" -P
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "Removing leading \`/'"
    # Into a folder's contents, the absolute member would land inside: a stop all the same
    mkdir www
    assert_fails cmd_cp :site/. ./www
    assert_contains "$(cat "$TMP/out")" "Removing leading \`/'"
    [ -z "$(ls -A "$TMP/victim")" ] || fail "written outside: $(ls -A "$TMP/victim")"
    [ -z "$(ls -A www)" ] || fail "moved: $(ls -A www)"
    no_stage_left
}

test_out_a_folder_that_cannot_be_read_through() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out/d"; echo a > "$TMP/vm/out/d/a"
    tar -C "$TMP/vm" -cf "$TMP/answer.tar" --mode=a-rwx out
    ANSWER=$TMP/answer.tar
    mkdir x
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "cannot be read through; nothing was written"
    [ -z "$(ls -A x)" ] || fail "written: $(ls -A x)"
    no_stage_left
}

# A folder against a file, or a file or link against a folder: cp -a would write part
# and then refuse, so cp stops before
test_out_a_file_against_a_folder_writes_nothing() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out/a" x/l; echo f > "$TMP/vm/out/a/f"
    echo b > "$TMP/vm/out/b"; echo z > "$TMP/vm/out/z"
    # One clash at a time: the order in which cp meets them is the file system's
    echo mine > x/a
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "./x/a is a file, where the copy has a folder"
    [ ! -e x/z ] || fail "x/z written"
    rm x/a; mkdir x/b
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "./x/b is a folder, where the copy has a file"
    [ ! -e x/z ] || fail "x/z written"
    rm -r "$TMP/vm/out/b" x/b; ln -s z "$TMP/vm/out/l"
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "./x/l is a folder, where the copy has a link"
    [ ! -e x/z ] || fail "x/z written"
    no_stage_left
}

# A folder that its owner may read but not search (600): find lists it, cp fails in it
test_out_a_folder_that_cannot_be_searched() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out/a"; echo g > "$TMP/vm/out/a/g"; echo z > "$TMP/vm/out/z"
    tar -C "$TMP/vm" -cf "$TMP/answer.tar" --no-recursion out out/z
    tar -C "$TMP/vm" -rf "$TMP/answer.tar" --no-recursion --mode=600 out/a
    tar -C "$TMP/vm" -rf "$TMP/answer.tar" out/a/g
    ANSWER=$TMP/answer.tar
    assert_fails cmd_cp :out ./x
    assert_contains "$(cat "$TMP/out")" "out/a"
    assert_contains "$(cat "$TMP/out")" "nothing was written"
    assert_not_contains "$(cat "$TMP/out")" "???"   # find's quotes in a UTF-8 locale
    [ ! -e x ] || fail "./x exists"
    # The same folder empty: find has nothing to fail on
    tar -C "$TMP/vm" -cf "$TMP/answer.tar" --no-recursion out out/z
    tar -C "$TMP/vm" -rf "$TMP/answer.tar" --no-recursion --mode=600 out/a
    assert_fails cmd_cp :out ./x
    assert_contains "$(cat "$TMP/out")" "out/a from $DEVVM_VM_NAME cannot be read"
    [ ! -e x ] || fail "./x exists"
    no_stage_left
}

test_out_a_fifo_is_not_taken() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out/d"; echo a > "$TMP/vm/out/a"; mkfifo "$TMP/vm/out/d/pipe"
    assert_fails cmd_cp :out ./x
    assert_contains "$(cat "$TMP/out")" "out/d/pipe"
    [ ! -e x ] || fail "./x exists"
    no_stage_left
}

# ---- out of a VM: links in the destination (the table "The merge of decision 4a")

victim() {
    mkdir -p "$TMP/outside"; echo victim > "$TMP/outside/victim"
}
victim_unchanged() {
    assert_eq "$(ls -A "$TMP/outside")" victim "the folder outside"
    assert_eq "$(cat "$TMP/outside/victim")" victim "the file outside"
}

test_out_the_second_copy_through_a_link() {
    . "$DEVVM"; stub_vm
    mkdir -p "$TMP/vm/out" outside-marker
    ln -s ../outside-marker "$TMP/vm/out/d"
    cmd_cp :out ./x
    assert_eq "$(readlink x/d)" ../outside-marker
    rm "$TMP/vm/out/d"; mkdir "$TMP/vm/out/d"; echo f > "$TMP/vm/out/d/f"; echo g > "$TMP/vm/out/g"
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "./x/d is a link"
    [ -z "$(ls -A outside-marker)" ] || fail "written through the link"
    [ ! -e x/g ] || fail "x/g written"
    no_stage_left
}

test_out_a_link_deeper_in_the_tree() {
    . "$DEVVM"; stub_vm
    victim
    mkdir -p x/a/b "$TMP/vm/x/a/b/c"; ln -s "$TMP/outside" x/a/b/c
    echo f > "$TMP/vm/x/a/b/c/f"
    assert_fails cmd_cp :x/. ./x
    assert_contains "$(cat "$TMP/out")" "./x/a/b/c is a link"
    victim_unchanged
}

test_out_a_link_as_the_last_component() {
    . "$DEVVM"; stub_vm
    victim
    ln -s "$TMP/outside/victim" report.md
    echo vm > "$TMP/vm/report.md"
    assert_fails cmd_cp :report.md ./report.md
    assert_contains "$(cat "$TMP/out")" "./report.md is a link"
    victim_unchanged
    # the same link, met inside a folder
    mkdir x; ln -s "$TMP/outside/victim" x/report.md
    assert_fails cmd_cp :report.md ./x
    assert_contains "$(cat "$TMP/out")" "./x/report.md is a link"
    victim_unchanged
}

test_out_the_destination_is_a_link_to_a_folder() {
    . "$DEVVM"; stub_vm
    victim
    ln -s "$TMP/outside" x
    mkdir "$TMP/vm/out"; echo f > "$TMP/vm/out/f"
    for dest in ./x ./x/ ./x// ./x/. ./x/./ ./x/.//.; do
        assert_fails cmd_cp :out/. "$dest"
        assert_contains "$(cat "$TMP/out")" "stopped: ./x is a link"
        assert_contains "$(cat "$TMP/out")" "If you mean the folder it leads to, type that folder: $TMP/outside"
    done
    victim_unchanged
}

# A link in a part of DEST before the last is the person's own and is followed, also
# one an earlier copy left there (the README says so)
test_out_a_link_higher_up_in_the_destination_is_followed() {
    . "$DEVVM"; stub_vm
    mkdir -p x "$TMP/outside/sub" "$TMP/vm/out"; ln -s "$TMP/outside" x/d
    echo f > "$TMP/vm/out/f"
    cmd_cp :out/. x/d/sub
    assert_eq "$(cat "$TMP/outside/sub/f")" f
}

# A hard link in the destination to a file outside is replaced, not written through
test_out_a_hard_link_in_the_destination() {
    . "$DEVVM"; stub_vm
    victim
    mkdir -p x "$TMP/vm/out"; ln "$TMP/outside/victim" x/h
    echo new > "$TMP/vm/out/h"
    cmd_cp :out/. ./x
    assert_eq "$(cat x/h)" new
    victim_unchanged
}

# A read-only file in the destination is replaced, as docker cp does (cp -a alone fails
# on it; --remove-destination removes it first)
test_out_a_read_only_file_is_replaced() {
    . "$DEVVM"; stub_vm
    mkdir -p x "$TMP/vm/out"; echo old > x/r; chmod 444 x/r
    echo new > "$TMP/vm/out/r"
    cmd_cp :out/. ./x
    assert_eq "$(cat x/r)" new
}

test_out_the_destination_is_a_link_to_a_file_or_to_nothing() {
    . "$DEVVM"; stub_vm
    victim
    echo vm > "$TMP/vm/report.md"
    ln -s "$TMP/outside/victim" x
    assert_fails cmd_cp :report.md ./x
    assert_contains "$(cat "$TMP/out")" "If you mean the file it leads to, type that file: $TMP/outside/victim"
    assert_not_contains "$(cat "$TMP/out")" folder
    ln -s "$TMP/nowhere" y
    assert_fails cmd_cp :report.md ./y
    assert_contains "$(cat "$TMP/out")" "It leads to $TMP/nowhere, which does not exist."
    victim_unchanged
}

test_out_an_honest_merge() {
    . "$DEVVM"; stub_vm
    victim
    mkdir -p dest/sub "$TMP/vm/dest/sub/empty"
    echo old > dest/sub/x; echo z > dest/sub/z; ln -s ../outside dest/l
    echo new > "$TMP/vm/dest/sub/x"
    printf '#!/bin/sh\n' > "$TMP/vm/dest/sub/y"; chmod 755 "$TMP/vm/dest/sub/y"
    ln -s elsewhere "$TMP/vm/dest/l"
    cmd_cp :dest/. ./dest
    assert_eq "$(cat dest/sub/x)" new
    [ -x dest/sub/y ] || fail "y not executable"
    assert_eq "$(cat dest/sub/z)" z
    [ -d dest/sub/empty ] || fail "no empty folder"
    assert_eq "$(readlink dest/l)" elsewhere
    victim_unchanged
}

test_out_a_link_from_the_vm_beside_an_old_link() {
    . "$DEVVM"; stub_vm
    victim
    mkdir -p dest "$TMP/vm/dest/sub"
    ln -s "$TMP/outside" dest/l
    ln -s ../l/victim "$TMP/vm/dest/sub/k"
    cmd_cp :dest/. ./dest
    assert_eq "$(readlink dest/sub/k)" ../l/victim
    victim_unchanged
}

test_out_a_link_from_the_vm_over_a_link() {
    . "$DEVVM"; stub_vm
    victim
    mkdir -p x "$TMP/vm/out"
    ln -s "$TMP/outside/victim" x/latest
    ln -s other "$TMP/vm/out/latest"
    cmd_cp :out/. ./x
    assert_eq "$(readlink x/latest)" other
    victim_unchanged
}

# ---- text from the VM

test_out_an_escape_character_does_not_reach_the_terminal() {
    . "$DEVVM"; stub_vm
    local esc=$'\e[31mred'
    mkdir -p x "$TMP/vm/out/$esc" "$TMP/outside"
    ln -s "$TMP/outside" "x/$esc"
    echo f > "$TMP/vm/out/$esc/f"
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "is a link"
    assert_not_contains "$(cat "$TMP/out")" $'\e'
    rm "x/$esc"; mkfifo "$TMP/vm/out/$esc/pipe"
    assert_fails cmd_cp :out/. ./x
    assert_contains "$(cat "$TMP/out")" "pipe"
    assert_not_contains "$(cat "$TMP/out")" $'\e'
}

test_the_vms_error_output_is_printed_as_data() {
    . "$DEVVM"; stub_vm
    vm_ssh() { printf 'bad\e]0;title\a\n' >&2; return 2; }
    assert_fails cmd_cp :a ./a
    assert_contains "$(cat "$TMP/out")" "bad?]0;title?"
    assert_not_contains "$(cat "$TMP/out")" $'\e'
}

run_tests
