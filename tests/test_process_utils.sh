#!/bin/bash

set -euo pipefail

REPOSITORY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPOSITORY_DIR/scripts/process_utils.sh"

TEST_DIR="$(mktemp -d --tmpdir='/tmp' 'process utils tests.XXXXXX')"
SERVER_PID=""
SERVER_START_TIME=""
UNRECORDED_PID=""
UNRECORDED_START_TIME=""
UNRECORDED_EXECUTABLE=""
UNRECORDED_ARGV=()
OTHER_PID=""
OTHER_START_TIME=""
OTHER_ARGV=()
CONFIRMED_PID=""
CONFIRMED_START_TIME=""
STOP_FIXTURE_PYTHON=""
STOP_SERVER_FILE=""

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

test_process_matches() {
    local pid="$1"
    local start_time="$2"
    local executable="$3"
    local arg status actual_executable index
    local -a expected_argv=() actual_argv=()

    shift 3
    expected_argv=("$@")

    process_utils_get_start_time "$pid" || return 1
    [[ "$PROCESS_UTILS_START_TIME" == "$start_time" ]] || return 1
    actual_executable="$(readlink -f -- "/proc/$pid/exe" 2>/dev/null)" || return 1
    [[ "$actual_executable" == "$(readlink -f -- "$executable")" ]] || return 1

    while IFS= read -r -d '' arg; do
        actual_argv+=("$arg")
    done 2>/dev/null < "/proc/$pid/cmdline" || return 1

    [[ ${#actual_argv[@]} -eq ${#expected_argv[@]} ]] || return 1
    for index in "${!expected_argv[@]}"; do
        [[ "${actual_argv[$index]}" == "${expected_argv[$index]}" ]] || return 1
    done

    if process_utils_is_zombie "$pid"; then
        return 1
    else
        status=$?
        [[ "$status" -eq 1 ]] || return 1
    fi
}

safe_terminate_test_process() {
    local pid="$1"
    local start_time="$2"
    local executable="$3"
    shift 3

    if test_process_matches "$pid" "$start_time" "$executable" "$@"; then
        kill -TERM "$pid"
        wait "$pid" 2>/dev/null || true
    fi
}

cleanup() {
    if [[ -n "$SERVER_PID" && -n "$SERVER_START_TIME" ]]; then
        safe_terminate_test_process \
            "$SERVER_PID" "$SERVER_START_TIME" "$PYTHON_PATH" \
            "$PYTHON_PATH" -u "$SERVER_FILE"
    fi
    if [[ -n "$UNRECORDED_PID" && -n "$UNRECORDED_START_TIME" ]]; then
        safe_terminate_test_process \
            "$UNRECORDED_PID" "$UNRECORDED_START_TIME" "$UNRECORDED_EXECUTABLE" \
            "${UNRECORDED_ARGV[@]}"
    fi
    if [[ -n "$OTHER_PID" && -n "$OTHER_START_TIME" ]]; then
        safe_terminate_test_process \
            "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" \
            "${OTHER_ARGV[@]}"
    fi
    if [[ -n "$CONFIRMED_PID" && -n "$CONFIRMED_START_TIME" && -n "$STOP_FIXTURE_PYTHON" ]]; then
        safe_terminate_test_process \
            "$CONFIRMED_PID" "$CONFIRMED_START_TIME" "$STOP_FIXTURE_PYTHON" \
            "$STOP_FIXTURE_PYTHON" -u "$STOP_SERVER_FILE"
    fi
    rm -rf -- "$TEST_DIR"
}

trap cleanup EXIT

SERVER_DIR="$TEST_DIR/server path with spaces"
SERVER_FILE="$SERVER_DIR/server helper.py"
PYTHON_PATH="$(command -v python3)"
mkdir -p "$SERVER_DIR"
printf 'import time\ntime.sleep(60)\n' > "$SERVER_FILE"

"$PYTHON_PATH" -u "$SERVER_FILE" &
SERVER_PID=$!

for attempt in 1 2 3 4 5; do
    if process_utils_get_start_time "$SERVER_PID"; then
        break
    fi
    sleep 0.1
done
SERVER_START_TIME="$PROCESS_UTILS_START_TIME"
[[ "$SERVER_START_TIME" =~ ^[0-9]+$ ]] || fail "could not read process start time"

if ! process_utils_is_server "$SERVER_PID" "$SERVER_START_TIME" "$PYTHON_PATH" "$SERVER_FILE"; then
    fail "expected matching Python process to be confirmed"
fi

if process_utils_is_server "$SERVER_PID" "${SERVER_START_TIME}0" "$PYTHON_PATH" "$SERVER_FILE"; then
    fail "wrong start time was accepted"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "wrong start time should return 1, got $status"
fi

if process_utils_pid_presence "$SERVER_PID"; then
    :
else
    fail "live test process was not detected"
fi

if process_utils_pid_presence 0; then
    fail "invalid PID was reported present"
else
    status=$?
    [[ "$status" -eq 2 ]] || fail "invalid PID presence check should return 2, got $status"
fi

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$TEST_DIR/missing python/python" \
    "$SERVER_FILE"; then
    fail "unresolvable Python executable was accepted"
else
    status=$?
    [[ "$status" -eq 2 ]] || fail "unverifiable executable should return 2, got $status"
fi

(
    stat_reads=0
    __process_utils_read_proc_stat() {
        stat_reads=$((stat_reads + 1))
        __PROCESS_UTILS_STATE="S"
        if [[ "$stat_reads" -eq 1 ]]; then
            __PROCESS_UTILS_START_TIME="$SERVER_START_TIME"
        else
            __PROCESS_UTILS_START_TIME="${SERVER_START_TIME}0"
        fi
    }

    if process_utils_is_server "$SERVER_PID" "$SERVER_START_TIME" "$PYTHON_PATH" "$SERVER_FILE"; then
        fail "identity change during cmdline read was accepted"
    else
        status=$?
        [[ "$status" -eq 1 ]] || fail "changed start time should return 1, got $status"
    fi
    [[ "$stat_reads" -eq 2 ]] || fail "stat was not read both before and after cmdline"
)

PID_FILE="$TEST_DIR/server pid file"
printf '%s %s\n' "$SERVER_PID" "$SERVER_START_TIME" > "$PID_FILE"
process_utils_read_pid_file "$PID_FILE" || fail "valid PID file was rejected"
[[ "$PROCESS_UTILS_PID" == "$SERVER_PID" ]] || fail "PID was parsed incorrectly"
[[ "$PROCESS_UTILS_START_TIME" == "$SERVER_START_TIME" ]] || fail "start time was parsed incorrectly"

printf '%s %s\nextra data' "$SERVER_PID" "$SERVER_START_TIME" > "$PID_FILE"
if process_utils_read_pid_file "$PID_FILE"; then
    fail "PID file with an unterminated second line was accepted"
else
    status=$?
    [[ "$status" -eq 2 ]] || fail "extra PID-file data should return 2, got $status"
fi

STOP_FIXTURE="$TEST_DIR/stop fixture"
mkdir -p "$STOP_FIXTURE/scripts" "$STOP_FIXTURE/logs"
cp "$REPOSITORY_DIR/scripts/stop_server.sh" "$STOP_FIXTURE/scripts/stop_server.sh"
cat > "$STOP_FIXTURE/scripts/process_utils.sh" <<'MOCK'
process_utils_read_pid_file() {
    PROCESS_UTILS_PID=""
    PROCESS_UTILS_START_TIME=""
    IFS=' ' read -r PROCESS_UTILS_PID PROCESS_UTILS_START_TIME < "$1"
}

process_utils_get_start_time() {
    PROCESS_UTILS_START_TIME="123"
}

process_utils_is_zombie() {
    return 1
}

process_utils_is_recorded_zombie() {
    return 2
}

process_utils_is_server() {
    return 2
}
MOCK
printf '%s 123\n' "$$" > "$STOP_FIXTURE/logs/server.pid"

if bash "$STOP_FIXTURE/scripts/stop_server.sh" > "$TEST_DIR/stop output" 2>&1; then
    fail "stop_server succeeded when server identity could not be verified"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "stop_server should return 1 on verification error, got $status"
fi
[[ -f "$STOP_FIXTURE/logs/server.pid" ]] || fail "stop_server removed PID file after verification error"
grep -q "Could not verify server identity" "$TEST_DIR/stop output" ||
    fail "stop_server did not report the verification error"

RUN_FIXTURE="$TEST_DIR/run fixture"
mkdir -p "$RUN_FIXTURE/scripts" "$RUN_FIXTURE/logs" "$RUN_FIXTURE/.venv/bin" "$TEST_DIR/fake bin"
cp "$REPOSITORY_DIR/scripts/run_server.sh" "$RUN_FIXTURE/scripts/run_server.sh"
touch "$RUN_FIXTURE/server.py"
cat > "$RUN_FIXTURE/scripts/process_utils.sh" <<'MOCK'
process_utils_get_start_time() {
    PROCESS_UTILS_START_TIME="456"
}

process_utils_is_server() {
    local count=0
    if [[ -f "$TEST_VERIFY_COUNT_FILE" ]]; then
        IFS= read -r count < "$TEST_VERIFY_COUNT_FILE"
    fi
    count=$((count + 1))
    printf '%s\n' "$count" > "$TEST_VERIFY_COUNT_FILE"
    if [[ "$count" -eq 1 ]]; then
        return 0
    fi
    return 2
}
MOCK
cat > "$RUN_FIXTURE/.venv/bin/python" <<'MOCK'
#!/bin/bash
printf '%s\n' "$$" > "$TEST_UNRECORDED_PID_FILE"
exec sleep 60
MOCK
cat > "$TEST_DIR/fake bin/mktemp" <<'MOCK'
#!/bin/bash
exit 1
MOCK
chmod +x "$RUN_FIXTURE/.venv/bin/python" "$TEST_DIR/fake bin/mktemp"

export TEST_UNRECORDED_PID_FILE="$TEST_DIR/unrecorded pid"
export TEST_VERIFY_COUNT_FILE="$TEST_DIR/verify count"
if RUN_OUTPUT="$(PATH="$TEST_DIR/fake bin:$PATH" bash "$RUN_FIXTURE/scripts/run_server.sh" 2>&1)"; then
    fail "run_server unexpectedly succeeded when PID-file creation failed"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "run_server should return 1 after PID-file creation failure, got $status"
fi
UNRECORDED_PID="$(<"$TEST_UNRECORDED_PID_FILE")"
[[ -d "/proc/$UNRECORDED_PID" ]] || fail "verification error caused the unrecorded process to be treated as stopped"
process_utils_get_start_time "$UNRECORDED_PID" || fail "could not inspect the unrecorded process"
UNRECORDED_START_TIME="$PROCESS_UTILS_START_TIME"
UNRECORDED_EXECUTABLE="$(readlink -f -- "$(command -v sleep)")"
UNRECORDED_ARGV=(sleep 60)
test_process_matches \
    "$UNRECORDED_PID" "$UNRECORDED_START_TIME" "$UNRECORDED_EXECUTABLE" \
    "${UNRECORDED_ARGV[@]}" || fail "unrecorded process identity changed unexpectedly"
[[ "$RUN_OUTPUT" == *"Could not verify the unrecorded process; refusing to signal it."* ]] ||
    fail "run_server did not report its verification error"
[[ "$RUN_OUTPUT" == *"Could not stop the unrecorded server process."* ]] ||
    fail "run_server treated verification error as successful cleanup"

LIVE_STOP_FIXTURE="$TEST_DIR/stop lifecycle fixture"
mkdir -p "$LIVE_STOP_FIXTURE/scripts" "$LIVE_STOP_FIXTURE/logs" "$LIVE_STOP_FIXTURE/.venv/bin"
cp "$REPOSITORY_DIR/scripts/stop_server.sh" "$LIVE_STOP_FIXTURE/scripts/stop_server.sh"
cp "$REPOSITORY_DIR/scripts/process_utils.sh" "$LIVE_STOP_FIXTURE/scripts/process_utils.sh"
ln -s -- "$PYTHON_PATH" "$LIVE_STOP_FIXTURE/.venv/bin/python"
STOP_FIXTURE_PYTHON="$LIVE_STOP_FIXTURE/.venv/bin/python"
STOP_SERVER_FILE="$LIVE_STOP_FIXTURE/server.py"
printf 'import time\ntime.sleep(60)\n' > "$STOP_SERVER_FILE"

ABSENT_CODE='import time; time.sleep(1)'
"$STOP_FIXTURE_PYTHON" -c "$ABSENT_CODE" &
ABSENT_PID=$!
for attempt in 1 2 3 4 5; do
    if process_utils_get_start_time "$ABSENT_PID"; then
        ABSENT_START_TIME="$PROCESS_UTILS_START_TIME"
        break
    fi
    sleep 0.1
done
[[ "${ABSENT_START_TIME:-}" =~ ^[0-9]+$ ]] || fail "could not capture the temporary PID start time"
wait "$ABSENT_PID" || fail "temporary process did not exit normally"
if process_utils_pid_presence "$ABSENT_PID"; then
    fail "exited temporary process is still present"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "absent PID should return 1, got $status"
fi
printf '%s %s\n' "$ABSENT_PID" "$ABSENT_START_TIME" > "$LIVE_STOP_FIXTURE/logs/server.pid"
if ABSENT_STOP_OUTPUT="$(bash "$LIVE_STOP_FIXTURE/scripts/stop_server.sh" 2>&1)"; then
    status=0
else
    status=$?
fi
[[ "$status" -eq 0 ]] || fail "stop_server should remove a confirmed absent PID file, got $status"
[[ ! -e "$LIVE_STOP_FIXTURE/logs/server.pid" ]] || fail "stale PID file was not removed"
[[ "$ABSENT_STOP_OUTPUT" == *"stale PID file removed"* ]] ||
    fail "absent PID cleanup was not reported"

OTHER_CODE='import time; time.sleep(60)'
"$STOP_FIXTURE_PYTHON" -c "$OTHER_CODE" &
OTHER_PID=$!
for attempt in 1 2 3 4 5; do
    if process_utils_get_start_time "$OTHER_PID"; then
        OTHER_START_TIME="$PROCESS_UTILS_START_TIME"
        break
    fi
    sleep 0.1
done
[[ "$OTHER_START_TIME" =~ ^[0-9]+$ ]] || fail "could not read other process start time"
OTHER_ARGV=("$STOP_FIXTURE_PYTHON" -c "$OTHER_CODE")
test_process_matches "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" "${OTHER_ARGV[@]}" ||
    fail "other-process identity did not match the test process"
printf '%s %s\n' "$OTHER_PID" "$OTHER_START_TIME" > "$LIVE_STOP_FIXTURE/logs/server.pid"
if OTHER_STOP_OUTPUT="$(bash "$LIVE_STOP_FIXTURE/scripts/stop_server.sh" 2>&1)"; then
    status=0
else
    status=$?
fi
[[ "$status" -eq 1 ]] || fail "stop_server should refuse a live unrelated PID, got $status"
[[ "$OTHER_STOP_OUTPUT" == *"PID is live but does not match the server"* ]] ||
    fail "stop_server did not explain the live PID mismatch"
process_utils_read_pid_file "$LIVE_STOP_FIXTURE/logs/server.pid" ||
    fail "stop_server removed the live unrelated PID file"
[[ "$PROCESS_UTILS_PID" == "$OTHER_PID" &&
   "$PROCESS_UTILS_START_TIME" == "$OTHER_START_TIME" ]] ||
    fail "stop_server changed the live unrelated PID file"
test_process_matches "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" "${OTHER_ARGV[@]}" ||
    fail "stop_server signaled or changed the unrelated process"

LIVE_RUN_FIXTURE="$TEST_DIR/run server live PID fixture"
mkdir -p "$LIVE_RUN_FIXTURE/scripts" "$LIVE_RUN_FIXTURE/logs" "$LIVE_RUN_FIXTURE/.venv/bin"
cp "$REPOSITORY_DIR/scripts/run_server.sh" "$LIVE_RUN_FIXTURE/scripts/run_server.sh"
cp "$REPOSITORY_DIR/scripts/process_utils.sh" "$LIVE_RUN_FIXTURE/scripts/process_utils.sh"
ln -s -- "$PYTHON_PATH" "$LIVE_RUN_FIXTURE/.venv/bin/python"
touch "$LIVE_RUN_FIXTURE/server.py"
printf '%s %s\n' "$OTHER_PID" "$OTHER_START_TIME" > "$LIVE_RUN_FIXTURE/logs/server.pid"
if LIVE_RUN_OUTPUT="$(bash "$LIVE_RUN_FIXTURE/scripts/run_server.sh" 2>&1)"; then
    fail "run_server started over a live unrelated PID file"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "run_server should refuse a live unrelated PID file, got $status"
fi
[[ "$LIVE_RUN_OUTPUT" == *"live process that is not this server; refusing to overwrite it"* ]] ||
    fail "run_server did not report the live unrelated PID"
process_utils_read_pid_file "$LIVE_RUN_FIXTURE/logs/server.pid" ||
    fail "run_server removed or corrupted the live unrelated PID file"
[[ "$PROCESS_UTILS_PID" == "$OTHER_PID" &&
   "$PROCESS_UTILS_START_TIME" == "$OTHER_START_TIME" ]] ||
    fail "run_server changed the live unrelated PID file"
test_process_matches "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" "${OTHER_ARGV[@]}" ||
    fail "run_server changed or signaled the unrelated process"

RUN_TESTS_FIXTURE="$TEST_DIR/run tests live PID fixture"
mkdir -p "$RUN_TESTS_FIXTURE/scripts" "$RUN_TESTS_FIXTURE/logs" "$RUN_TESTS_FIXTURE/.venv/bin"
cp "$REPOSITORY_DIR/scripts/run_tests.sh" "$RUN_TESTS_FIXTURE/scripts/run_tests.sh"
cp "$REPOSITORY_DIR/scripts/process_utils.sh" "$RUN_TESTS_FIXTURE/scripts/process_utils.sh"
ln -s -- "$PYTHON_PATH" "$RUN_TESTS_FIXTURE/.venv/bin/python"
touch "$RUN_TESTS_FIXTURE/server.py"
cat > "$RUN_TESTS_FIXTURE/scripts/setup.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
cat > "$RUN_TESTS_FIXTURE/scripts/run_server.sh" <<'STUB'
#!/bin/bash
echo SHOULD_NOT_RUN
exit 88
STUB
cat > "$RUN_TESTS_FIXTURE/scripts/run_client.sh" <<'STUB'
#!/bin/bash
echo SHOULD_NOT_RUN
exit 88
STUB
cat > "$RUN_TESTS_FIXTURE/scripts/stop_server.sh" <<'STUB'
#!/bin/bash
echo SHOULD_NOT_STOP
exit 88
STUB
chmod +x "$RUN_TESTS_FIXTURE/scripts/setup.sh" \
    "$RUN_TESTS_FIXTURE/scripts/run_server.sh" \
    "$RUN_TESTS_FIXTURE/scripts/run_client.sh" \
    "$RUN_TESTS_FIXTURE/scripts/stop_server.sh"
printf '%s %s\n' "$OTHER_PID" "$OTHER_START_TIME" > "$RUN_TESTS_FIXTURE/logs/server.pid"
if RUN_TESTS_OUTPUT="$(bash "$RUN_TESTS_FIXTURE/scripts/run_tests.sh" 2>&1)"; then
    fail "run_tests proceeded with a live unrelated PID file"
else
    status=$?
    [[ "$status" -eq 1 ]] || fail "run_tests should refuse a live unrelated PID file, got $status"
fi
[[ "$RUN_TESTS_OUTPUT" == *"live process that is not this server; refusing to run tests"* ]] ||
    fail "run_tests did not report the live unrelated PID"
[[ "$RUN_TESTS_OUTPUT" != *"SHOULD_NOT_RUN"* && "$RUN_TESTS_OUTPUT" != *"SHOULD_NOT_STOP"* ]] ||
    fail "run_tests invoked a server, client, or stop stub for an unrelated live PID"
process_utils_read_pid_file "$RUN_TESTS_FIXTURE/logs/server.pid" ||
    fail "run_tests removed or corrupted the live unrelated PID file"
[[ "$PROCESS_UTILS_PID" == "$OTHER_PID" &&
   "$PROCESS_UTILS_START_TIME" == "$OTHER_START_TIME" ]] ||
    fail "run_tests changed the live unrelated PID file"
test_process_matches "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" "${OTHER_ARGV[@]}" ||
    fail "run_tests changed or signaled the unrelated process"

test_process_matches "$OTHER_PID" "$OTHER_START_TIME" "$PYTHON_PATH" "${OTHER_ARGV[@]}" ||
    fail "refusing to clean up an unverified other process"
kill -TERM "$OTHER_PID"
wait "$OTHER_PID" 2>/dev/null || true
OTHER_PID=""
OTHER_START_TIME=""

ZOMBIE_START_TIME=777
(
    zombie_pid="$BASHPID"
    __process_utils_read_proc_stat() {
        __PROCESS_UTILS_STATE="Z"
        __PROCESS_UTILS_START_TIME="$ZOMBIE_START_TIME"
    }
    process_utils_is_recorded_zombie "$zombie_pid" "$ZOMBIE_START_TIME" ||
        fail "matching zombie STARTTIME was not accepted"
    if process_utils_is_recorded_zombie "$zombie_pid" "${ZOMBIE_START_TIME}0"; then
        fail "zombie with a different STARTTIME was accepted"
    else
        status=$?
        [[ "$status" -eq 1 ]] || fail "different zombie STARTTIME should return 1, got $status"
    fi
    __process_utils_read_proc_stat() {
        return 1
    }
    if process_utils_is_recorded_zombie "$zombie_pid" "$ZOMBIE_START_TIME"; then
        fail "unreadable process stat was accepted as a confirmed zombie"
    else
        status=$?
        [[ "$status" -eq 2 ]] || fail "unreadable live process stat should return 2, got $status"
    fi
)

ZOMBIE_FIXTURE="$TEST_DIR/zombie fixture"
mkdir -p "$ZOMBIE_FIXTURE/scripts" "$ZOMBIE_FIXTURE/logs"
cp "$REPOSITORY_DIR/scripts/stop_server.sh" "$ZOMBIE_FIXTURE/scripts/stop_server.sh"
cat > "$ZOMBIE_FIXTURE/scripts/process_utils.sh" <<'MOCK'
process_utils_read_pid_file() {
    local line=""
    IFS= read -r line < "$1" || [[ -n "$line" ]] || return 1
    [[ "$line" =~ ^([1-9][0-9]*)[[:space:]]+([0-9]+)$ ]] || return 2
    PROCESS_UTILS_PID="${BASH_REMATCH[1]}"
    PROCESS_UTILS_START_TIME="${BASH_REMATCH[2]}"
}

process_utils_is_recorded_zombie() {
    return 0
}
MOCK
printf '%s %s\n' "$BASHPID" "$ZOMBIE_START_TIME" > "$ZOMBIE_FIXTURE/logs/server.pid"
if ZOMBIE_STOP_OUTPUT="$(bash "$ZOMBIE_FIXTURE/scripts/stop_server.sh" 2>&1)"; then
    status=0
else
    status=$?
fi
[[ "$status" -eq 0 ]] || fail "confirmed zombie PID file was not safely removed, status $status"
[[ ! -e "$ZOMBIE_FIXTURE/logs/server.pid" ]] || fail "confirmed zombie PID file was not removed"
[[ "$ZOMBIE_STOP_OUTPUT" == *"Server process is a zombie; PID file removed and no signal sent."* ]] ||
    fail "confirmed zombie handling was not reported"

"$STOP_FIXTURE_PYTHON" -u "$STOP_SERVER_FILE" &
CONFIRMED_PID=$!
for attempt in 1 2 3 4 5; do
    if process_utils_get_start_time "$CONFIRMED_PID"; then
        CONFIRMED_START_TIME="$PROCESS_UTILS_START_TIME"
        break
    fi
    sleep 0.1
done
[[ "$CONFIRMED_START_TIME" =~ ^[0-9]+$ ]] || fail "could not read confirmed server start time"
printf '%s %s\n' "$CONFIRMED_PID" "$CONFIRMED_START_TIME" > "$LIVE_STOP_FIXTURE/logs/server.pid"
if CONFIRMED_STOP_OUTPUT="$(bash "$LIVE_STOP_FIXTURE/scripts/stop_server.sh" 2>&1)"; then
    status=0
else
    status=$?
fi
[[ "$status" -eq 0 ]] || fail "identified server process was not stopped, status $status"
[[ ! -e "$LIVE_STOP_FIXTURE/logs/server.pid" ]] || fail "confirmed server PID file was not removed"
[[ "$CONFIRMED_STOP_OUTPUT" == *"Server stopped successfully."* ||
   "$CONFIRMED_STOP_OUTPUT" == *"Server process is a zombie; PID file removed and no additional signal sent."* ]] ||
    fail "confirmed server stop was not reported"
wait "$CONFIRMED_PID" 2>/dev/null || true
CONFIRMED_PID=""
CONFIRMED_START_TIME=""

echo "All targeted process utility tests passed."
