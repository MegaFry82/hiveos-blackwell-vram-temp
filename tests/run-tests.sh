#!/usr/bin/env bash
# Installer tests against a mock gpu-stats. Needs root, internet and gcc.
# WRITES TO /opt/vramtemp and /run: run in CI or on a scratch machine, never on a live rig.
set -u
[ "${VT_TEST_OK:-}" = 1 ] || { echo "refusing: set VT_TEST_OK=1 (this touches /opt/vramtemp)"; exit 2; }
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 2; }
I=$(cd "$(dirname "$0")/.." && pwd)/install.sh
W=$(mktemp -d)
trap 'rm -rf "$W" /opt/vramtemp /run/.vramtemp.*' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok    $1"; }
bad() { fail=$((fail+1)); echo "FAIL  $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
nl=$'\n'

mkmock() { # $1 = path
  cat > "$1" <<'MOCK'
#!/bin/bash
declare -a busids=("01:00.0" "0A:00.0" "03:00.0")
nvidia_stats() {
  IFS=";" read busid index status temp speed power cload mload jtemp mtemp msg < <( echo "$MOCK" | grep -i "00000000:${busids[$1]}" )
  put_stats "$1" "$temp" "$speed" `printf %.0f "$power"` "$cload" "$jtemp" "$mtemp"
}
put_stats() { echo "put_stats $*"; }
for i in 0 1 2; do nvidia_stats $i; done
MOCK
  chmod 750 "$1"
}
stats() { # args: "temp;mtemp" per card (cards: 01:00.0, 0A:00.0, 03:00.0)
  local buses=(01:00.0 0A:00.0 03:00.0) i=0 c
  for c in "$@"; do
    printf '00000000:%s;%d;0;%s;40;100;99;99;0;%s;\n' "${buses[$i]}" "$i" "${c%%;*}" "${c#*;}"; i=$((i+1))
  done
}
run() { rm -f /run/.vramtemp.*; MOCK="$(stats "$@")" bash "$GPUSTATS"; }
fakevt() { printf '#!/bin/bash\n%s\n' "$1" > /opt/vramtemp/vt; chmod +x /opt/vramtemp/vt; }
base() { MOCK="$(stats "$@")" bash "$W/orig"; }   # what stats print without the add-on
reset() { cp -p "$W/orig" "$GPUSTATS"; rm -f "$GPUSTATS.vramtemp.bak"; rm -rf /opt/vramtemp; }

mkmock "$W/gpu-stats"; cp -p "$W/gpu-stats" "$W/orig"; export GPUSTATS="$W/gpu-stats"

echo "== install"
bash "$I" >/dev/null 2>&1
check "marker block inserted once"        '[ "$(grep -c ">>> vramtemp" "$GPUSTATS")" = 1 ]'
check "permissions kept (750)"            '[ "$(stat -c %a "$GPUSTATS")" = 750 ]'
check "backup equals original"            'cmp -s "$W/orig" "$GPUSTATS.vramtemp.bak"'
check "binary installed"                  '[ -x /opt/vramtemp/vt ]'
bash "$I" >/dev/null 2>&1
check "re-run keeps one block"            '[ "$(grep -c ">>> vramtemp" "$GPUSTATS")" = 1 ]'
check "re-run keeps clean backup"         'cmp -s "$W/orig" "$GPUSTATS.vramtemp.bak"'
check "patched file passes bash -n"       'bash -n "$GPUSTATS"'
check "no temp files left"                '[ -z "$(ls -A "$W" | grep "^\.gpu-stats")" ]'

echo "== behaviour (fake wrapper output: 01:00.0 52/88, 0a:00.0 61/90, 03:00.0 80/95)"
fakevt 'echo "01:00.0 52 88"; echo "0a:00.0 61 90"; echo "03:00.0 80 95"'
out=$(run "50;" "60;0" "78;N/A")
check "empty mtemp filled"                'echo "$out" | grep -q "^put_stats 0 50 .* 88$"'
check "0 mtemp filled (bus case-insensitive)" 'echo "$out" | grep -q "^put_stats 1 60 .* 90$"'
check "N/A mtemp filled"                  'echo "$out" | grep -q "^put_stats 2 78 .* 95$"'
out=$(run "50.0;[N/A]" "60;70" "70;0")
check "[N/A] and decimal temp filled"     'echo "$out" | grep -q "^put_stats 0 50.0 .* 88$"'
check "existing mtemp kept"               'echo "$out" | grep -q "^put_stats 1 60 .* 70$"'
check "gpu temp >5 C apart is rejected"   'echo "$out" | grep -q "^put_stats 2 70 .* 0$"'
fakevt 'exit 1'
out=$(run "50;" "60;" "75;"); ref=$(base "50;" "60;" "75;")
check "failing wrapper: stats unchanged"  '[ "$out" = "$ref" ]'
fakevt 'sleep 30'
t0=$(date +%s); out=$(run "50;" "60;" "75;"); dt=$(( $(date +%s) - t0 ))
check "hanging wrapper: one 5 s cap, not per card (took ${dt}s)" '[ "$dt" -ge 4 ] && [ "$dt" -le 8 ]'
check "hanging wrapper: stats unchanged"  '[ "$out" = "$ref" ]'
rm -f /opt/vramtemp/vt
out=$(run "50;" "60;" "75;")
check "missing wrapper: stats unchanged"  '[ "$out" = "$ref" ]'

echo "== uninstall"
bash "$I" --uninstall >/dev/null 2>&1
check "gpu-stats restored byte-for-byte"  'cmp -s "$W/orig" "$GPUSTATS"'
check "/opt/vramtemp removed"             '[ ! -e /opt/vramtemp ]'
bash "$I" --uninstall >/dev/null 2>&1
check "second uninstall is harmless"      '[ $? = 0 ] && cmp -s "$W/orig" "$GPUSTATS"'

echo "== refusals (file and /opt must stay untouched)"
refuse() { # $1 name, $2 file content producer
  reset; eval "$2" > "$GPUSTATS"; chmod 750 "$GPUSTATS"; cp -p "$GPUSTATS" "$W/before"
  bash "$I" >/dev/null 2>&1; rc=$?
  check "$1" '[ $rc != 0 ] && cmp -s "$W/before" "$GPUSTATS" && [ ! -e /opt/vramtemp ]'
}
refuse "anchor line missing"     'sed "s/\"\$mtemp\"\$//" "$W/orig"'
refuse "duplicate anchor lines"  'cat "$W/orig"; grep put_stats "$W/orig" | head -1'
refuse "not a gpu-stats file"    'echo "echo hi"'
refuse "bad syntax after patch"  'cat "$W/orig"; echo "if then fi ("'
refuse "unbalanced markers"      'cat "$W/orig"; echo "# >>> vramtemp (managed by vramtemp install.sh) >>>"'
reset
sed 's/^SRC_SHA256="./&0/' "$I" > "$W/bad.sh"
bash "$W/bad.sh" >/dev/null 2>&1; rc=$?
check "checksum mismatch aborts, nothing installed" '[ $rc != 0 ] && cmp -s "$W/orig" "$GPUSTATS" && [ ! -e /opt/vramtemp ]'
check "no build dirs left in /opt"        '[ -z "$(ls -A /opt | grep vramtemp-build)" ]'
check "usage error on bad argument"       '! bash "$I" --bogus >/dev/null 2>&1'

echo; echo "passed: $pass  failed: $fail"
[ "$fail" = 0 ]
