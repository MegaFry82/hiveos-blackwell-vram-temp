#!/usr/bin/env bash
# vramtemp: show RTX 50-series GDDR7 memory temp in HiveOS. See README.
#   bash install.sh [--test | --uninstall]      or:  curl ... | bash -s -- --test
set -u
SRC_URL="https://raw.githubusercontent.com/RogueSergeant/nvidia-blackwell-vram-temp/07c3950fec1d25b2fd864d21bc1cc53cfd4051f0/blackwell_vram_temp.c"
SRC_SHA256="561fe1116197e77eeb8096f2927253b92d6731c2ce0da68b1428e867a5a6748f"
DEST=/opt/vramtemp
GS="${GPUSTATS:-/hive/sbin/gpu-stats}"
BEGIN='# >>> vramtemp (managed by vramtemp install.sh) >>>'
END='# <<< vramtemp <<<'
READ_RE='read busid index status temp speed power cload mload jtemp mtemp msg'
ANCHOR_RE='^[[:space:]]*put_stats "\$1" "\$temp" "\$speed" .*"\$cload" "\$jtemp" "\$mtemp"'
CLEAN=""
trap 'rm -rf $CLEAN' EXIT

die() { echo "vramtemp: $*" >&2; exit 1; }
tmpf() { # tmpf VAR [mktemp args]: sets VAR to a new temp path, removed on exit
  local _v=$1 _t; shift
  _t=$(mktemp "$@") || die "mktemp failed"
  CLEAN="$CLEAN $_t"; printf -v "$_v" %s "$_t"
}
need_root() { [ "$(id -u)" = 0 ] || die "run as root"; }

