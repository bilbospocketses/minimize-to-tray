# Vendored build dependencies

Binaries needed to build `minimize-to-tray.exe`, vendored into the repo per the
project's Local-Dependencies-Only policy. The repo is self-contained: anyone
with a clone can build without installing AutoHotkey.

| File | Version | Size | Source | Pin (SHA256) |
| --- | --- | ---: | --- | --- |
| [`autohotkey/v2.0.35/AutoHotkey64.exe`](autohotkey/v2.0.35/AutoHotkey64.exe) | v2.0.35 | 1.10 MB | [github.com/AutoHotkey/AutoHotkey @ v2.0.35](https://github.com/AutoHotkey/AutoHotkey/releases/tag/v2.0.35) (`AutoHotkey_2.0.35.zip` member) | `e4177faaf1e41bf75e1bb6ad16ad89707e8c540d980ea5b2e1c4f0121958bc06` |
| [`autohotkey/v2.0.35/LICENSE-AutoHotkey.txt`](autohotkey/v2.0.35/LICENSE-AutoHotkey.txt) | v2.0.35 | 18 KB | same | `2f37ec8a6e912402a7d79ea03e5e33eacf54d1bf1fc7e3b0eab3a69bd8b23252` |
| [`autohotkey/v2.0.35/AutoHotkey-2.0.35-source.zip`](autohotkey/v2.0.35/AutoHotkey-2.0.35-source.zip) | v2.0.35 | 1.80 MB | [github.com/AutoHotkey/AutoHotkey @ v2.0.35](https://github.com/AutoHotkey/AutoHotkey/tree/v2.0.35) (GitHub's archive of the tag, commit `9c6890ca8930dd03be537649a3c71400dce5ac9a`) | `610e4bd1bc6df4c226db4bf6efd848c5e9faa3f5fdd181934ecc244511cb8451` |
| [`autohotkey/ahk2exe/v1.1.37.02a2/Ahk2Exe.exe`](autohotkey/ahk2exe/v1.1.37.02a2/Ahk2Exe.exe) | v1.1.37.02a2 | 972 KB | [github.com/AutoHotkey/Ahk2Exe @ Ahk2Exe1.1.37.02a2](https://github.com/AutoHotkey/Ahk2Exe/releases/tag/Ahk2Exe1.1.37.02a2) (`Ahk2Exe1.1.37.02a2.zip` member) | (zip pin) `c29b8c3a5124850d79fc9e66e2ca79677c377d7f31631ad3022ba159c5d9e3be` |
| [`autohotkey/ahk2exe/v1.1.37.02a2/LICENSE-Ahk2Exe.txt`](autohotkey/ahk2exe/v1.1.37.02a2/LICENSE-Ahk2Exe.txt) | — | <1 KB | [github.com/AutoHotkey/Ahk2Exe @ master/COPYING](https://github.com/AutoHotkey/Ahk2Exe/blob/master/COPYING) | — |

`AutoHotkey_2.0.35.zip` has sha256 `d7f5b40cfadcdab20cf3f1534d0a27bc7cc1a269731e4c4dad8525ca018f1e45`, which
matches the digest GitHub shows for the release asset. Upstream does not sign `AutoHotkey64.exe`, and its notes for
this version list no checksum.

`AutoHotkey-2.0.35-source.zip` is not needed to build. It is the source of the bundled runtime, and `build.ps1` copies it into
`dist/` for the release. The build stops when it does not have the sum in the table.

## Licenses

- **AutoHotkey v2**: its licenses and those of the parts inside it are in [`../THIRD-PARTY-NOTICES.md`](../THIRD-PARTY-NOTICES.md). `AutoHotkey64.exe` is the base that Ahk2Exe makes `minimize-to-tray.exe` from, so it is inside the app.
- **Ahk2Exe** is licensed under [WTFPL v2](autohotkey/ahk2exe/v1.1.37.02a2/LICENSE-Ahk2Exe.txt). Used only at build time; not bundled into the compiled output.

The `minimize-to-tray.ahk` source itself is licensed under MIT (see [`../LICENSE`](../LICENSE)).

## Refreshing vendored binaries

If a version bump is needed, the canonical commands (run from the repo root in PowerShell 5.1+):

```powershell
# AutoHotkey runtime
$url = 'https://github.com/AutoHotkey/AutoHotkey/releases/download/v<NEW_VERSION>/AutoHotkey_<NEW_VERSION>.zip'
# Download, verify SHA256, extract, copy AutoHotkey64.exe + license.txt into a new
# dependencies/autohotkey/v<NEW_VERSION>/ folder. Update build.ps1's $ahkVer.

# AutoHotkey source, of exactly the same version
$url = 'https://github.com/AutoHotkey/AutoHotkey/archive/refs/tags/v<NEW_VERSION>.zip'
# Save it beside the runtime as AutoHotkey-<NEW_VERSION>-source.zip and put its SHA256 into the
# table above. Update the version and the parts under "AutoHotkey" in THIRD-PARTY-NOTICES.md.

# Ahk2Exe compiler
$url = 'https://github.com/AutoHotkey/Ahk2Exe/releases/download/Ahk2Exe<NEW_VERSION>/Ahk2Exe<NEW_VERSION>.zip'
# Download, verify SHA256, extract Ahk2Exe.exe into a new
# dependencies/autohotkey/ahk2exe/v<NEW_VERSION>/ folder. Refetch COPYING from master.
# Update build.ps1's $a2eVer.
```

The old version folder may be deleted in the same commit, OR kept around briefly during validation.
