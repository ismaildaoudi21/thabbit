# Android 0.1.10 (build 12) — verified AAB

Built and verified on 2026-11-14 (Europe/Paris).

## Included changes

- The word matcher rejects the reported `حليم` / `حكيم` substitution in both
  word matching and phrase-boundary repair. Article/tanwin forms and joined
  CTC output are covered. See `ANDROID_HAKIM_HALIM.md` for the scope and the
  unknown device-transcript limitation.
- Tafsir/ayah tools and listening use the left arrow to advance and the
  right arrow to return. Quick left/right swipes navigate the ayah card and
  tafsir text; held selection is preserved. Listening page swipes follow
  the same directions. Onboarding is updated.
- The five-confirmation behavior requested by the owner is retained. The
  previously withdrawn two-confirmation/rechecking changes are not included.
- The ARM32 Samsung startup correction and earlier features remain included.

## Artifact and verification

- Play upload: `release/thabbit-0.1.10-build12.aab`.
- Default build output: `build/app/outputs/bundle/release/app-release.aab`.
  Both files have identical SHA-256 hashes.
- Size: 216,000,386 bytes.
- SHA-256: `d7879b1b53ed6fcb1831c02f064533878e349c872eb250cf2d88aa9e4d669fe3`.
- Application ID: `com.iddigitals.quran_warsh_hifdh`; version `0.1.10`,
  version code `12`, minimum SDK `24`, target SDK `36`.
- Bundletool 1.18.3 validates the bundle. The actual dumped manifest has the
  expected version, SDK levels and microphone/internet/vibration permissions.
- All 393 content entries verify with one consistent signer matching the
  existing upload certificate. Certificate SHA-256:
  `3217ef9ed9de315da71b5e4541e569da8a2a936a27fed0250822b39c150f5f77`.
- Both `armeabi-v7a` and `arm64-v8a` contain all six required native libraries.
  ELF architecture, dependencies and minimum 16 KB load alignment pass.
- All six protected Quran/navigation/font/model/vocabulary/resource asset
  hashes match their verified sources. No MP3 recordings are bundled.
- Latest functional verification: 127 Flutter tests pass; static analysis of
  `lib`/`test`, formatting and `git diff --check` are clean. The release build
  succeeds after the version increment. The existing upstream Kotlin-plugin
  migration warning remains non-blocking.
- Arabic and English release notes are under
  `store-assets/google-play/release-notes-0.1.10.txt` (238/269 characters).

Reproduce the build:

```powershell
flutter build appbundle --release --target-platform android-arm,android-arm64 --no-pub --dart-define=THABBIT_ANDROID_RELEASE=0.1.10+12
```

Evidence is saved under `build/compatibility/aab-verification-0.1.10.json`,
`packages-verification-0.1.10.json`, `bundle-validation-0.1.10.log`,
`manifest-0.1.10.xml` and `signature-0.1.10.log`. Build output is in
`build/aab-0.1.10-build12.log`; functional verification is in
`build/android-followup-full-tests.log` and `build/android-followup-analysis.log`.

No Play upload, rollout or website deployment was performed. No new APK was
requested or generated; the existing default APK still belongs to build 11.
Retest the new version through the Play testing track on the affected Samsung
and an ARM64 phone, including the deliberate page-82 substitution and swipe
directions. The original device transcript was unavailable, so acoustic
recognition of that spoken mistake still needs device confirmation.