write_wrapper() { # $1 = dir
cat > "$1/vt_wrapper.c" <<'WRAP_EOF'
/* vramtemp wrapper: one line per card "<bus> <gpu_C> <mem_C>"; reuses the
 * ioctl helpers of the upstream reader (MIT, RogueSergeant). Set VT_DEBUG=1
 * to see why a card was skipped. */
#define main upstream_main
#include "blackwell_vram_temp.c"
#undef main
#include <glob.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <ctype.h>

/* Child: sample one card; on success write int[2] {gpu_C, mem_C} to ofd. */
static int read_card(int minor, int ofd)
{
    char path[64];
    snprintf(path, sizeof path, "/dev/nvidia%d", minor);
    int fd = open("/dev/nvidiactl", O_RDWR);
    if (fd < 0) { fprintf(stderr, "open nvidiactl: %s\n", strerror(errno)); return 2; }
    int gfd = open(path, O_RDWR);
    if (gfd < 0) { fprintf(stderr, "open %s: %s\n", path, strerror(errno)); close(fd); return 2; }
    int rc = 3, mfd = -1;
    void *map = MAP_FAILED;
    size_t maplen = 0;
    NvHandle hClient = 0, hDevice = 0xD0D00001, hSub = 0x5D000001, hRusd = 0x00DE0001;

    NV0000_ALLOC_PARAMETERS cp; memset(&cp, 0, sizeof cp);
    if (rm_alloc(fd, 0, 0, &hClient, NV01_ROOT_CLIENT, &cp, sizeof cp, "client")) goto out_close;
    NV0080_ALLOC_PARAMETERS dp; memset(&dp, 0, sizeof dp);
    dp.deviceId = minor;
    if (rm_alloc(fd, hClient, hClient, &hDevice, NV01_DEVICE_0, &dp, sizeof dp, "device")) goto out_client;
    NV2080_ALLOC_PARAMETERS sp; memset(&sp, 0, sizeof sp);
    sp.subDeviceId = 0;
    if (rm_alloc(fd, hClient, hDevice, &hSub, NV20_SUBDEVICE_0, &sp, sizeof sp, "subdevice")) goto out_device;
    NV00DE_ALLOC_PARAMETERS rp; memset(&rp, 0, sizeof rp);
    rp.polledDataMask = NV00DE_RUSD_POLL_THERMAL;
    if (rm_alloc(fd, hClient, hSub, &hRusd, RM_USER_SHARED_DATA, &rp, sizeof rp, "rusd")) goto out_sub;
    RUSD_REQUEST_DATA_POLL_PARAMS poll; memset(&poll, 0, sizeof poll);
    poll.polledDataMask = NV00DE_RUSD_POLL_THERMAL;
    if (rm_control(fd, hClient, hRusd, NV00DE_CTRL_CMD_REQUEST_DATA_POLL, &poll, sizeof poll, "poll")) goto out_rusd;

    mfd = open("/dev/nvidiactl", O_RDWR);
    if (mfd < 0) goto out_rusd;
    nv_ioctl_nvos33_parameters_with_fd m; memset(&m, 0, sizeof m);
    m.params.hClient = hClient; m.params.hDevice = hSub; m.params.hMemory = hRusd;
    m.params.length = sizeof(NV00DE_SHARED_DATA);
    m.params.flags = NVOS33_FLAGS_ACCESS_READ_ONLY;
    m.fd = mfd;
    if (ioctl(fd, NV_IOWR(NV_ESC_RM_MAP_MEMORY, nv_ioctl_nvos33_parameters_with_fd), &m) < 0 ||
        m.params.status != NV_OK) { fprintf(stderr, "map memory failed\n"); goto out_rusd; }
    long pg = sysconf(_SC_PAGESIZE);
    maplen = ((size_t)sizeof(NV00DE_SHARED_DATA) + (pg - 1)) & ~((size_t)pg - 1);
    map = mmap(NULL, maplen, PROT_READ, MAP_SHARED, mfd, 0);
    if (map == MAP_FAILED) { fprintf(stderr, "mmap: %s\n", strerror(errno)); goto out_rusd; }

    volatile NV00DE_SHARED_DATA *sd = (volatile NV00DE_SHARED_DATA *)map;
    RUSD_TEMPERATURE g, mem;
    int gv = 0, mv = 0;
    for (int i = 0; i < 16; i++) {           /* ~1.6 s max */
        gv = rusd_read_temp(sd, RUSD_TEMPERATURE_TYPE_GPU, &g);
        mv = rusd_read_temp(sd, RUSD_TEMPERATURE_TYPE_MEMORY, &mem);
        if (gv && mv) break;
        msleep(100);
    }
    if (gv && mv) {
        double gc = (double)(NvS32)g.temperature / 256.0;
        double mc = (double)(NvS32)mem.temperature / 256.0;
        if (gc > 0 && gc < 150 && mc > 0 && mc < 150) {
            int v[2] = { (int)(gc + 0.5), (int)(mc + 0.5) };
            if (write(ofd, v, sizeof v) == (ssize_t)sizeof v) rc = 0;
        } else fprintf(stderr, "implausible values gpu=%.1f mem=%.1f\n", gc, mc);
    } else fprintf(stderr, "no valid sample (gpu=%d mem=%d)\n", gv, mv);
    munmap(map, maplen);
out_rusd:   rm_free(fd, hClient, hSub, hRusd);
out_sub:    rm_free(fd, hClient, hDevice, hSub);
out_device: rm_free(fd, hClient, hClient, hDevice);
out_client: rm_free(fd, hClient, hClient, hClient);
out_close:
    if (mfd >= 0) close(mfd);
    close(gfd); close(fd);
    return rc;
}

struct job { pid_t pid; int fd, done, st; char bus[32]; };

int main(void)
{
    glob_t gl;
    int dbg = getenv("VT_DEBUG") != NULL;
    if (glob("/proc/driver/nvidia/gpus/*/information", 0, NULL, &gl) != 0) return 1;
    struct job *j = calloc(gl.gl_pathc + 1, sizeof *j);
    if (!j) return 1;
    size_t nj = 0;

    for (size_t k = 0; k < gl.gl_pathc; k++) {
        FILE *f = fopen(gl.gl_pathv[k], "r");
        if (!f) continue;
        char line[256], bus[32] = "";
        int minor = -1;
        while (fgets(line, sizeof line, f)) {
            char *v = strchr(line, ':');
            if (!v) continue;
            v++;
            while (*v == ' ' || *v == '\t') v++;
            if (!strncmp(line, "Device Minor", 12)) minor = atoi(v);
            else if (!strncmp(line, "Bus Location", 12)) {
                char *c = strchr(v, ':');          /* "0000:01:00.0" -> "01:00.0" */
                if (c) v = c + 1;
                size_t n = strcspn(v, " \t\r\n");
                if (n >= sizeof bus) n = sizeof bus - 1;
                for (size_t i = 0; i < n; i++) bus[i] = tolower((unsigned char)v[i]);
                bus[n] = 0;
            }
        }
        fclose(f);
        if (minor < 0 || !bus[0]) continue;

        int pf[2];
        if (pipe(pf)) continue;
        pid_t p = fork();
        if (p < 0) { close(pf[0]); close(pf[1]); continue; }
        if (p == 0) {
            close(pf[0]);
            if (!dbg && !freopen("/dev/null", "w", stderr)) _exit(4);
            _exit(read_card(minor, pf[1]));
        }
        close(pf[1]);
        j[nj].pid = p; j[nj].fd = pf[0];
        snprintf(j[nj].bus, sizeof j[nj].bus, "%s", bus);
        nj++;
    }

    /* all cards sampled in parallel; each gets the same 2 s budget */
    size_t left = nj;
    for (int i = 0; i < 200 && left; i++) {
        for (size_t n = 0; n < nj; n++)
            if (!j[n].done && waitpid(j[n].pid, &j[n].st, WNOHANG) == j[n].pid) { j[n].done = 1; left--; }
        if (left) usleep(10000);
    }
    for (size_t n = 0; n < nj; n++) {
        if (!j[n].done) {
            kill(j[n].pid, SIGKILL);
            waitpid(j[n].pid, NULL, WNOHANG);
            if (dbg) fprintf(stderr, "%s: gave up after 2 s\n", j[n].bus);
        } else if (WIFEXITED(j[n].st) && WEXITSTATUS(j[n].st) == 0) {
            int v[2];
            if (read(j[n].fd, v, sizeof v) == (ssize_t)sizeof v)
                printf("%s %d %d\n", j[n].bus, v[0], v[1]);
        } else if (dbg) fprintf(stderr, "%s: failed (status 0x%x)\n", j[n].bus, j[n].st);
        close(j[n].fd);
    }
    free(j);
    globfree(&gl);
    return 0;
}
WRAP_EOF
}

