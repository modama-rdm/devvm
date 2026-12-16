#!/bin/bash
# Further public keys that may log in to a machine, beside DEVVM_SSH_PUBKEY_FILE's
# (DEVVM_SSH_EXTRA_PUBKEYS_FILE, modama-rdm/devvm#24): from site.env or the environment only,
# never from a project's config.env; the file holds public keys only.
# shellcheck disable=SC1090,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

set_site() { echo "$1" >> "$HOME/.config/devvm/site.env"; }

# A key pair without passphrase at FILE (FILE and FILE.pub), with COMMENT
make_key() {   # FILE COMMENT
    ssh-keygen -q -t ed25519 -N '' -C "$2" -f "$1"
}

# user-data as create writes it, to $TMP/user-data
make_user_data() {
    [ -f "$HOSTKEY" ] || ssh-keygen -q -t ed25519 -N '' -C "host key" -f "$HOSTKEY"
    plan_mounts
    { render "$ROOT/cloud-init/user-data.tmpl"; user_data_extra; } > "$TMP/user-data"
}

# The keys of the user in $TMP/user-data, one per line
authorized_keys() {
    python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); print("\n".join(d["users"][0]["ssh_authorized_keys"]))' \
        "$TMP/user-data"
}

test_without_the_setting_only_the_main_key() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub")"
}

test_keys_from_site_env_are_authorized_after_the_main_key() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/laptop" "laptop it's mine"
    make_key "$TMP/a" a
    make_key "$TMP/b" b
    cat "$TMP/laptop.pub" "$TMP/a.pub" "$TMP/b.pub" > "$TMP/extra_keys"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/extra_keys"
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub" "$TMP/laptop.pub" "$TMP/a.pub" "$TMP/b.pub")"
    assert_not_contains "$(cat "$TMP/user-data")" "@SSH_"
}

# As sshd does in authorized_keys (item 215): blank lines, also of spaces and tabs, and
# lines starting with # after spaces and tabs are skipped
test_blank_and_comment_lines_are_skipped() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/a" a
    make_key "$TMP/b" b
    { echo "# two keys"; cat "$TMP/a.pub"; echo; printf ' \t\n'; printf '  \t# b: %s\n' "$(cat "$TMP/b.pub")"
      cat "$TMP/b.pub"; } > "$TMP/extra_keys"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/extra_keys"
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub" "$TMP/a.pub" "$TMP/b.pub")"
}

# One file rather than a list of paths, so that a path may hold spaces (item 215)
test_a_path_with_spaces_is_read() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/laptop" laptop
    mkdir "$TMP/my keys"
    cp "$TMP/laptop.pub" "$TMP/my keys/extra keys"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=\"$TMP/my keys/extra keys\""
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub" "$TMP/laptop.pub")"
    assert_contains "$(print_extra_pubkeys)" "(from $TMP/my keys/extra keys)"
}

# The list of paths of the unreleased branch: create says the new name, and uses none
test_the_earlier_name_is_named_and_not_used() {
    make_key "$TMP/laptop" laptop
    set_site "DEVVM_SSH_EXTRA_PUBKEYS=$TMP/laptop.pub"
    . "$DEVVM"
    check_login_keys 2> "$TMP/out"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SSH_EXTRA_PUBKEYS: it is now DEVVM_SSH_EXTRA_PUBKEYS_FILE"
    assert_eq "${#LOGIN_KEYS[@]}" 1
}

test_keys_from_the_environment_are_authorized() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/laptop" laptop
    export DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/laptop.pub
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub" "$TMP/laptop.pub")"
}

test_a_container_gets_the_keys_too() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/laptop" laptop
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/laptop.pub"
    . "$DEVVM"
    [ -f "$HOSTKEY" ] || ssh-keygen -q -t ed25519 -N '' -C "host key" -f "$HOSTKEY"
    plan_mounts
    container_user_data > "$TMP/user-data"
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub" "$TMP/laptop.pub")"
}

# A checkout's .devvm/ may come from anyone who can push to the project: it names no key
# that may log in
test_a_projects_config_env_cannot_add_keys() {
    make_key "$TMP/stranger" stranger
    mkdir .devvm
    echo "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/stranger.pub" > .devvm/config.env
    . "$DEVVM"
    assert_eq "$DEVVM_SSH_EXTRA_PUBKEYS_FILE" ""
    assert_not_contains "$(render "$ROOT/cloud-init/user-data.tmpl")" stranger
    assert_contains "$LOGIN_KEYS_IGNORED" "devvm ignored DEVVM_SSH_EXTRA_PUBKEYS_FILE from $TMP/repo/.devvm/config.env"
}

# Nor the main key, whose first key goes into the machine and whose private key ssh
# uses (uellue-bot/devvm#41)
test_a_projects_config_env_cannot_choose_the_main_key() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/stranger" stranger
    mkdir .devvm
    echo "DEVVM_SSH_PUBKEY_FILE=$TMP/stranger.pub" > .devvm/config.env
    . "$DEVVM"
    assert_eq "$DEVVM_SSH_PUBKEY_FILE" "$TMP/key.pub"
    assert_contains "$SSH_OPTS " "-i $TMP/key "
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/key.pub")"
    assert_contains "$LOGIN_KEYS_IGNORED" "devvm ignored DEVVM_SSH_PUBKEY_FILE from $TMP/repo/.devvm/config.env"
}

