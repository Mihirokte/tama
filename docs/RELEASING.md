# Releasing tama

tama is open source; downloads are GitHub Releases on `Mihirokte/tama`. Each release ships a stripped, universal DMG and its SHA-256 checksum.

```sh
TAMA_VERSION=1.0.1 scripts/build-app.sh --dmg      # build/tama-1.0.1.dmg + .sha256 (stripped, no debug hooks)
gh release create v1.0.1 build/tama-1.0.1.dmg build/tama-1.0.1.dmg.sha256 \
  --repo Mihirokte/tama --title "tama 1.0.1" --notes "What changed…"
```

Never ship a `--debug-hooks` build: it lets other processes drive tama.
Before a public release, check: `nm` shows only runtime symbols, and `strings … | rg /Users/` finds nothing.
Releases are ad-hoc signed until a Developer ID is set up; then add `codesign --options runtime` with the Developer ID and `xcrun notarytool submit --wait` + `xcrun stapler staple` on the DMG.
