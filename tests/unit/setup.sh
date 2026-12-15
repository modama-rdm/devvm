#!/bin/bash
# setup: the site settings it writes and what it checks on the way, with the answers on
# standard input.
# shellcheck disable=SC1090,SC2030,SC2031,SC2034,SC2317  # SC2030/1: site.env sourced in a subshell
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# The tests that call cmd_setup here count libvirt as installed, whatever the host of the
# tests has (CI's runners have none): setup stops without it (hallway test of 2026-12-12,
# bug 5), which test_setup_without_the_packages_stops_before_the_questions tries.

test_setup_names_the_folder_above_the_pool_that_others_cannot_search() {
    . "$DEVVM"
    missing_packages() { :; }
    chmod o+x "$TMP"
    mkdir -m 700 "$TMP/private"
    rm "$HOME/.config/devvm/site.env"
    out=$(printf '%s\n%s\n\n' "$TMP/private/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "$TMP/private"
    assert_contains "$out" "chmod o+x $TMP/private"
    assert_contains "$out" "outside the home folder"
    assert_not_contains "$out" "$TMP/private/pool is not"
}

# E80 (Werkstatt's change "distros", decision 12): on Rocky QEMU runs as qemu, and SELinux
# enforcing wants a pool outside /var/lib/libvirt/images labelled virt_image_t
test_setup_names_the_qemu_user_and_selinux_lines_of_the_family() {
    . "$DEVVM"
    missing_packages() { :; }
    chmod o+x "$TMP"
    mkdir -m 700 "$TMP/private"
    rm "$HOME/.config/devvm/site.env"
    OS_RELEASE=$TMP/os-release
    printf 'ID="rocky"\nID_LIKE="rhel centos fedora"\n' > "$OS_RELEASE"
    getenforce() { echo Enforcing; }
    out=$(printf '%s\n%s\n\n' "$TMP/private/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "traversable (x) by the qemu user"
    assert_contains "$out" "qemu cannot reach $TMP/private/pool"
    assert_contains "$out" "sudo semanage fcontext -a -t virt_image_t '$TMP/private/pool(/.*)?'"
    assert_contains "$out" "sudo restorecon -R $TMP/private/pool"
    # Debian: libvirt-qemu, and no SELinux lines without SELinux enforcing
    printf 'ID=debian\n' > "$OS_RELEASE"
    getenforce() { return 127; }
    rm -f "$HOME/.config/devvm/site.env"
    out=$(printf '%s\n%s\n\n' "$TMP/private/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "libvirt-qemu cannot reach"
    assert_not_contains "$out" "semanage"
    # The default pool carries the label already
    printf 'ID="rocky"\nID_LIKE="rhel centos fedora"\n' > "$OS_RELEASE"
    getenforce() { echo Enforcing; }
    rm -f "$HOME/.config/devvm/site.env"
    assert_eq "$(selinux_pool_hint /var/lib/libvirt/images/devvm 2>&1)" ""
}

test_setup_says_nothing_when_the_path_to_the_pool_is_searchable() {
    . "$DEVVM"
    missing_packages() { :; }
    chmod o+x "$TMP"
    rm "$HOME/.config/devvm/site.env"
    out=$(printf '%s\n%s\n\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_not_contains "$out" "chmod o+x"
}

# The default kind of VM and the agent account (Werkstatt's change d7-devvm-agent-machine,
# decisions 10 to 13): devvm setup in a shell of its own, named devvm, the answers on
# standard input, no terminal, HOME a folder of the test. libvirt counts as installed and
# running, whatever the host of the tests has (CI's containers have none): setup stops
# without it (hallway test of 2026-12-12, bug 5), which the tests below try apart. site.env
# is set aside while devvm is sourced: setup as a command does not read it as settings.
site() { echo "$HOME/.config/devvm/site.env"; }
setup_with() {   # ANSWER...: one per question; output in $TMP/out, status in RC
    RC=0
    mv "$(site)" "$TMP/site.aside" 2> /dev/null || true
    printf '%s\n' "$@" | DEVVM=$DEVVM SITE=$(site) ASIDE=$TMP/site.aside bash -c '
        . "$DEVVM"
        mv "$ASIDE" "$SITE" 2> /dev/null || true
        missing_packages() { :; }
        virsh() { :; }
        cmd_setup' devvm > "$TMP/out" 2>&1 || RC=$?
}

# Missing packages stop setup before its first question: without libvirt the default pool's
# parent does not exist, and setup failed there after every question (hallway test of
# 2026-12-12, bug 5)
test_setup_without_the_packages_stops_before_the_questions() {
    . "$DEVVM"
    rm "$SITE_ENV"
    missing_packages() { echo virsh; }
    assert_fails cmd_setup < /dev/null
    assert_contains "$(cat "$TMP/out")" "Install them first"
    assert_contains "$(cat "$TMP/out")" "did not complete"
    assert_not_contains "$(cat "$TMP/out")" "DEVVM_POOL_DIR ["
    [ ! -e "$SITE_ENV" ] || fail "site.env was written"
}

# On a host with Podman or Docker, setup goes on without libvirt: every command needs
# site.env, and machines in containers need no libvirt (Werkstatt's change containers,
# found at the rebase onto distros, 2026-12-12)
test_setup_without_libvirt_goes_on_where_a_container_tool_is_installed() {
    . "$DEVVM"
    chmod o+x "$TMP"
    rm "$SITE_ENV"
    missing_packages() { echo virsh; }
    container_tool_installed() { :; }
    out=$(printf '%s\n%s\n\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "only for VMs"
    assert_not_contains "$out" "did not complete"
    [ -f "$SITE_ENV" ] || fail "site.env was not written: $out"
}

# There setup says nothing of libvirt's pool, QEMU's user or the group libvirt, does not
# ask virsh, and offers a pool it can make without libvirt's folders (review 4 of the
# change, finding 2)
test_setup_without_libvirt_offers_a_pool_outside_libvirts_folders() {
    . "$DEVVM"
    chmod o+x "$TMP"
    rm "$SITE_ENV"
    missing_packages() { echo virsh; }
    container_tool_installed() { :; }
    virsh() { touch "$TMP/virsh-asked"; return 1; }
    id() { if [ "${1:-}" = -nG ]; then echo users; else command id "$@"; fi; }
    out=$(printf '%s\n%s\n\n' "" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_not_contains "$out" "/var/lib/libvirt"
    # The QEMU user's lines, not its bare name: on Rocky that is "qemu", as in "qemu-img"
    assert_not_contains "$out" "by the $(qemu_user) user"
    assert_not_contains "$out" "$(qemu_user) cannot reach"
    assert_not_contains "$out" "libvirt group"
    assert_not_contains "$out" "did not complete"
    [ ! -e "$TMP/virsh-asked" ] || fail "virsh was asked"
    grep -qxF "DEVVM_POOL_DIR='$USER_HOME/.local/state/devvm'" "$SITE_ENV" || fail "pool: $(cat "$SITE_ENV")"
    [ -d "$USER_HOME/.local/state/devvm" ] || fail "the pool was not made"
}

# libvirt installed but not running (Rocky after dnf install, bug 4): setup writes its file
# and names the command that starts libvirt
test_setup_names_how_to_start_libvirt_that_is_not_running() {
    . "$DEVVM"
    chmod o+x "$TMP"
    rm "$SITE_ENV"
    OS_RELEASE=$TMP/os-release
    printf 'ID="rocky"\nID_LIKE="rhel centos fedora"\n' > "$OS_RELEASE"
    missing_packages() { :; }
    virsh() { echo "error: Failed to connect socket to '/var/run/libvirt/virtqemud-sock': No such file or directory" >&2; return 1; }
    out=$(printf '%s\n%s\n\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "    sudo systemctl start virtqemud.socket virtnetworkd.socket virtstoraged.socket"
    [ -f "$SITE_ENV" ] || fail "site.env was not written: $out"
}
# A complete setup ends with the next command, as install.sh and create do; after a step
# setup names first (the group libvirt, starting libvirt), as the step after it; on the
# container-only path with the backend; not with DEVVM_NEXT_HINTS=0 [uellue-bot/devvm#36]
test_a_complete_setup_ends_with_the_next_command() {
    . "$DEVVM"
    chmod o+x "$TMP"
    missing_packages() { :; }
    virsh() { :; }
    in_libvirt_group() { :; }
    rm "$SITE_ENV"
    out=$(printf '%s\n%s\nn\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_eq "$(tail -n 1 <<< "$out")" "Next: in a git checkout of your project, run: $PROG create"
    # Not in the group: joining it comes first
    in_libvirt_group() { return 1; }
    id() { if [ "${1:-}" = -nG ]; then echo users; else command id "$@"; fi; }
    rm "$SITE_ENV"
    out=$(printf '%s\n%s\nn\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "sudo usermod -aG libvirt"
    assert_eq "$(tail -n 1 <<< "$out")" "Then, in a git checkout of your project, run: $PROG create"
    # libvirt not running: starting it comes first
    in_libvirt_group() { :; }
    virsh() { echo "error: Failed to connect socket to '/var/run/libvirt/libvirt-sock': No such file or directory" >&2; return 1; }
    rm "$SITE_ENV"
    out=$(printf '%s\n%s\nn\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_contains "$out" "sudo systemctl start"
    assert_eq "$(tail -n 1 <<< "$out")" "Then, in a git checkout of your project, run: $PROG create"
    # For a tool that runs the next step itself
    virsh() { :; }
    rm "$SITE_ENV"
    out=$(printf '%s\n%s\nn\n' "$TMP/pool" "$TMP/key.pub" | DEVVM_NEXT_HINTS=0 cmd_setup 2>&1)
    assert_not_contains "$out" "$PROG create"
}

test_a_complete_setup_without_libvirt_names_the_container_backend() {
    . "$DEVVM"
    chmod o+x "$TMP"
    rm "$SITE_ENV"
    missing_packages() { echo virsh; }
    ctool() { if [ "$1" = docker ]; then return 0; else return 127; fi; }
    out=$(printf '%s\n%s\nn\n' "$TMP/pool" "$TMP/key.pub" | cmd_setup 2>&1)
    assert_eq "$(tail -n 1 <<< "$out")" "Next: in a git checkout of your project, run: $PROG create --backend docker"
}

first_run() {   # ANSWER... after the pool and the key
    chmod o+x "$TMP"
    rm "$(site)"
    setup_with "$TMP/pool" "$TMP/key.pub" "$@"
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
}

test_a_first_run_with_agent_machines_by_default() {
    first_run y egg-bot
    grep -qx "DEVVM_AGENT_DEFAULT='1'" "$(site)" || fail "no default line: $(cat "$(site)")"
    grep -B3 -x "DEVVM_AGENT_DEFAULT='1'" "$(site)" | grep -q -- --no-agent || fail "the comment does not name --no-agent"
    grep -qx "DEVVM_AGENT_ACCOUNT='egg-bot'" "$(site)" || fail "no account line: $(cat "$(site)")"
    grep -B1 -x "DEVVM_AGENT_ACCOUNT='egg-bot'" "$(site)" | grep -q '^#' || fail "no comment above the account line"
    assert_contains "$(cat "$TMP/out")" "agent machines by default"
    assert_contains "$(cat "$TMP/out")" "account"
}

test_a_first_run_with_no() {
    first_run n
    grep -qx "DEVVM_AGENT_DEFAULT='0'" "$(site)" || fail "answer n: $(cat "$(site)")"
    assert_not_contains "$(cat "$(site)")" DEVVM_AGENT_ACCOUNT=
    assert_not_contains "$(cat "$TMP/out")" "account"
}

# Enter answers yes on a first run (round 141 of Werkstatt's record, items 395 and 398)
test_a_first_run_with_an_empty_answer_makes_agent_machines_the_default() {
    first_run "" egg-bot
    assert_contains "$(cat "$TMP/out")" "agent machines by default? [Y/n]"
    grep -qx "DEVVM_AGENT_DEFAULT='1'" "$(site)" || fail "empty answer: $(cat "$(site)")"
    grep -qx "DEVVM_AGENT_ACCOUNT='egg-bot'" "$(site)" || fail "no account line: $(cat "$(site)")"
}

# The end of the input is no answer: a first setup stops there and writes nothing (review
# of uellue-bot/werkstatt#114's branch, finding 2)
test_a_first_run_stops_at_the_end_of_the_input_at_the_agent_question() {
    chmod o+x "$TMP"
    rm "$(site)"
    setup_with "$TMP/pool" "$TMP/key.pub"
    [ "$RC" != 0 ] || fail "setup went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "did not complete: the input ended at the question about agent machines"
    [ ! -e "$(site)" ] || fail "site.env was written: $(cat "$(site)")"
}

# On a later run Enter keeps what site.env says, also a no
test_a_later_run_keeps_no_on_an_empty_answer() {
    first_run n
    setup_with "" "" ""
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "agent machines by default? [y/N]"
    grep -qx "DEVVM_AGENT_DEFAULT='0'" "$(site)" || fail "empty answer: $(cat "$(site)")"
}

test_an_empty_login_writes_no_line() {
    first_run y ""
    grep -qx "DEVVM_AGENT_DEFAULT='1'" "$(site)" || fail "no default line"
    assert_not_contains "$(cat "$(site)")" DEVVM_AGENT_ACCOUNT=
}

test_a_login_devvm_cannot_use_is_refused() {
    chmod o+x "$TMP"
    rm "$(site)"
    setup_with "$TMP/pool" "$TMP/key.pub" y 'egg bot;rm'
    [ "$RC" -ne 0 ] || fail "setup took the login"
    [ ! -e "$(site)" ] || fail "site.env was written"
}

test_a_second_run_keeps_the_lines_it_does_not_ask_about() {
    chmod o+x "$TMP"
    printf '%s\n' "DEVVM_ENROL_REMOTE=https://example.org/site.git" "# a comment of mine" \
        DEVVM_AGENT_DEFAULT=0 "DEVVM_RAM_MB=1234" >> "$(site)"
    cp "$(site)" "$TMP/before"
    setup_with "" "" y ""
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    out=$(cat "$TMP/out")
    assert_not_contains "$out" overwrite
    # The pool and the key were offered as they stood
    assert_contains "$out" "[$TMP/pool]"
    assert_contains "$out" "[$TMP/key.pub]"
    assert_eq "$(diff "$TMP/before" "$(site)" | grep '^[<>]')" "< DEVVM_AGENT_DEFAULT=0
> DEVVM_AGENT_DEFAULT='1'" "the difference"
    assert_contains "$out" "Changed in $(site): DEVVM_AGENT_DEFAULT"
}

test_a_second_run_that_changes_nothing_leaves_the_file_as_it_was() {
    chmod o+x "$TMP"
    printf '%s\n' "DEVVM_ENROL_REMOTE=https://example.org/site.git" DEVVM_AGENT_DEFAULT=1 \
        DEVVM_AGENT_ACCOUNT=egg-bot DEVVM_SSH_FORWARD_AGENT=1 >> "$(site)"
    printf 'no line end at the end' >> "$(site)"
    cp -p "$(site)" "$TMP/before"
    setup_with "" "" "" ""
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    cmp "$TMP/before" "$(site)" || fail "site.env changed: $(diff "$TMP/before" "$(site)")"
    assert_contains "$(cat "$TMP/out")" "Nothing changed in $(site)"
    assert_not_contains "$(cat "$TMP/out")" overwrite
    assert_contains "$(cat "$TMP/out")" "[egg-bot]"
}

test_a_second_run_of_a_file_without_the_line_adds_nothing_for_no() {
    chmod o+x "$TMP"
    cp "$(site)" "$TMP/before"
    setup_with "" "" ""
    cmp "$TMP/before" "$(site)" || fail "site.env changed: $(diff "$TMP/before" "$(site)")"
}

test_after_no_the_account_is_not_asked_and_its_line_is_kept() {
    chmod o+x "$TMP"
    printf '%s\n' DEVVM_AGENT_DEFAULT=1 DEVVM_AGENT_ACCOUNT=egg-bot >> "$(site)"
    setup_with "" "" n
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    grep -qx DEVVM_AGENT_ACCOUNT=egg-bot "$(site)" || fail "the account line is gone"
    grep -qx "DEVVM_AGENT_DEFAULT='0'" "$(site)" || fail "the default was not changed"
    assert_not_contains "$(cat "$TMP/out")" "Login of"
}

test_agent_forwarding_is_not_asked() {
    first_run y egg-bot
    assert_not_contains "$(cat "$TMP/out")" FORWARD
    if grep -q '^DEVVM_SSH_FORWARD_AGENT=' "$(site)"; then fail "a forwarding line was written"; fi
}

test_an_answer_that_is_neither_yes_nor_no_is_refused() {
    chmod o+x "$TMP"
    cp "$(site)" "$TMP/before"
    setup_with "" "" maybe
    [ "$RC" -ne 0 ] || fail "setup took: maybe"
    cmp "$TMP/before" "$(site)" || fail "site.env changed"
}

# An answer becomes a line that site.env runs when it is sourced, in single quotes: a
# quote, whitespace, a control character or a relative path is refused with what to do,
# and nothing is written
test_a_path_setup_cannot_write_is_refused() {
    chmod o+x "$TMP"
    cp "$(site)" "$TMP/before"
    local a
    for a in "$TMP/po'ol" "$TMP/po ol" "$TMP/po"$'\t'"ol" "$TMP/po"$'\001'"ol" relative/pool; do
        setup_with "$a" "" ""
        [ "$RC" -ne 0 ] || fail "setup took the pool [$a]"
        assert_contains "$(cat "$TMP/out")" "Nothing was written"
        assert_contains "$(cat "$TMP/out")" "type an absolute path"
        setup_with "" "$a" ""
        [ "$RC" -ne 0 ] || fail "setup took the key [$a]"
    done
    cmp "$TMP/before" "$(site)" || fail "site.env changed: $(diff "$TMP/before" "$(site)")"
}

# Other characters are written in single quotes, where they do nothing when site.env is
# sourced
test_a_path_with_shell_characters_does_not_run() {
    chmod o+x "$TMP"
    local a
    for a in "$TMP/pool;touch\${IFS}$TMP/pwned" "$TMP/po\$(touch\${IFS}$TMP/pwned)ol"; do
        setup_with "$a" "" ""
        assert_eq "$RC" 0 "status of setup with the pool [$a]: $(cat "$TMP/out")"
        (. "$(site)"; assert_eq "$DEVVM_POOL_DIR" "$a" "the pool as written")
        [ ! -e "$TMP/pwned" ] || fail "an answer ran"
    done
}

# A value that is not changed is not checked again: it stands in site.env already
# (review of 2026-12-03: a pool under a folder with an @ in its name was refused with
# every offer accepted)
test_an_unchanged_path_is_not_checked_again() {
    chmod o+x "$TMP"
    mkdir -p "$TMP/user@example.org"
    echo "DEVVM_POOL_DIR='$TMP/user@example.org/pool'" >> "$(site)"
    cp "$(site)" "$TMP/before"
    setup_with "" "" ""
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    cmp "$TMP/before" "$(site)" || fail "site.env changed: $(diff "$TMP/before" "$(site)")"
    assert_contains "$(cat "$TMP/out")" "Nothing changed"
}

# The refusal names the answer, as printable text (review of 2026-12-03: the functions
# for that were defined after setup ran: "fit: command not found")
test_the_refusal_of_a_path_names_it() {
    chmod o+x "$TMP"
    setup_with "$TMP/po ol"$'\033'"[2J" "" ""
    [ "$RC" -ne 0 ] || fail "setup took the pool"
    assert_not_contains "$(cat "$TMP/out")" "command not found"
    assert_contains "$(cat "$TMP/out")" "not: $TMP/po ol?[2J. Nothing was written"
}

test_the_answers_are_written_quoted() {
    first_run y egg-bot
    grep -qx "DEVVM_POOL_DIR='$TMP/pool'" "$(site)" || fail "pool: $(cat "$(site)")"
    grep -qx "DEVVM_SSH_PUBKEY_FILE='$TMP/key.pub'" "$(site)" || fail "key: $(cat "$(site)")"
    grep -qx "DEVVM_AGENT_ACCOUNT='egg-bot'" "$(site)" || fail "account: $(cat "$(site)")"
    setup_with "" "" "" other-bot
    assert_eq "$RC" 0 "status of setup: $(cat "$TMP/out")"
    grep -qx "DEVVM_AGENT_ACCOUNT='other-bot'" "$(site)" || fail "changed account: $(cat "$(site)")"
}

# A copy of site.env that fails stops setup by its own check, also without errexit:
# the lines it does not ask about are not lost
test_a_failed_copy_of_site_env_loses_no_line() {
    . "$DEVVM"
    chmod o+x "$TMP"
    echo "DEVVM_RAM_MB=1234" >> "$(site)"
    cp "$(site)" "$TMP/before"
    cp() { echo "cp: stub" >&2; return 1; }
    printf '%s\n' "" "" y "" > "$TMP/answers"
    assert_fails cmd_setup < "$TMP/answers"
    unset -f cp
    cmp "$TMP/before" "$(site)" || fail "site.env changed: $(diff "$TMP/before" "$(site)")"
}

test_a_link_at_site_env_is_refused() {
    chmod o+x "$TMP"
    mkdir "$TMP/dotfiles"
    mv "$(site)" "$TMP/dotfiles/site.env"
    ln -s "$TMP/dotfiles/site.env" "$(site)"
    cp "$TMP/dotfiles/site.env" "$TMP/before"
    setup_with "" "" y egg-bot
    [ "$RC" -ne 0 ] || fail "setup wrote through or over the link: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "is a link"
    [ -L "$(site)" ] || fail "the link was replaced"
    cmp "$TMP/before" "$TMP/dotfiles/site.env" || fail "the link's target changed"
}

# A fresh machine has no key: setup says so before the question and names the way out;
# the stop says plainly that setup did not complete, why, and what to do
# (uellue-bot/devvm#18: Enter led to "Cannot read " with an empty path)
test_no_key_found_is_said_before_the_question_and_stops_plainly() {
    chmod o+x "$TMP"
    rm "$(site)"
    setup_with "$TMP/pool" "" n
    [ "$RC" -ne 0 ] || fail "setup went on without a key: $(cat "$TMP/out")"
    [ ! -e "$(site)" ] || fail "site.env was written"
    local notice prompt
    notice=$(grep -n "No public key found" "$TMP/out" | head -n 1 | cut -d: -f1)
    prompt=$(grep -n "Public key that may log in" "$TMP/out" | head -n 1 | cut -d: -f1)
    if [ -z "$notice" ] || [ -z "$prompt" ] || [ "$notice" -ge "$prompt" ]; then
        fail "no notice before the question: $(cat "$TMP/out")"
    fi
    assert_contains "$(head -n "$prompt" "$TMP/out")" "ssh-keygen -t ed25519"
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete: no public key was given. Nothing was written."
    assert_contains "$(tail -n 3 "$TMP/out")" "ssh-keygen -t ed25519"
    assert_contains "$(tail -n 3 "$TMP/out")" "devvm setup"
    if grep -qx "Cannot read *" "$TMP/out"; then fail "the old stop: $(cat "$TMP/out")"; fi
}

test_a_key_that_cannot_be_read_stops_plainly() {
    chmod o+x "$TMP"
    rm "$(site)"
    setup_with "$TMP/pool" "$TMP/missing.pub" n
    [ "$RC" -ne 0 ] || fail "setup took a missing key"
    [ ! -e "$(site)" ] || fail "site.env was written"
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete: cannot read the public key $TMP/missing.pub. Nothing was written."
    assert_contains "$(cat "$TMP/out")" "ssh-keygen -t ed25519"
}

# The pool folder that cannot be made: the same plain stop, with the command to make it
test_a_pool_that_cannot_be_made_stops_plainly() {
    [ "$(id -u)" != 0 ] || skip "root can make the folder"
    chmod o+x "$TMP"
    mkdir -m 500 "$TMP/locked"
    rm "$(site)"
    setup_with "$TMP/locked/pool" "$TMP/key.pub" n
    [ "$RC" -ne 0 ] || fail "setup made the pool"
    [ ! -e "$(site)" ] || fail "site.env was written"
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete: cannot create the pool folder $TMP/locked/pool as $(id -un). Nothing was written."
    assert_contains "$(cat "$TMP/out")" "sudo install -d -o $(id -un) $TMP/locked/pool"
    assert_contains "$(cat "$TMP/out")" "then run: devvm setup"
}

# A pool folder that exists but that the user cannot write to (one of libvirt's, owned by
# root) stops setup, not create at its first write [uellue-bot/devvm#35]
test_an_existing_pool_the_user_cannot_write_to_stops_plainly() {
    [ "$(id -u)" != 0 ] || skip "root can write to the folder"
    chmod o+x "$TMP"
    mkdir -p "$TMP/pool"
    chmod 555 "$TMP/pool"
    rm "$(site)"
    setup_with "$TMP/pool" "$TMP/key.pub" n
    [ "$RC" -ne 0 ] || fail "setup took the pool: $(cat "$TMP/out")"
    [ ! -e "$(site)" ] || fail "site.env was written"
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete: the pool folder $TMP/pool exists, but $(id -un) cannot write to it. Nothing was written."
    assert_contains "$(cat "$TMP/out")" "base images, VM disks and SSH host keys"
    assert_contains "$(cat "$TMP/out")" "    sudo chown $(id -un) $TMP/pool"
    assert_contains "$(cat "$TMP/out")" "or run devvm setup again and type another folder."
    # Write without search is no use either
    chmod 666 "$TMP/pool"
    setup_with "$TMP/pool" "$TMP/key.pub" n
    [ "$RC" -ne 0 ] || fail "setup took a pool it cannot search: $(cat "$TMP/out")"
    chmod 755 "$TMP/pool"
}

# Every other stop of setup says the same
test_every_stop_of_setup_says_it_did_not_complete() {
    chmod o+x "$TMP"
    setup_with "" "" maybe
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete:"
    setup_with "" "" y 'egg bot'
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete:"
    setup_with relative/pool "" ""
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete:"
    mv "$(site)" "$TMP/site.env"
    ln -s "$TMP/site.env" "$(site)"
    setup_with "" "" ""
    assert_contains "$(cat "$TMP/out")" "devvm setup did not complete:"
}

run_tests
