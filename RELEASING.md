# Releasing Snappy

## Where things live

| What | Where |
|---|---|
| Source code (private) | this folder |
| Website | `public/docs/` → <https://lmai5.github.io/snappy/> (GitHub Pages) |
| Downloads | <https://github.com/lmai5/snappy/releases> (`public/` is that repo's checkout) |
| Donations | Ko-fi, one page shared with Paneshift (`KOFI_URL` in `public/docs/index.html`) |

Snappy is free. The app's **Support Snappy…** menu item opens the website's `#support` section, so the
donation link can change without an app update. The GitHub Sponsor button comes from
`public/.github/FUNDING.yml`.

## Each release

1. Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Resources/Info.plist`.
2. Run `Scripts/release.sh`: universal archive, Developer ID signing via the Xcode account (team
   `FK934N379W`), notarization, stapling, Gatekeeper check, and `build/release/Snappy-<version>.zip`.
3. Publish (the stable `Snappy.zip` name keeps the website's "latest" download link working):
   ```bash
   cp build/release/Snappy-X.Y.zip build/release/Snappy.zip
   cd public && gh release create vX.Y ../build/release/Snappy.zip ../build/release/Snappy-X.Y.zip \
       --title "Snappy X.Y" --notes "…"
   ```

## Notes

- If `release.sh` fails with "PLA Update available", "No signing certificate Developer ID Application"
  or "403 … required agreement is missing", Apple has new terms: the account holder accepts them at
  <https://appstoreconnect.apple.com/business> (Agreements must all say Active), then rerun.
- Notarization uploads to Apple; a sandboxed shell fails here with "NWPOSIXError error 1". Run it with
  network access.
- Dev builds (`./build.sh`, Apple Development certificate) and release builds (Developer ID) have
  different signatures, so macOS keeps separate Accessibility / Screen Recording grants for each. Use
  `Scripts/uninstall.sh` to reset before testing the release build's first-run flow.
- No Mac App Store: Snap Assist uses private SkyLight calls (`SkyLight.swift`) to focus a single
  window without raising the rest of its app, and the App Store doesn't allow private APIs.
- Requires macOS 14 or later.
