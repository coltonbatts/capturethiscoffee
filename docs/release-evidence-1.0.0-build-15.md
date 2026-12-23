# Capture This 1.0.0 (15) release evidence

Opened December 23, 2026. Status: **signed for App Store Connect locally, not uploaded.**

- Contents: the general label maker and the capturethis.com restyle, on top of `f839bc4`
  on `claude/ui-redesign-031c57`, plus the version change below.
- App Store Connect checked on December 23: build 14 is the latest upload; 15 is unused.
- Version changed together in `pubspec.yaml` and the About screen. Bluetooth
  permission wording now says "print labels" instead of "print coffee cup labels".
- Flutter analysis clean; all 391 tests pass. Only the two About-based screenshot
  baselines changed, by the build digit and the About wording. Label baselines are unchanged.
- The archive reports `1.0.0 (15)` / `com.capturethis.ctcprinter`, has a valid
  signature and non-exempt encryption false. It embeds one Supabase host, and the
  only embedded JWT role is `anon`. The `niim_blue_flutter: 1.0.1` pin is retained.

## Signed file

- The first export failed with `PLA Update available`. After the Account Holder
  accepted the updated agreement, the same archive exported with the checked-in options.
- `mobile/build/ios/ipa/ctc_printer.ipa`, 24,224,116 bytes; SHA-256
  `5952bfee23cde1e23291518e0f8dd941d331418a9650e900c0be45525304fffe`.
- Rebuilt the same day, before any upload, with new About wording that describes the
  label maker. This file replaces the first signed one.
- Verified in the IPA: `1.0.0 (15)`, Apple Distribution signature, expected team,
  `get-task-allow=false`, one Supabase host and only the `anon` role.

## Still open

- Paper checks: a new design, a photo or logo, a mid-print disconnect, a coffee order.
- TestFlight upload, only on the owner's go-ahead. The internal `Main` group receives
  every new build automatically, so uploading also delivers it.
- App Store 1.0 (build 13) is still rejected under Guideline 2.1, Information Needed.
