# SPDX-License-Identifier: GPL-2.0-only
# Background jobs with a cap (sourced).

# job_slot <max>: blocks until fewer than <max> background jobs of this shell run.
job_slot() {
    while [ "$(jobs -rp | wc -l)" -ge "$1" ]; do wait -n; done
}

# WHY: heavy counts one slot per gate, not per machine; more guests than this per gate would overrun the server
GUEST_JOBS_MAX=3

# guest_start <command>...: runs an independent guest in the background; GUEST_JOBS can only lower the cap.
# The caller judges the results after `wait`, so counters are never touched from a background shell.
guest_start() {
    local max=${GUEST_JOBS:-$GUEST_JOBS_MAX}
    [ "$max" -le "$GUEST_JOBS_MAX" ] || max=$GUEST_JOBS_MAX
    job_slot "$max"
    "$@" &
}
