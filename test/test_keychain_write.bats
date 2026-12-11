#!/usr/bin/env bats
#
# Keychain writes must never put the credential on the command line, where any
# local user can read it with `ps` while `security` runs.

load test_helper

setup() {
    setup_test_env
}

teardown() {
    teardown_test_env
}

argv_log() { cat "$HOME/.mock-keychain/argv.log" 2>/dev/null; }

@test "test_write_credentials_on_macos_keeps_token_out_of_argv" {
    source_ccswitch_functions
    local creds='{"claudeAiOauth":{"accessToken":"sk-ant-SECRET-ACCESS","refreshToken":"sk-ant-SECRET-REFRESH","expiresAt":1}}'
    write_credentials "$creds"

    [[ "$(argv_log)" == *"-i"* ]]
    [[ "$(argv_log)" != *"SECRET"* ]]
    # Round-trips through the store unchanged.
    [ "$(read_credentials)" = "$creds" ]
}

@test "test_write_account_credentials_on_macos_keeps_token_out_of_argv" {
    source_ccswitch_functions
    setup_directories
    local creds='{"claudeAiOauth":{"accessToken":"sk-ant-SECRET-2","refreshToken":"r","expiresAt":1}}'
    write_account_credentials 2 "a.b+c@example.com" "$creds"

    [[ "$(argv_log)" != *"SECRET"* ]]
    [ "$(read_account_credentials 2 "a.b+c@example.com")" = "$creds" ]
}

@test "test_keychain_write_with_quote_in_service_name_refuses" {
    source_ccswitch_functions
    run keychain_write 'Claude Code-Account-1-a"b' '{"x":1}'
    [ "$status" -eq 1 ]
    [[ "$output" == *"refusing Keychain write"* ]]
    [ ! -f "$HOME/.mock-keychain/argv.log" ]
}

@test "test_keychain_write_with_oversized_payload_falls_back_with_warning" {
    source_ccswitch_functions
    local big
    big=$(printf '{"pad":"%*s"}' 3000 "" | tr ' ' 'x')
    run keychain_write "Claude Code-credentials" "$big"
    [ "$status" -eq 0 ]
    [[ "$output" == *"too large"* ]]
    [ "$(keychain_read "Claude Code-credentials")" = "$big" ]
}

@test "test_keychain_write_when_security_fails_returns_nonzero" {
    source_ccswitch_functions
    cat > "$MOCK_BIN/security" << 'MOCK_EOF'
#!/bin/bash
cat >/dev/null
exit 2
MOCK_EOF
    chmod +x "$MOCK_BIN/security"
    run keychain_write "Claude Code-credentials" '{"x":1}'
    [ "$status" -ne 0 ]
}
