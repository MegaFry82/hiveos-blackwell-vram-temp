# vramtemp

Shows the memory temperature of NVIDIA RTX 50-series (Blackwell) cards on the HiveOS dashboard.

Tested on 6x RTX 5060 Ti (HiveOS 0.6-231, driver 610.43.03). Other 50-series cards should work the same way but have not been tested yet. Please report your results (see docs/COMPATIBILITY.md).

## Quick start

Open the Hive Shell on your rig (no reboot, nothing to apt install). Run these one at a time.

**1. Try it first. This changes nothing:**

```
curl -fsSL https://raw.githubusercontent.com/MegaFry82/hiveos-blackwell-vram-temp/v0.1.0/install.sh | bash -s -- --test
```

You get one row per card: the wrapper's GPU and memory temps next to nvidia-smi's (which usually shows N/A for memory). The wrapper's GPU temp should match nvidia-smi's. If a card shows `-`, do not install; see docs/TROUBLESHOOTING.md.

**2. Install:**

```
curl -fsSL https://raw.githubusercontent.com/MegaFry82/hiveos-blackwell-vram-temp/v0.1.0/install.sh | bash
```

Memory temps appear on the dashboard within a minute or two.

**3. Remove it any time:**

```
curl -fsSL https://raw.githubusercontent.com/MegaFry82/hiveos-blackwell-vram-temp/v0.1.0/install.sh | bash -s -- --uninstall
```

After a HiveOS update the memory temps can disappear, because gpu-stats gets replaced. Run step 2 again; it is safe to re-run.

Treat the numbers as informational until you have seen them move with load (docs/SETUP.md, step 4).

## What it does and how it stays safe

- Reader: RogueSergeant/nvidia-blackwell-vram-temp (MIT), pinned to commit 07c3950, sha256-checked.
- `install.sh` builds a small wrapper in /opt/vramtemp (one line per card: `bus gpu_C mem_C`) and adds a marked block to /hive/sbin/gpu-stats. The block fills `mtemp` only when HiveOS reports it as empty, 0 or non-numeric, and only if the card's GPU temp is within 5 C of the one gpu-stats reports. Cards that already report a memory temp are left alone.
- Safety: gpu-stats is backed up to gpu-stats.vramtemp.bak, checked with `bash -n` before it is replaced, and the wrapper is capped at 5 s. Any failure leaves the stats as they were.
- Want to read the script first? Download it, read it, then run it: `curl -fsSL -o /root/install.sh https://raw.githubusercontent.com/MegaFry82/hiveos-blackwell-vram-temp/v0.1.0/install.sh`, then `bash /root/install.sh --test`. docs/SETUP.md has the details.
- What is verified and what is not: docs/COMPATIBILITY.md.
- Guides: docs/SETUP.md, docs/TROUBLESHOOTING.md, docs/PUBLISHING.md.
- Credit: memory-temperature reading by RogueSergeant (MIT). This add-on is MIT too.