test_the_main_key_from_the_environment_counts() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    make_key "$TMP/other" other
    export DEVVM_SSH_PUBKEY_FILE=$TMP/other.pub
    . "$DEVVM"
    make_user_data
    assert_eq "$(authorized_keys)" "$(cat "$TMP/other.pub")"
    assert_eq "$LOGIN_KEYS_IGNORED" ""
}

test_a_private_key_as_the_main_key_is_refused() {
    make_key "$TMP/plain" plain
    set_site "DEVVM_SSH_PUBKEY_FILE=$TMP/plain"
    . "$DEVVM"
    assert_fails read_login_keys
    assert_contains "$(cat "$TMP/out")" "$TMP/plain holds a private key"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SSH_PUBKEY_FILE"
    assert_not_contains "$(cat "$TMP/out")" "$(sed -n 2p "$TMP/plain")"
}

# A failing read of the keys makes render fail, so that no user-data without the user's
# keys is written
test_render_fails_without_the_keys() {
    set_site "DEVVM_SSH_PUBKEY_FILE=$TMP/missing.pub"
    . "$DEVVM"
    assert_fails render "$ROOT/cloud-init/user-data.tmpl"
    assert_fails container_user_data
}

test_a_projects_config_env_cannot_replace_the_sites_keys() {
    make_key "$TMP/laptop" laptop
    make_key "$TMP/stranger" stranger
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/laptop.pub"
    mkdir .devvm
    echo "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/stranger.pub" > .devvm/config.env
    . "$DEVVM"
    assert_eq "$DEVVM_SSH_EXTRA_PUBKEYS_FILE" "$TMP/laptop.pub"
}

test_create_lists_the_further_keys() {
    make_key "$TMP/laptop" "laptop key"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/laptop.pub"
    . "$DEVVM"
    out=$(print_extra_pubkeys)
    assert_contains "$out" "  lets log in as well: "
    assert_contains "$out" "$(ssh-keygen -l -f "$TMP/laptop.pub" | cut -d' ' -f2)"
    assert_contains "$out" "laptop key"
    assert_contains "$out" "(from $TMP/laptop.pub)"
}

test_create_lists_nothing_without_the_setting() {
    . "$DEVVM"
    assert_eq "$(print_extra_pubkeys)" ""
}

# Each refusal names the file and where the setting is; it never prints a private key
refused() {   # TEXT: read_login_keys fails and says TEXT
    local text=$1
    # devvm is sourced without arguments: with TEXT as $1 it would take it for a command
    # and, without libvirt (as on CI's runner), stop at its prerequisites
    set --
    . "$DEVVM"
    assert_fails read_login_keys
    assert_contains "$(cat "$TMP/out")" "$text"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SSH_EXTRA_PUBKEYS_FILE"
}

test_a_private_key_is_refused() {
    make_key "$TMP/laptop" laptop
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/laptop"
    refused "$TMP/laptop holds a private key"
    assert_not_contains "$(cat "$TMP/out")" "$(sed -n 2p "$TMP/laptop")"
}

test_a_file_that_holds_no_key_is_refused() {
    echo "hello world" > "$TMP/notakey.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/notakey.pub"
    refused "$TMP/notakey.pub, line 1, is not a public key"
}

test_a_damaged_key_is_refused() {
    echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA laptop" > "$TMP/damaged.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/damaged.pub"
    refused "$TMP/damaged.pub, line 1, is not a public key"
}

# Options such as command="..." belong to authorized_keys, not to a key file
test_a_line_with_options_is_refused() {
    make_key "$TMP/laptop" laptop
    echo "command=\"true\" $(cat "$TMP/laptop.pub")" > "$TMP/opts.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/opts.pub"
    refused "$TMP/opts.pub, line 1, is not a public key"
}

# A control character in the comment (here ESC) would make the user-data invalid YAML,
# and cloud-init would then make no user at all
test_a_control_character_in_a_key_is_refused() {
    make_key "$TMP/laptop" laptop
    printf '%s\033[31m\n' "$(cat "$TMP/laptop.pub")" > "$TMP/esc.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/esc.pub"
    refused "$TMP/esc.pub, line 1, holds a control character"
}

test_a_delete_character_in_a_key_is_refused() {
    make_key "$TMP/laptop" laptop
    printf '%s\177\n' "$(cat "$TMP/laptop.pub")" > "$TMP/del.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/del.pub"
    refused "$TMP/del.pub, line 1, holds a control character"
}

# A FIFO would block the read, /dev/zero never end
test_a_fifo_is_refused() {
    mkfifo "$TMP/fifo.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/fifo.pub"
    refused "$TMP/fifo.pub is not a regular file"
}

test_a_device_is_refused() {
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=/dev/zero"
    refused "/dev/zero is not a regular file"
}

test_a_file_larger_than_64_kib_is_refused() {
    make_key "$TMP/laptop" laptop
    { cat "$TMP/laptop.pub"; head -c 70000 /dev/zero | tr '\0' '#'; echo; } > "$TMP/big.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/big.pub"
    refused "$TMP/big.pub is larger than 64 KiB"
}

test_an_empty_file_is_refused() {
    : > "$TMP/empty.pub"
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/empty.pub"
    refused "$TMP/empty.pub holds no public key"
}

test_a_missing_file_is_refused() {
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/missing.pub"
    refused "Cannot read $TMP/missing.pub"
}

test_a_relative_path_is_refused() {
    make_key "$TMP/repo/laptop" laptop
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=laptop.pub"
    refused "takes the absolute path"
}

test_the_setting_names_where_it_is_set() {
    set_site "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/missing.pub"
    refused "(set in $HOME/.config/devvm/site.env)"
    export DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/missing.pub
    refused "(set in the environment)"
}

run_tests