write_block() { # $1 = output file
cat > "$1" <<'BLK_EOF'
# >>> vramtemp (managed by vramtemp install.sh) >>>
if [[ -x @DEST@/vt ]]; then
  _vt_f=/run/.vramtemp.$$
  find /run -maxdepth 1 -name '.vramtemp.*' -mmin +0.5 -delete 2>/dev/null || true
  [[ -e $_vt_f ]] || timeout -s9 5 @DEST@/vt > "$_vt_f" 2>/dev/null || true
  if [[ ! $mtemp =~ ^[0-9]+([.][0-9]+)?$ ]] || (( 10#${mtemp%.*} == 0 )); then
    _vt_l=$(awk -v b="${busids[$1]}" 'tolower($1)==tolower(b){print; exit}' "$_vt_f" 2>/dev/null) || true
    read -r _vt_b _vt_g _vt_m <<< "$_vt_l" || true
    _vt_t=${temp%.*}
    if [[ $_vt_g =~ ^[0-9]+$ && $_vt_m =~ ^[0-9]+$ && $_vt_t =~ ^[0-9]+$ ]] \
       && (( 10#$_vt_m > 0 && 10#$_vt_g - 10#$_vt_t <= 5 && 10#$_vt_t - 10#$_vt_g <= 5 )); then
      mtemp=$_vt_m
    fi
  fi
fi 2>/dev/null
# <<< vramtemp <<<
BLK_EOF
sed -i "s|@DEST@|$DEST|g" "$1"
}

build() { # $1 = dir
  command -v gcc >/dev/null || die "gcc not found"
  command -v curl >/dev/null || die "curl not found"
  mkdir -p "$1" || die "cannot create $1"
  curl -fsS -m 30 -o "$1/blackwell_vram_temp.c" "$SRC_URL" || die "download failed"
  [ "$(sha256sum "$1/blackwell_vram_temp.c" | cut -d' ' -f1)" = "$SRC_SHA256" ] || die "source checksum mismatch"
  write_wrapper "$1"
  ( cd "$1" && gcc -O2 -Wall -o vt vt_wrapper.c ) || die "build failed"
}

# Markers must be balanced (0/0 or 1/1) before we touch anything.
check_markers() { # $1 = file
  local b e
  b=$(grep -cxF "$BEGIN" "$1"); e=$(grep -cxF "$END" "$1")
  [ "$b" = "$e" ] && [ "$b" -le 1 ] || die "unbalanced vramtemp markers in $1; nothing changed"
}

strip_block() { # $1 in, $2 out
  awk -v b="$BEGIN" -v e="$END" '$0==b{s=1;next} $0==e{s=0;next} !s' "$1" > "$2"
}

replace_gs() { # $1 = new file (already bash -n checked): keep perms, swap in
  chmod --reference="$GS" "$1" && chown --reference="$GS" "$1" 2>/dev/null
  mv -f "$1" "$GS" || die "could not replace $GS"
}

do_test() {
  command -v nvidia-smi >/dev/null || echo "vramtemp: nvidia-smi not found (wrapper only)" >&2
  tmpf T -d /tmp/vramtemp-test.XXXXXX
  build "$T"
  W="$T/wrapper.out"
  VT_DEBUG=1 timeout -s9 10 "$T/vt" > "$W"
  S="$T/smi.out"
  : > "$S"
  command -v nvidia-smi >/dev/null &&
    nvidia-smi --query-gpu=pci.bus_id,temperature.gpu,temperature.memory --format=csv,noheader,nounits > "$S" 2>&1
  echo "bus       wrapper gpu/mem   nvidia-smi gpu/mem"
  awk -v wf="$W" 'FILENAME==wf{w[$1]=$2"/"$3; next}
       { n=split($0,f,/, */); if (n<3) {print "nvidia-smi: " $0; next}
         k=tolower(substr(f[1],length(f[1])-6)); printf "%-9s %-17s %s/%s\n", k, (k in w)?w[k]:"-", f[2], f[3]; seen[k]=1 }
       END{ for (k in w) if (!(k in seen)) printf "%-9s %-17s (not in nvidia-smi)\n", k, w[k] }' "$W" "$S"
  [ -s "$W" ] || echo "vramtemp: wrapper returned no cards (see messages above)" >&2
}

do_install() {
  need_root
  [ -f "$GS" ] || die "$GS not found"
  grep -qF "$READ_RE" "$GS" || die "$GS does not look like the expected HiveOS gpu-stats; nothing changed"
  check_markers "$GS"
  tmpf B -d "$(dirname "$DEST")/.vramtemp-build.XXXXXX"
  build "$B"
  tmpf S1; tmpf S2 "$(dirname "$GS")/.gpu-stats.XXXXXX"; tmpf BL
  strip_block "$GS" "$S1"
  ln=$(grep -nE "$ANCHOR_RE" "$S1" | cut -d: -f1)
  case "$ln" in ''|*[!0-9]*) die "expected exactly 1 put_stats line, found: $(echo ${ln:-none}); nothing changed";; esac
  write_block "$BL"
  { head -n $((ln-1)) "$S1"; cat "$BL"; tail -n +"$ln" "$S1"; } > "$S2"
  bash -n "$S2" || die "patched gpu-stats failed syntax check; nothing changed"
  grep -qxF "$BEGIN" "$S2" || die "internal error: block not inserted"
  grep -qxF "$BEGIN" "$GS" || cp -p "$GS" "$GS.vramtemp.bak" || die "backup failed"
  chmod 755 "$B"; rm -rf "$DEST"; mv "$B" "$DEST" || die "could not install $DEST"
  replace_gs "$S2"
  echo "vramtemp installed. Backup of original: $GS.vramtemp.bak"
}

do_uninstall() {
  need_root
  if [ -f "$GS" ]; then
    check_markers "$GS"
    if grep -qxF "$BEGIN" "$GS"; then
      tmpf S1 "$(dirname "$GS")/.gpu-stats.XXXXXX"
      strip_block "$GS" "$S1"
      bash -n "$S1" || die "gpu-stats failed syntax check after removal; nothing changed"
      replace_gs "$S1"
    fi
  fi
  rm -rf "$DEST"
  rm -f /run/.vramtemp.*
  echo "vramtemp removed."
}

case "${1:-}" in
  "")          do_install ;;
  --test)      do_test ;;
  --uninstall) do_uninstall ;;
  *) die "usage: install.sh [--test|--uninstall]" ;;
esac
