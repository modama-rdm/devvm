#!/bin/bash
# Which private key ssh offers: the one beside DEVVM_SSH_PUBKEY_FILE, also when it is not
# in ~/.ssh and no agent holds it. ssh is replaced by a stub that prints its arguments.
# shellcheck disable=SC1090,SC2030,SC2031,SC2034,SC2094,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

stub_ssh() {
    require_ip() { echo 192.0.2.1; }
    # -G is the probe of vm_ssh: a configuration that forwards nothing
    ssh() { case " $* " in *" -G "*) printf 'forwardagent no\nforwardx11 no\npermitlocalcommand no\n' ;; *) printf '%s\n' "$*" ;; esac; }
    mkdir -p "$DEVVM_POOL_DIR"
    : > "$KNOWN_HOSTS"
}

test_ssh_is_given_the_private_key_beside_the_public_one() {
    . "$DEVVM"
    stub_ssh
    assert_contains "$(vm_ssh true)" "-i $TMP/key "
    assert_contains "$SSH_OPTS" "-i $TMP/key"   # vm_git passes them to git's ssh
}

test_ssh_without_a_private_key_beside_the_public_one_names_the_cause() {
    rm "$TMP/key"
    . "$DEVVM"
    stub_ssh
    assert_not_contains "$(vm_ssh true)" " -i "
    vm_ssh() { echo "devvm@192.0.2.1: Permission denied (publickey)." >&2; return 255; }
    sleep() { :; }
    out=$(probe_ssh 1 2>&1)
    assert_contains "$out" "$TMP/key"
    assert_contains "$out" ".ssh folder"
    assert_contains "$out" "ssh-agent"
}

test_a_key_path_with_whitespace_is_refused() {
    mkdir "$TMP/my keys"
    mv "$TMP/key" "$TMP/key.pub" "$TMP/my keys/"
    echo "DEVVM_SSH_PUBKEY_FILE=\"$TMP/my keys/key.pub\"" >> "$HOME/.config/devvm/site.env"
    set +e
    ( . "$DEVVM" ) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected devvm to refuse the path"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SSH_PUBKEY_FILE must be a path without whitespace"
}

test_a_public_key_without_the_pub_suffix_says_so() {
    mv "$TMP/key.pub" "$TMP/pubkey"
    echo "DEVVM_SSH_PUBKEY_FILE=$TMP/pubkey" >> "$HOME/.config/devvm/site.env"
    . "$DEVVM"
    vm_ssh() { echo "Permission denied (publickey)." >&2; return 255; }
    sleep() { :; }
    out=$(probe_ssh 1 2>&1)
    assert_contains "$out" "must end in .pub"
}

run_tests
