#!/usr/bin/env bats

load test_helper

setup() {
    setup_test_env
}

teardown() {
    teardown_test_env
}

@test "test_current_with_managed_account_prints_email" {
    setup_fake_account "user1@example.com" "uuid-1"
    add_account_to_sequence "1" "user1@example.com" "uuid-1" "true"
    add_account_to_sequence "2" "user2@example.com" "uuid-2" "false"

    run run_ccswitch current
    [ "$status" -eq 0 ]
    [ "$output" = "user1@example.com" ]
}

@test "test_current_with_json_flag_prints_account_fields" {
    setup_fake_account "user1@example.com" "uuid-1"
    add_account_to_sequence "1" "user1@example.com" "uuid-1" "true"
    run run_ccswitch profile 1 work

    run run_ccswitch current --json
    [ "$status" -eq 0 ]
    [ "$(echo "$output" | jq -r '.number')" = "1" ]
    [ "$(echo "$output" | jq -r '.email')" = "user1@example.com" ]
    [ "$(echo "$output" | jq -r '.profile')" = "work" ]
    [ "$(echo "$output" | jq -r '.managed')" = "true" ]
}

@test "test_current_with_unmanaged_login_reports_unmanaged" {
    setup_fake_account "solo@example.com" "uuid-s"

    run run_ccswitch current --json
    [ "$status" -eq 0 ]
    [ "$(echo "$output" | jq -r '.email')" = "solo@example.com" ]
    [ "$(echo "$output" | jq -r '.number')" = "null" ]
    [ "$(echo "$output" | jq -r '.managed')" = "false" ]
}

@test "test_current_without_login_exits_one" {
    run run_ccswitch current
    [ "$status" -eq 1 ]
    [[ "$output" == *"No active Claude account found"* ]]
}

@test "test_current_with_unknown_flag_shows_usage" {
    run run_ccswitch current --bogus
    [ "$status" -eq 1 ]
    [[ "$output" == *"Usage: ccs current"* ]]
}
