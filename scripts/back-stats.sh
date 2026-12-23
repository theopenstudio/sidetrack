#!/bin/zsh
# How well "Back to a task" guesses, from the debug log. Usage: scripts/back-stats.sh [days, default 7]
#   switched  the countdown ran out (or ✓), and you were back on that task
#   stayed    esc or Continue during the countdown: a wrong guess
#   moved on  you switched windows before it ran out
#   missed    a check-in offered the task this window belongs to, with no countdown, and you picked it: one it
#             could have switched on its own (two tasks claiming the window, a whole-app match, the AI unsure)
set -e
log="$HOME/Library/Application Support/Sidetrack/sidetrack.log"
days=${1:-7}
since=$(date -u -v-"${days}"d +%Y-%m-%dT%H:%M:%SZ)

awk -v since="$since" '
$1 < since { next }
# Sidetrack quit or was rebuilt mid-countdown: says nothing about the guess.
/ launch, screen access / { if (counting) restarted++; counting = 0; offered = 0; next }
/ back countdown to / { counting = 1; offered = 0; total++; live = 1; next }
# Misses count only once the feature is in the log; before it, every pick was by hand.
/ ask at / { counting = 0; offered = live; next }
/ answer / {
    if (counting) {
        if ($0 ~ /answer resume\(.*bringForward: false\)/) switched++
        else if ($0 ~ /answer glance/) stayed++
        else other++
    } else if (offered && $0 ~ /answer resume\(.*bringForward: false\)/) missed++
    counting = 0; offered = 0; next
}
/ at / { if (counting) moved++; counting = 0; offered = 0 }
END {
    printf "Last %s days\n", days
    printf "  countdowns  %d\n", total
    printf "  switched    %d\n", switched
    printf "  stayed      %d   (wrong guesses)\n", stayed
    printf "  moved on    %d\n", moved
    printf "  restarted   %d   (Sidetrack relaunched during it; not counted as a guess)\n", restarted
    printf "  other       %d   (answered something else during it)\n", other
    printf "  missed      %d   (picked the task by hand, no countdown)\n", missed
    judged = total - restarted
    if (judged > 0) printf "  wrong-guess rate %d%% of %d\n", 100 * stayed / judged, judged
}' days="$days" "$log"
