#!/bin/bash
# setup-dev's parts in an ordinary VM (uellue-bot/devvm#39, candidate A; modama-rdm/devvm#16):
# --parts LIST and DEVVM_SETUP_DEV_PARTS, the set they give, the line that says it, what
# the host sends to guest/setup-dev.sh, and what that script skips. The VM is a stub; the
# guest script runs here with stubs for every program it calls.
# shellcheck disable=SC1090,SC2016,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

ALL="git,screenshots,claude,kaizen,mattpocock,openspec"

# The set for the variable's list and the option's list, or the error
parts() {   # VARIABLE_LIST OPTION_LIST
    setup_dev_parts "$1" "$2"
    echo "$SETUP_DEV_SET"
}

test_no_list_gives_every_part() {
    . "$DEVVM"
    assert_eq "$(parts '' '')" "$ALL"
}

test_an_unsigned_name_means_only_these() {
    . "$DEVVM"
    assert_eq "$(parts '' git)" git
    assert_eq "$(parts '' git,openspec)" git,openspec
}

test_a_minus_removes_from_the_default() {
    . "$DEVVM"
    assert_eq "$(parts '' -screenshots)" "git,claude,kaizen,mattpocock,openspec"
}

test_default_and_all_name_the_sets() {
    . "$DEVVM"
    assert_eq "$(parts '' default)" "$ALL"
    assert_eq "$(parts '' all)" "$ALL"
    assert_eq "$(parts '' -all,+git)" git
}

test_removing_claude_removes_its_plugins_and_says_so() {
    . "$DEVVM"
    setup_dev_parts '' -claude
    assert_eq "$SETUP_DEV_SET" "git,screenshots,openspec"
    assert_contains "$SETUP_DEV_NOTES" "kaizen and mattpocock need claude: left out with it"
}

test_naming_a_plugin_adds_claude_and_says_so() {
    . "$DEVVM"
    setup_dev_parts '' kaizen
    assert_eq "$SETUP_DEV_SET" "claude,kaizen"
    assert_contains "$SETUP_DEV_NOTES" "kaizen needs claude: installed with it"
}

test_the_option_adds_claude_back_for_a_plugin() {
    . "$DEVVM"
    setup_dev_parts -claude +kaizen
    assert_eq "$SETUP_DEV_SET" "git,screenshots,claude,kaizen,openspec"
    # The notes describe the final set only (review of the branch): claude is installed
    assert_eq "$SETUP_DEV_NOTES" "setup-dev: kaizen needs claude: installed with it."$'\n'
}

test_a_plugin_and_minus_claude_in_one_list_stop() {
    . "$DEVVM"
    assert_fails setup_dev_parts '' kaizen,-claude
    assert_eq "$(cat "$TMP/out")" "setup-dev: kaizen needs claude, which the list removes. Nothing was installed."
    assert_fails setup_dev_parts '' -claude,+mattpocock
    assert_contains "$(cat "$TMP/out")" "mattpocock needs claude, which the list removes"
}

test_an_unknown_name_lists_the_parts() {
    . "$DEVVM"
    assert_fails setup_dev_parts '' -screenshot
    assert_eq "$(cat "$TMP/out")" "Unknown part for setup-dev: \"screenshot\" (the parts: git, screenshots, claude, kaizen, mattpocock, openspec; and default, all)"
    assert_fails setup_dev_parts 'egg' ''
    assert_contains "$(cat "$TMP/out")" "Unknown part for setup-dev: \"egg\""
}

# Review of the branch: "git, claude" failed with an invisible space before claude
test_spaces_around_a_name_are_ignored() {
    . "$DEVVM"
    assert_eq "$(parts '' 'git, claude')" git,claude
    assert_eq "$(parts ' -openspec ,' ' -claude ')" "git,screenshots"
}

# Review of the branch: read reads one line, so a newline dropped the rest of the list
# while the printed source showed all of it
test_a_newline_in_the_variable_is_refused() {
    . "$DEVVM"
    assert_fails setup_dev_parts $'-openspec\n-claude' ''
    assert_eq "$(cat "$TMP/out")" "setup-dev: DEVVM_SETUP_DEV_PARTS holds a newline or another control character; write the parts on one line, separated by commas. Nothing was installed."
    assert_fails setup_dev_parts '' $'git\tclaude'
    assert_contains "$(cat "$TMP/out")" "setup-dev: --parts holds a newline or another control character"
}

