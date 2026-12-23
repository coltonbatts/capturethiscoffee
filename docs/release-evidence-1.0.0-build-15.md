# Capture This 1.0.0 (15) release evidence

Opened December 23, 2026. Status: **signed for App Store Connect locally, not uploaded.**

- Contents: the general label maker and the capturethis.com restyle, on top of `f839bc4`
  on `claude/ui-redesign-031c57`, plus the version change below.
- Build 14 is the highest recorded upload. App Store Connect was not checked, so
  confirm 15 is unused before uploading.
- Version changed together in `pubspec.yaml` and the About screen. Bluetooth
  permission wording now says "print labels" instead of "print coffee cup labels".
- Flutter analysis clean; all 391 tests pass. Only the two About-based screenshot
  baselines changed, by the build digit. Label baselines are unchanged.
- The archive reports `1.0.0 (15)` / `com.capturethis.ctcprinter`, has a valid
  signature and non-exempt encryption false. It embeds one Supabase host, and the
  only embedded JWT role is `anon`. The `niim_blue_flutter: 1.0.1` pin is retained.

## Signed file

- The first export failed with `PLA Update available`. After the Account Holder
  accepted the updated agreement, the same archive exported with the checked-in options.
- `mobile/build/ios/ipa/ctc_printer.ipa`, 24,224,204 bytes; SHA-256
  `806b4e97be7079a55723d0e5515caf4e369df27048bc6312af4a9ea793532e7c`.
- Verified in the IPA: `1.0.0 (15)`, Apple Distribution signature, expected team,
  `get-task-allow=false`, one Supabase host and only the `anon` role.

## Still open

- Paper checks: a new design, a photo or logo, a mid-print disconnect, a coffee order.
- TestFlight upload and group assignment, each only on the owner's go-ahead.
- App Store 1.0 was last recorded as rejected under 2.1.0 App Completeness.
