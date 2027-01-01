# SPDX-License-Identifier: GPL-2.0-only
# tools/gles/hwround.sh LIBRARIES CASES [gpu] -- runs on the device, started by hw.sh in the folder of the suite: the conformance cases of the
#   list CASES.gles2, CASES.gles3, CASES.gles31 or CASES.khronos one process after the other, and behind a crash with those that are left. Ends with ROUND DONE.
#   Results: CASES.<part>.results, a line "verdict<tab>case<tab>words" for each case.
export LD_LIBRARY_PATH=$1 EGL_PLATFORM=surfaceless OSUM_VULKAN=$3
MOST_CRASHES=60

round() { # <program> <list>; in the folder of the program
    list=$2; n=0
    cp "$list" left; : > "$list.out"
    while [ -s left ] && [ $n -lt $MOST_CRASHES ]; do
        n=$((n+1))
        ./$1 --deqp-caselist-file=left --deqp-surface-type=pbuffer --deqp-gl-config-name=rgba8888d24s8 --deqp-surface-width=256 \
            --deqp-surface-height=256 --deqp-log-images=disable --deqp-log-shader-sources=disable --deqp-log-filename=log --deqp-watchdog=disable > out 2> err
        cat out >> "$list.out"
        awk -F"'" '/^Test case /{ print $2 }' out > seen
        [ -s seen ] || break
        awk 'NR == FNR { seen[$1] = 1; next } !($1 in seen)' seen left > rest; mv rest left
    done
    awk -F"'" '/^Test case / { if (c) print "Crash\t" c; c = $2; next }
        /^  [A-Z][A-Za-z]+ \(/ { split($0, word, " "); words = $0; sub(/^ *[A-Za-z]* /, "", words); print word[1] "\t" c "\t" words; c = "" }
        END { if (c) print "Crash\t" c }' "$list.out" > "$list.results"
    awk '{ print "Missing\t" $1 }' left >> "$list.results"
}

for api in gles2 gles3 gles31; do [ -s "$2.$api" ] && round deqp-$api "$2.$api"; done
[ -s "$2.khronos" ] && cd glcts.d && round glcts "$2.khronos"
echo "ROUND DONE"