test_the_option_is_read_after_the_variable() {
    . "$DEVVM"
    assert_eq "$(parts -openspec -screenshots)" "git,claude,kaizen,mattpocock"
    # An unsigned name starts again from nothing, whatever the variable set
    assert_eq "$(parts -openspec git)" git
}

test_a_project_can_extend_an_empty_variable() {
    . "$DEVVM"
    assert_eq "$(parts ',-openspec' '')" "git,screenshots,claude,kaizen,mattpocock"
}

# --- cmd_setup_dev in an ordinary VM: the line before anything, and what it sends

# An ordinary VM; vm_run records its arguments and standard input. devvm sourced in a
# function re-applies the environment as locals of that function: a test that sets a
# variable in the environment sources devvm itself, then calls vm_stubs.
ordinary_vm() {
    . "$DEVVM" "$@"
    vm_stubs
}
vm_stubs() {
    require_vm() { :; }
    virsh() { [ "$1" != -c ] || shift 2; [ "$1" != list ] || echo "$DEVVM_VM_NAME"; [ "$1" != metadata ] || { echo "error: metadata not found: Requested metadata element is not present" >&2; return 1; }; }
    vm_run() { echo "STUB vm_run $*"; cat > "$TMP/stdin"; }
}

test_setup_dev_says_the_set_before_it_installs() {
    ordinary_vm
    out=$(cmd_setup_dev --parts -screenshots 2>&1) || fail "setup-dev: $out"
    first=$(head -n 1 <<< "$out")
    assert_eq "$first" "setup-dev installs: git, claude, kaizen, mattpocock, openspec (not: screenshots; from --parts -screenshots)"
    assert_contains "$out" "STUB vm_run $HERE/guest/setup-dev.sh"
    assert_contains "$out" "--parts git,claude,kaizen,mattpocock,openspec"
    echo "$out" > "$TMP/printed"
}

test_setup_dev_without_a_list_says_the_default() {
    ordinary_vm
    out=$(cmd_setup_dev 2>&1) || fail "setup-dev: $out"
    assert_eq "$(head -n 1 <<< "$out")" "setup-dev installs: git, screenshots, claude, kaizen, mattpocock, openspec (the default)"
    assert_contains "$out" "--parts $ALL"
    assert_contains "$out" "then: claude"
}

test_setup_dev_names_the_file_of_the_variable() {
    echo "DEVVM_SETUP_DEV_PARTS=git" >> "$HOME/.config/devvm/site.env"
    ordinary_vm
    out=$(cmd_setup_dev 2>&1) || fail "setup-dev: $out"
    assert_eq "$(head -n 1 <<< "$out")" "setup-dev installs: git (not: screenshots, claude, kaizen, mattpocock, openspec; from DEVVM_SETUP_DEV_PARTS=git in $HOME/.config/devvm/site.env)"
}

test_setup_dev_names_the_variable_and_the_option() {
    export DEVVM_SETUP_DEV_PARTS=-openspec
    . "$DEVVM"
    vm_stubs
    out=$(cmd_setup_dev --parts -claude 2>&1) || fail "setup-dev: $out"
    assert_contains "$(head -n 1 <<< "$out")" "(not: claude, kaizen, mattpocock, openspec; from DEVVM_SETUP_DEV_PARTS=-openspec in the environment, then --parts -claude)"
    assert_contains "$out" "setup-dev: kaizen and mattpocock need claude: left out with it."
}

test_setup_dev_stops_before_anything_on_a_contradiction() {
    ordinary_vm
    assert_fails cmd_setup_dev --parts kaizen,-claude
    assert_contains "$(cat "$TMP/out")" "Nothing was installed."
    assert_not_contains "$(cat "$TMP/out")" "STUB vm_run"
}

test_setup_dev_parts_needs_a_list() {
    ordinary_vm
    assert_fails cmd_setup_dev --parts
    assert_contains "$(cat "$TMP/out")" "--parts needs a list"
}

test_without_claude_no_token_is_sent_and_no_claude_named() {
    echo secret > "$TMP/token"
    chmod 600 "$TMP/token"
    ordinary_vm
    DEVVM_CLAUDE_TOKEN_FILE=$TMP/token
    out=$(cmd_setup_dev --parts git 2>&1) || fail "setup-dev: $out"
    assert_not_contains "$out" "--claude-token-stdin"
    assert_not_contains "$out" "then: claude"
    assert_not_contains "$out" "first start of claude"
    [ ! -s "$TMP/stdin" ] || fail "sent on stdin: $(cat "$TMP/stdin")"
    # ... and says so (review of the branch)
    assert_contains "$out" "setup-dev: the token of DEVVM_CLAUDE_TOKEN_FILE is not sent: claude is not among the parts."
}

