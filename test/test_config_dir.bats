#!/usr/bin/env bats
#
# ccs must act on the same store Claude Code uses when CLAUDE_CONFIG_DIR is set:
# <dir>/.claude.json, <dir>/settings.json, <dir>/.credentials.json (Linux) and,
# on macOS, the Keychain item "Claude Code-credentials-<sha256(dir)[:8]>".

load test_helper

setup() {
    setup_test_env
    CCD="$TEST_HOME/custom-claude"
    mkdir -p "$CCD"
}

teardown() {
    teardown_test_env
}

sha8() { printf '%s' "$1" | shasum -a 256 2>/dev/null | cut -c1-8 || printf '%s' "$1" | sha256sum | cut -c1-8; }

# Log user<n> in under the custom dir (config + hashed Keychain item).
login_custom() {
    local email="$1"
    jq -n --arg e "$email" '{oauthAccount:{emailAddress:$e,accountUuid:("uuid-" + $e)},keep:true}' > "$CCD/.claude.json"
    security add-generic-password -U -a "$USER" -s "Claude Code-credentials-$(sha8 "$CCD")" \
        -w "{\"access_token\":\"at-$email\",\"refresh_token\":\"rt\"}"
}

@test "test_keychain_service_without_config_dir_is_unsuffixed" {
    source_ccswitch_functions
    [ "$(claude_keychain_service)" = "Claude Code-credentials" ]
}

@test "test_keychain_service_with_config_dir_appends_sha256_prefix" {
    source_ccswitch_functions
    CLAUDE_CONFIG_DIR=/tmp/claude-a
    # Fixed vector: Node's createHash("sha256").update("/tmp/claude-a")
    # .digest("hex").substring(0,8), which is what Claude Code computes.
    [ "$(claude_keychain_service)" = "Claude Code-credentials-f6bf8f9d" ]
    [ "$(sha8 /tmp/claude-a)" != "$(sha8 /tmp/claude-b)" ]
}

@test "test_keychain_service_with_securestorage_override_hashes_that_dir" {
    source_ccswitch_functions
    CLAUDE_CONFIG_DIR=/tmp/claude-a
    CLAUDE_SECURESTORAGE_CONFIG_DIR=/tmp/store
    [ "$(claude_keychain_service)" = "Claude Code-credentials-$(sha8 /tmp/store)" ]
    CLAUDE_SECURESTORAGE_CONFIG_DIR=""
    [ "$(claude_keychain_service)" = "Claude Code-credentials" ]
}

@test "test_config_paths_with_config_dir_point_inside_it" {
    source_ccswitch_functions
    CLAUDE_CONFIG_DIR="$CCD"
    [ "$(get_claude_config_path)" = "$CCD/.claude.json" ]
    [ "$(ccs_settings_file)" = "$CCD/settings.json" ]
}

@test "test_config_paths_inside_ccs_exec_sandbox_keep_global_store" {
    source_ccswitch_functions
    CLAUDE_CONFIG_DIR="$ISOLATED_DIR/1-a@example.com"
    [ "$(claude_keychain_service)" = "Claude Code-credentials" ]
    [ "$(get_claude_config_path)" = "$HOME/.claude.json" ]
}

@test "test_switch_with_config_dir_on_macos_swaps_custom_store_only" {
    # The global (~/.claude.json + unsuffixed item) belongs to someone else.
    setup_fake_account "global@example.com" "uuid-g"
    login_custom "user1@example.com"
    export CLAUDE_CONFIG_DIR="$CCD"

    run run_ccswitch add
    [ "$status" -eq 0 ]
    login_custom "user2@example.com"
    run run_ccswitch add
    [ "$status" -eq 0 ]

    run run_ccswitch to 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"Switched to Account-1 (user1@example.com)"* ]]

    [ "$(jq -r '.oauthAccount.emailAddress' "$CCD/.claude.json")" = "user1@example.com" ]
    [ "$(jq -r '.keep' "$CCD/.claude.json")" = "true" ]
    local live
    live=$(security find-generic-password -s "Claude Code-credentials-$(sha8 "$CCD")" -w)
    [[ "$live" == *"at-user1@example.com"* ]]
    # Account 2's backup holds its own credential.
    [[ "$(security find-generic-password -s "Claude Code-Account-2-user2@example.com" -w)" == *"at-user2@example.com"* ]]
    # The global store is untouched.
    [ "$(jq -r '.oauthAccount.emailAddress' "$HOME/.claude/.claude.json")" = "global@example.com" ]
    [[ "$(security find-generic-password -s "Claude Code-credentials" -w)" == *"at-global@example.com"* ]]
}

@test "test_switch_with_config_dir_on_linux_uses_credentials_file_in_dir" {
    create_uname_mock "Linux"
    export CLAUDE_CONFIG_DIR="$CCD"
    local e
    for e in user1@example.com user2@example.com; do
        jq -n --arg e "$e" '{oauthAccount:{emailAddress:$e,accountUuid:("uuid-" + $e)}}' > "$CCD/.claude.json"
        printf '{"access_token":"at-%s","refresh_token":"rt"}' "$e" > "$CCD/.credentials.json"
        run run_ccswitch add
        [ "$status" -eq 0 ]
    done

    run run_ccswitch to 1
    [ "$status" -eq 0 ]
    [[ "$(cat "$CCD/.credentials.json")" == *"at-user1@example.com"* ]]
    [ ! -f "$HOME/.claude/.credentials.json" ]
}

@test "test_add_with_config_dir_but_no_hashed_item_names_the_expected_item" {
    export CLAUDE_CONFIG_DIR="$CCD"
    jq -n '{oauthAccount:{emailAddress:"user1@example.com",accountUuid:"u1"}}' > "$CCD/.claude.json"

    run run_ccswitch add
    [ "$status" -eq 1 ]
    [[ "$output" == *"Claude Code-credentials-$(sha8 "$CCD")"* ]]
    [[ "$output" == *"CLAUDE_CONFIG_DIR=$CCD"* ]]
}

@test "test_switch_with_live_credential_missing_aborts_without_desync" {
    login_custom "user1@example.com"
    export CLAUDE_CONFIG_DIR="$CCD"
    run run_ccswitch add
    login_custom "user2@example.com"
    run run_ccswitch add
    # The live item vanishes (e.g. wrong dir / logged out elsewhere).
    security delete-generic-password -s "Claude Code-credentials-$(sha8 "$CCD")"

    run run_ccswitch to 1
    [ "$status" -ne 0 ]
    [[ "$output" == *"could not read the live credential"* ]]
    [ "$(jq -r '.oauthAccount.emailAddress' "$CCD/.claude.json")" = "user2@example.com" ]
    # Account 2's slot was not overwritten with an empty credential.
    [[ "$(security find-generic-password -s "Claude Code-Account-2-user2@example.com" -w)" == *"at-user2@example.com"* ]]
}

@test "test_rate_setup_with_config_dir_writes_settings_in_dir" {
    export CLAUDE_CONFIG_DIR="$CCD"
    run run_ccswitch rate-setup
    [ "$status" -eq 0 ]
    [ -f "$CCD/settings.json" ]
    [ ! -f "$HOME/.claude/settings.json" ]
}

@test "test_status_with_config_dir_shows_it" {
    login_custom "user1@example.com"
    export CLAUDE_CONFIG_DIR="$CCD"
    run run_ccswitch add
    run run_ccswitch status
    [ "$status" -eq 0 ]
    [[ "$output" == *"Config dir:      $CCD"* ]]
}
