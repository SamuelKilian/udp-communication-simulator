#!/bin/bash

# Shared process and PID-file checks for scripts that source this file.

__process_utils_read_proc_stat() {
    local pid="$1"
    local stat_line rest
    local -a fields=()

    __PROCESS_UTILS_STATE=""
    __PROCESS_UTILS_START_TIME=""
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
    IFS= read -r stat_line 2>/dev/null < "/proc/$pid/stat" || return 1

    # The comm field is parenthesized and may contain spaces or parentheses.
    rest="${stat_line##*) }"
    [[ "$rest" != "$stat_line" ]] || return 1

    read -r -a fields <<< "$rest"
    [[ ${#fields[@]} -ge 20 ]] || return 1
    [[ "${fields[0]}" =~ ^[[:alpha:]]$ ]] || return 1
    [[ "${fields[19]}" =~ ^[0-9]+$ ]] || return 1

    __PROCESS_UTILS_STATE="${fields[0]}"
    # After removing pid and comm, starttime (stat field 22) is field 20.
    __PROCESS_UTILS_START_TIME="${fields[19]}"
}

process_utils_get_start_time() {
    PROCESS_UTILS_START_TIME=""
    [[ $# -eq 1 ]] || return 2
    __process_utils_read_proc_stat "$1" || return 1
    PROCESS_UTILS_START_TIME="$__PROCESS_UTILS_START_TIME"
}

# Returns 0 if present, 1 if absent, or 2 if presence cannot be checked.
process_utils_pid_presence() {
    [[ $# -eq 1 ]] || return 2

    local pid="$1"
    [[ "$pid" =~ ^[1-9][0-9]*$ && -d /proc ]] || return 2
    [[ -d "/proc/$pid" ]] && return 0
    return 1
}

process_utils_is_zombie() {
    [[ $# -eq 1 ]] || return 2
    __process_utils_read_proc_stat "$1" || return 2
    [[ "$__PROCESS_UTILS_STATE" == "Z" ]]
}

# Returns 0 only for the recorded PID/STARTTIME in zombie state.
process_utils_is_recorded_zombie() {
    [[ $# -eq 2 ]] || return 2

    local pid="$1"
    local expected_start_time="$2"
    local presence_status

    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 2
    [[ "$expected_start_time" =~ ^[0-9]+$ ]] || return 2

    if ! __process_utils_read_proc_stat "$pid"; then
        if process_utils_pid_presence "$pid"; then
            return 2
        else
            presence_status=$?
        fi
        [[ "$presence_status" -eq 1 ]] && return 1
        return 2
    fi

    [[ "$__PROCESS_UTILS_START_TIME" == "$expected_start_time" ]] || return 1
    [[ "$__PROCESS_UTILS_STATE" == "Z" ]]
}

__process_utils_status_after_proc_read_failure() {
    local pid="$1"
    local presence_status

    if process_utils_pid_presence "$pid"; then
        return 2
    else
        presence_status=$?
    fi

    [[ "$presence_status" -eq 1 ]] && return 1
    return 2
}

# Returns 0 for a match, 1 for absent or different identity, or 2 if unverifiable.
process_utils_is_server() {
    [[ $# -eq 4 ]] || return 2

    local pid="$1"
    local expected_start_time="$2"
    local python_path="$3"
    local server_file="$4"
    local arg
    local expected_executable
    local process_executable
    local -a argv=()

    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 2
    [[ "$expected_start_time" =~ ^[0-9]+$ ]] || return 2
    [[ -n "$python_path" && -n "$server_file" ]] || return 2

    if ! __process_utils_read_proc_stat "$pid"; then
        __process_utils_status_after_proc_read_failure "$pid"
        return $?
    fi
    [[ "$__PROCESS_UTILS_START_TIME" == "$expected_start_time" ]] || return 1
    [[ "$__PROCESS_UTILS_STATE" != "Z" &&
       "$__PROCESS_UTILS_STATE" != "X" &&
       "$__PROCESS_UTILS_STATE" != "x" ]] || return 1
    if [[ ! -r "/proc/$pid/cmdline" ]]; then
        __process_utils_status_after_proc_read_failure "$pid"
        return $?
    fi

    expected_executable="$(readlink -f -- "$python_path")" || return 2
    if ! process_executable="$(readlink -f -- "/proc/$pid/exe" 2>/dev/null)"; then
        __process_utils_status_after_proc_read_failure "$pid"
        return $?
    fi
    [[ "$process_executable" == "$expected_executable" ]] || return 1

    while IFS= read -r -d '' arg; do
        argv+=("$arg")
    done 2>/dev/null < "/proc/$pid/cmdline"

    if [[ ${#argv[@]} -eq 0 ]]; then
        __process_utils_status_after_proc_read_failure "$pid"
        return $?
    fi
    [[ ${#argv[@]} -eq 3 ]] || return 1
    [[ "${argv[0]}" == "$python_path" &&
       "${argv[1]}" == "-u" &&
       "${argv[2]}" == "$server_file" ]] || return 1

    if ! __process_utils_read_proc_stat "$pid"; then
        __process_utils_status_after_proc_read_failure "$pid"
        return $?
    fi
    [[ "$__PROCESS_UTILS_START_TIME" == "$expected_start_time" ]] || return 1
    [[ "$__PROCESS_UTILS_STATE" != "Z" &&
       "$__PROCESS_UTILS_STATE" != "X" &&
       "$__PROCESS_UTILS_STATE" != "x" ]] || return 1

    return 0
}

process_utils_read_pid_file() {
    PROCESS_UTILS_PID=""
    PROCESS_UTILS_START_TIME=""
    [[ $# -eq 1 ]] || return 2
    local pid_file="$1"
    local line=""
    local extra=""
    local read_ok=0
    local extra_line=0

    [[ -f "$pid_file" && -r "$pid_file" ]] || return 1

    {
        if IFS= read -r line; then
            read_ok=1
        elif [[ -n "$line" ]]; then
            read_ok=1
        fi

        if IFS= read -r extra || [[ -n "$extra" ]]; then
            extra_line=1
        fi
    } 2>/dev/null < "$pid_file" || return 1

    [[ "$read_ok" -eq 1 && "$extra_line" -eq 0 ]] || return 2
    [[ "$line" =~ ^([1-9][0-9]*)[[:space:]]+([0-9]+)[[:space:]]*$ ]] || return 2

    PROCESS_UTILS_PID="${BASH_REMATCH[1]}"
    PROCESS_UTILS_START_TIME="${BASH_REMATCH[2]}"
}

# Returns 0 for stale, 1 for a server, 2 if unverifiable, or 3 for a live mismatch.
process_utils_pid_file_is_stale() {
    [[ $# -eq 3 ]] || return 2

    local pid_file="$1"
    local python_path="$2"
    local server_file="$3"
    local status

    if process_utils_read_pid_file "$pid_file"; then
        :
    else
        status=$?
        case "$status" in
            1) return 2 ;;
            2) return 0 ;;
            *) return 2 ;;
        esac
    fi

    if process_utils_is_server \
        "$PROCESS_UTILS_PID" \
        "$PROCESS_UTILS_START_TIME" \
        "$python_path" \
        "$server_file"; then
        return 1
    else
        status=$?
    fi

    case "$status" in
        1)
            if process_utils_is_recorded_zombie \
                "$PROCESS_UTILS_PID" \
                "$PROCESS_UTILS_START_TIME"; then
                return 0
            else
                status=$?
                [[ "$status" -eq 2 ]] && return 2
            fi

            if process_utils_pid_presence "$PROCESS_UTILS_PID"; then
                return 3
            else
                status=$?
            fi
            [[ "$status" -eq 1 ]] && return 0
            return 2
            ;;
        2) return 2 ;;
        *) return 2 ;;
    esac
}
