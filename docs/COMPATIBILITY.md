# Compatibility

## Intended for
NVIDIA RTX 50-series (Blackwell) cards on HiveOS. Only the RTX 5060 Ti has been verified (below).

## Verified
| Item | Value |
|---|---|
| GPUs | 6x RTX 5060 Ti 16 GB (Gigabyte, MSI, ZOTAC), Samsung GDDR7 |
| HiveOS | 0.6-231, kernel 6.6.0-hiveos #60, Ubuntu 22.04.5 |
| Driver | NVIDIA 610.43.03 |
| Dry run | All 6 cards returned values; wrapper GPU temp equalled nvidia-smi on every card |
| Reboot | Memory temps present after reboot with nothing to start |
| Fan test (all fans to 100%) | Memory temp fell 4-8 C on every card, tracking the core drop |

## Not verified
- Other 50-series cards (5070, 5070 Ti, 5080, 5090 and so on). The upstream reader was tested on an RTX 5090 (driver 610.43.02), so they are expected to work, but nobody has confirmed it with this add-on. The desktop RTX 5050 uses GDDR6 instead of GDDR7, which makes it a further unknown.
- That the MEMORY slot is the memory-junction sensor (no independent ground truth; nvidia-smi shows N/A).
- Memory-clock test: raising one card from 810 to 13801 MHz did not change power or temperature visibly; the
  pearlhash workload barely uses memory bandwidth, so the test was inconclusive.
- Other drivers and other HiveOS versions.
- Surviving a HiveOS system update (re-run the installer).
- Multi-day runtime.

Please report results as an issue: HiveOS version, driver, GPU model(s), and the `--test` output.
