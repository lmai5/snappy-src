# Releasing Snappy

## Where things live

| What | Where |
|---|---|
| Source code (private) | this folder |
| Website | `public/docs/` → <https://lmai5.github.io/snappy/> (GitHub Pages) |
| Downloads | <https://github.com/lmai5/snappy/releases> (`public/` is that repo's checkout) |
| Payments, license keys | Lemon Squeezy |

The app's **Buy** button opens the website's `#buy` section, so the checkout link can change without an app update.

## One-time setup (owner)

1. **Public repo and website**
   - Create the public repo `lmai5/snappy` and make `public/` its checkout:
     ```bash
     cd public && git init -b main && git add . && git commit -m "Snappy website"
     gh repo create lmai5/snappy --public --source . --push
     ```
   - Turn on GitHub Pages: Settings → Pages → Deploy from branch `main`, folder `/docs`.
   - Add `public/docs/hero.png` (a screenshot of Snap Assist) before announcing; the page
     references it.
2. **Lemon Squeezy product** (same store as Paneshift)
   - Add a product "Snappy", price **$1.99**, one-time payment, with **License keys** on
     (activation limit e.g. 3 Macs, no expiry). Attach `Snappy.zip` as the product file.
3. **Open sales**: paste the checkout link into `CHECKOUT_URL` in `public/docs/index.html`, then
   commit and push `public/`.
4. **Recommended before 1.0 ships**: set `productID` in `Sources/Snappy/Licensing.swift` to the
   Snappy product's ID. Both apps share a store, so without it a Paneshift key would also unlock Snappy.

Fees: Lemon Squeezy keeps 5% + $0.50 per sale, so a $1.99 sale nets about $1.39.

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
4. Replace the product file in Lemon Squeezy with the new zip.

## Notes

- Dev builds (`./build.sh`, Apple Development certificate, `OWNER_BUILD`) and release builds
  (Developer ID, trial active) have different signatures, so macOS keeps separate Accessibility /
  Screen Recording grants for each. Use `Scripts/uninstall.sh` to reset before testing the release
  build's first-run flow.
- No Mac App Store: Snap Assist uses private SkyLight calls (`SkyLight.swift`) to focus a single
  window without raising the rest of its app, and the App Store doesn't allow private APIs.
- Requires macOS 14 or later.
