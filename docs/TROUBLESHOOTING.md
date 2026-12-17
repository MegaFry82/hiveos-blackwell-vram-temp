# Troubleshooting

| Symptom | Meaning / fix |
|---|---|
| `usage: install.sh [--test|--uninstall]` | Extra text got onto the command line (often two commands pasted together). Run commands one at a time. |
| `source checksum mismatch` / `download failed` | The rig cannot reach raw.githubusercontent.com, or the pinned file changed. Nothing was installed. |
| `does not look like the expected HiveOS gpu-stats` / `expected exactly 1 put_stats line` | HiveOS changed gpu-stats. Nothing was changed. Open an issue with your HiveOS version and the output of `grep -n "put_stats\|read busid" /hive/sbin/gpu-stats`. |
| `--test` row shows `-` for the wrapper | That card failed. Messages above the table give the reason (`gave up after 2 s`, `no valid sample`, ioctl/NV status errors). Driver may differ from the tested 610.43.03. |
| Memory temps vanished after an update | gpu-stats was replaced. Re-run `bash install.sh`. |
| Memory temp stays 0 on one card | Its GPU temp differed by more than 5 C from nvidia-smi's at that moment, or its wrapper line is missing. Run `/opt/vramtemp/vt` to see. |
| Web shell paste produced a one-line file | Known limitation of the Hive web shell; use the HTTP or scp method in SETUP.md. |

Useful checks: `/opt/vramtemp/vt` (live wrapper output), `VT_DEBUG=1 /opt/vramtemp/vt` (reasons for skipped cards),
`grep -c "vramtemp" /hive/sbin/gpu-stats` (is the block present).
