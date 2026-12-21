# Requirements

- **What ships:** everything tagged v1 and v1.1 in `../trawl-study/specs/01_feature_parity.md`, except torrents, which show "Coming soon" (D7).
- **What never ships:** YouTube, site-specific extractors, DRM, copy-protection bypass, accounts, ads, analytics, crash SDKs.
- **Added by the design:** speed test (D1).
- **Settings:** the 226 rows in `assets/settings.json`: 223 from the catalogue plus three Kuber Appearance rows the design draws.
- **Free:** `Entitlements.isEnabled(feature)` returns true for everything. There is no billing library.
- **Speed:** first frame under 150 ms, no slow frames while scrolling with three downloads running, at most two on a tab switch. Judged on a profile build on a real phone.
