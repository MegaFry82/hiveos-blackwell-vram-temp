# Setup guide

You need root on the rig, internet access, and gcc (HiveOS has it). No reboot, no apt installs.

This is the longer version, with a local copy of the script. The README has shorter one-line commands that skip step 1.

## 1. Get install.sh onto the rig
Easiest: in the Hive Shell, download it straight from GitHub with this one command, then continue with step 2:

`curl -fsSL -o /root/install.sh https://raw.githubusercontent.com/MegaFry82/hiveos-blackwell-vram-temp/v0.1.0/install.sh`

If you only have the file on your computer, do NOT paste it into the Hive web shell: that terminal
flattens line breaks and truncates long pastes, producing a broken one-line file. Use one of these:

- **HTTP from your computer (no SSH needed).** On the computer: `cd ~/Downloads && python3 -m http.server 8000`.
  Find its IP (macOS: `ipconfig getifaddr en0`). On the rig, as one line:
  `curl -fsS -o /root/install.sh http://<computer-ip>:8000/install.sh`. Stop the server with Ctrl+C afterwards.
- **scp.** `scp install.sh root@<rig-ip>:/root/install.sh` (needs SSH running on the rig:
  `systemctl start ssh`). Rig IP: run `hostname -I` in the Hive Shell.

Check the copy: `wc -l /root/install.sh; bash -n /root/install.sh && echo ok`.

## 2. Dry run (changes nothing)
`bash /root/install.sh --test`
Expected: a table, one row per card, wrapper gpu/mem next to nvidia-smi gpu/mem. nvidia-smi
usually shows N/A for memory. The wrapper GPU temp should equal nvidia-smi's. A row with `-` for the
wrapper means that card failed; the lines above the table say why. If no cards work, do not install.

## 3. Install
`bash /root/install.sh`, then in a separate command `gpu-stats | head -c 600` and look at the `mtemp` list.
Memory temps appear in the dashboard within a minute or two. Type commands one at a time; pasting
several lines at once into the web shell runs them together.

## 4. Check it behaves like a memory sensor
- Fans: set one card's fan lower for a few minutes; both core and memory should rise. Restore after.
- Stop the miner: temperatures should fall, memory slightly slower than core.
- Optional: infrared thermometer on the backplate behind the memory; use it for trend only.
Treat the values as informational until you have seen them move with load. Do not base alerts on them.

## 5. Remove
`bash /root/install.sh --uninstall` removes only the marked block and /opt/vramtemp.
`gpu-stats.vramtemp.bak` is the pre-patch copy and is left in place.

## After a HiveOS update
If memory temps disappear, gpu-stats was probably replaced. Re-run `bash install.sh`.
