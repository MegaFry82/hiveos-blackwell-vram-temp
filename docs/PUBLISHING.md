# Publishing this repo (maintainer notes)

1. github.com -> New repository. Name e.g. `hiveos-blackwell-vram-temp`. Start Private; make it Public when ready
   (the one-line `curl` install only works for public repos).
2. Upload everything in this folder (keep the .github folder): Add file -> Upload files, drag the contents, Commit.
   Hidden folders may not show in Finder: press Cmd+Shift+. to reveal `.github`.
3. Edit LICENSE and put your name in the copyright line.
4. Replace `<USER>/<REPO>/<TAG>` in README.md with your values.
5. Releases -> Draft a new release -> tag `v0.1.0`. In the notes list `sha256sum install.sh`.
   Pin the one-line install to the tag, not `main`.
6. Actions tab: the "tests" workflow should pass on the first run.
7. Consider opening an issue on the upstream repo (RogueSergeant/nvidia-blackwell-vram-temp) saying it works on 5060 Ti.

Changing install.sh: re-run `tests/run-tests.sh` (CI does this) and re-test on a rig before tagging.