test_with_claude_the_token_is_sent() {
    echo secret > "$TMP/token"
    chmod 600 "$TMP/token"
    ordinary_vm
    DEVVM_CLAUDE_TOKEN_FILE=$TMP/token
    out=$(cmd_setup_dev --parts claude 2>&1) || fail "setup-dev: $out"
    assert_contains "$out" "--parts claude --claude-token-stdin"
    assert_eq "$(cat "$TMP/stdin")" secret
}

test_nothing_to_install_runs_nothing() {
    ordinary_vm
    out=$(cmd_setup_dev --parts -all 2>&1) || fail "setup-dev: $out"
    assert_eq "$out" "setup-dev installs nothing (from --parts -all)"
}

# --- guest/setup-dev.sh: the parts it is not given are skipped

# Every program the script calls is a stub that logs its call to $TMP/calls; the tools in
# ~/.local/bin are there already, and every package and plugin is installed
guest_stubs() {
    local b
    mkdir -p "$TMP/bin" "$HOME/.local/bin"
    for b in git dpkg rpm curl sudo dnf crb npm; do
        printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\n' "$b" "$TMP" > "$TMP/bin/$b"
    done
    for b in claude node openspec; do
        printf '#!/bin/bash\necho "%s $*" >> "%s/calls"\n[ "$*" != "plugin list" ] || echo "kaizen@uellue mattpocock-skills@mattpocock"\n' \
            "$b" "$TMP" > "$HOME/.local/bin/$b"
    done
    chmod +x "$TMP/bin"/* "$HOME/.local/bin"/*
    : > "$TMP/calls"
}

guest() {   # ARGS of the script
    PATH=$TMP/bin:$PATH bash "$ROOT/guest/setup-dev.sh" "$@" > "$TMP/guest.out" 2>&1 < /dev/null ||
        fail "the guest script: $(cat "$TMP/guest.out")"
}

test_the_guest_script_without_parts_does_everything() {
    guest_stubs
    guest Name name@example.invalid
    calls=$(cat "$TMP/calls")
    assert_contains "$calls" "git config --global user.name Name"
    grep -Eq '^(dpkg|rpm) ' "$TMP/calls" || fail "no package check: $calls"
    assert_contains "$calls" "claude --version"
    assert_contains "$calls" "node --version"
    assert_contains "$calls" "openspec --version"
    assert_contains "$(cat "$HOME/.bashrc")" "export PATH="
    assert_contains "$(cat "$HOME/.bashrc")" "OPENSPEC_TELEMETRY=0"
}

test_the_guest_script_with_git_only_sets_the_identity() {
    guest_stubs
    guest Name name@example.invalid --parts git
    assert_eq "$(cat "$TMP/calls")" "git config --global user.name Name
git config --global user.email name@example.invalid"
    [ ! -e "$HOME/.bashrc" ] || fail ".bashrc written: $(cat "$HOME/.bashrc")"
}

test_the_guest_script_skips_the_parts_not_given() {
    guest_stubs
    guest Name name@example.invalid --parts screenshots,openspec
    calls=$(cat "$TMP/calls")
    assert_not_contains "$calls" "git "
    assert_not_contains "$calls" "claude"
    grep -Eq '^(dpkg|rpm) ' "$TMP/calls" || fail "no package check: $calls"
    assert_contains "$calls" "openspec --version"
    # openspec installs into ~/.local/bin: the PATH line comes with it
    assert_contains "$(cat "$HOME/.bashrc")" "export PATH="
}

test_the_guest_script_with_claude_and_not_its_plugins() {
    guest_stubs
    guest Name name@example.invalid --parts claude
    calls=$(cat "$TMP/calls")
    assert_contains "$calls" "claude --version"
    assert_not_contains "$calls" "plugin"
    assert_not_contains "$calls" "node"
    assert_not_contains "$(cat "$HOME/.bashrc")" "OPENSPEC_TELEMETRY"
}

test_the_guest_script_takes_the_token_with_claude() {
    guest_stubs
    PATH=$TMP/bin:$PATH bash "$ROOT/guest/setup-dev.sh" Name name@example.invalid --parts claude --claude-token-stdin \
        <<< "tok" > "$TMP/guest.out" 2>&1 || fail "the guest script: $(cat "$TMP/guest.out")"
    assert_eq "$(cat "$HOME/.config/devvm/claude-oauth-token")" tok
}

run_tests
