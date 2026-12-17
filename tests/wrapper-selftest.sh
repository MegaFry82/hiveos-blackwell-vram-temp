#!/usr/bin/env bash
# Tests the wrapper's fork/timeout/ordering logic with fake cards (no GPU needed).
# Builds the real wrapper source from install.sh, swaps the per-card reader for a fake.
set -u
[ "${VT_TEST_OK:-}" = 1 ] || { echo "refusing: set VT_TEST_OK=1"; exit 2; }
I=$(cd "$(dirname "$0")/.." && pwd)/install.sh
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
source <(sed '/^case /,$d' "$I")
build "$W/b" || exit 1
mkdir -p "$W/proc"
mk() { mkdir -p "$W/proc/$1"; printf 'Model: \t\tNVIDIA GeForce RTX 5060 Ti\nBus Location: \t %s\nDevice Minor: \t %s\n' "$1" "$2" > "$W/proc/$1/information"; }
mk 0000:01:00.0 0; mk 0000:0A:00.0 1; mk 0000:0B:00.0 2; mk 0000:0c:00.0 3
# minor 1 hangs, minor 2 fails, 0 and 3 succeed
sed -e 's/static int read_card(int minor, int ofd)/static int real_read_card(int minor, int ofd)/' \
    -e "s#/proc/driver/nvidia/gpus/\*/information#$W/proc/*/information#" \
    -e "s#\"blackwell_vram_temp.c\"#\"$W/b/blackwell_vram_temp.c\"#" \
    -e '/^struct job/i static int read_card(int minor,int ofd){ int v[2]; if(minor==1){sleep(30);return 0;} if(minor==2) return 3; v[0]=45+minor;v[1]=88+minor; return write(ofd,v,sizeof v)==sizeof v?0:1; }' \
    "$W/b/vt_wrapper.c" > "$W/test.c"
gcc -w -O2 -o "$W/test" "$W/test.c" || { echo "FAIL compile"; exit 1; }
t0=$(date +%s.%N); "$W/test" > "$W/out" 2> "$W/err"; t1=$(date +%s.%N)
fail=0
exp=$'01:00.0 45 88\n0c:00.0 48 91'
[ "$(cat "$W/out")" = "$exp" ] && echo "ok    only the two working cards are printed, in order, bus lowercased" || { echo "FAIL output: $(cat "$W/out")"; fail=1; }
[ ! -s "$W/err" ] && echo "ok    nothing on stderr without VT_DEBUG" || { echo "FAIL stderr not empty"; fail=1; }
dt=$(echo "$t1 - $t0" | bc -l 2>/dev/null || awk "BEGIN{print $t1-$t0}")
awk -v d="$dt" 'BEGIN{exit !(d>=1.9 && d<=3.5)}' && echo "ok    hung card given up after ~2 s (took ${dt}s)" || { echo "FAIL timing ${dt}s"; fail=1; }
VT_DEBUG=1 "$W/test" 2>&1 >/dev/null | grep -q "gave up after 2 s" && echo "ok    VT_DEBUG reports the hung card" || { echo "FAIL debug message"; fail=1; }
pgrep -f "$W/test" >/dev/null && { echo "FAIL leftover processes"; fail=1; } || echo "ok    no leftover processes"
sed -i "s#$W/proc/#$W/none/#" "$W/test.c"; gcc -w -o "$W/test2" "$W/test.c"; "$W/test2" >/dev/null; [ $? = 1 ] && echo "ok    no NVIDIA cards: exit 1, no output" || { echo "FAIL no-card exit"; fail=1; }
exit $fail
