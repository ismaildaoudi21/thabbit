# ARM32 recognition initialization SIGBUS — 0.1.9 (11)

Date: 9 November 2026 (Europe/Paris).

## Evidence and diagnosis

The owner provided diagnostics from **0.1.8 (10)** on a Samsung **SM-M135F**,
Android 14 / SDK 34, `armeabi-v7a,armeabi`, `process64=false`:

- `last_stage=session-create`, `last_error=none`;
- `previous_exit=native-crash status=7` (SIGBUS);
- the native stack enters through the file-path JNI `OrtSession.createSession`
  overload; its top eight frames are inside `libonnxruntime.so`.

The reported native build ID is
`341593a7a5c35722e8ea835341f147f1cf910c8f`. It exactly matches the ARMv7
library extracted from our signed build-10 AAB. At its faulting PC `0x721bca`,
Thumb disassembly contains:

```text
721bc8: addeq r4, r0, #1
721bca: ldrd  r0, r3, [r4]
```

This follows libc++'s inline-string representation and performs a potentially
unaligned 64-bit load. Nearby scalar hashing and the hash multiplier 31013
match ORT 1.23.0's `GetTensorAttributeHash` / CSE code. The bundled library
and its `.sym` file are stripped; `addr2line` cannot recover internal function
names. Source attribution comes from the instructions, source inspection and
the matching upstream ARM32 bug, rather than recovered debug symbols.
In particular, the INT64 branch adds `0x35003` (`7 * 31013`) after hashing;
7 is ONNX's INT64 type value. The FLOAT-zero branch returns `0x7925` (31013).
Those constants match the source's type-specific scalar hashing exactly.

Microsoft's confirmed issue describes exactly this class of error while
hashing scalar tensor attributes in **CommonSubexpressionElimination**:

- [Issue #27311](https://github.com/microsoft/onnxruntime/issues/27311)
- [Fix #27312](https://github.com/microsoft/onnxruntime/pull/27312)
- [Affected 1.23.0 CSE source](https://github.com/microsoft/onnxruntime/blob/v1.23.0/onnxruntime/core/optimizer/common_subexpression_elimination.cc)

Our unchanged model contains numerous small raw INT64 tensor attributes, which
exercise that code path. This evidence explains why build 10's memory-only
mitigation did not resolve the native closure.

## Targeted correction

For a **32-bit process only**, configure the pinned ONNX Runtime 1.23.0 session
with:

```text
optimization.disable_specified_optimizers=CommonSubexpressionElimination
```

The [1.23.0 session option](https://github.com/microsoft/onnxruntime/blob/v1.23.0/include/onnxruntime/core/session/onnxruntime_session_options_config_keys.h)
filters transformers by name; the CSE apply-once variant uses the same name.
`ALL_OPT`, other graph transformers and thread counts 2/1 remain enabled.
The previous ARM32 memory settings and input-buffer reuse remain. ARM64 keeps
its previous optimization/memory configuration. File-path loading keeps the
176 MB model outside the phone's 192 MiB Java heap as before.

`CtcRuntimeProfile` centralizes the profile used by session configuration and
diagnostic reporting. The ARM32 report now shows
`profile=arm32-low-memory-no-cse` and
`disabled_optimizers=CommonSubexpressionElimination`. Model environment
creation has its own diagnostic stage before session creation.

Quran text, font, model, vocabulary, ayah resources, reciters and download/
privacy behavior are unchanged. No recognition capability is intentionally
removed. No dependency upgrade or new runtime model asset is required.

## Verification

- Four Android host JVM tests pass, including ARM32 CSE exclusion, ARM64
  default preservation and direct audio-buffer bounds/reuse.
- All 119 Flutter tests pass.
- Flutter analysis is clean.
- Desktop CPU test with ORT 1.23.0: the original ARM32 settings and the settings
  with CSE excluded produce bit-identical logits for all six local recitation
  inputs of 1/3/6/1/6/3 seconds. Output shapes and finiteness remain valid.
  Verbose native logs confirm that CSE is absent while other transformers run.
  Windows native logging emits UTF-16LE; decode the log accordingly.
  Local report: `build/crash11/desktop-verification.json`.
- The desktop check establishes output equivalence for those inputs, not ARM
  latency or successful operation on the affected Samsung.

Native probe and release-package results are recorded below.

## Android ARMv7 native probe

`tools/android_ctc_probe.c` calls the same ORT C `CreateSession` API used by the
Java file-path overload, using the exact shipped ARMv7 library and unchanged
model. It can compare build-10 session settings (`legacy`) against the CSE
workaround (`fixed`) without Flutter or microphone permissions. With optional
raw float32 audio, it runs 1/3/6-second inference and prints greedy CTC IDs.

The current Windows emulator frontend rejects ARM32. For this local test, an
isolated AOSP API24 ARMv7 AVD was created under `build/crash11/avd`; its bundled
`qemu-system-armel-headless.exe` was launched directly, with emulator `lib64`
and Qt directories on its process PATH. No visible emulator window is needed.
This is an emulated ARMv7 runtime check, not an Android 14 Samsung device test.

Probe compile command (after downloading the official **v1.23.0** C API and EP
headers to the ignored `build/crash11/native` directory):

```powershell
& C:/Users/PC/AppData/Local/Android/Sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/windows-x86_64/bin/armv7a-linux-androideabi24-clang.cmd -std=c11 -O2 -fPIE -pie -I build/crash11/native tools/android_ctc_probe.c -ldl -o build/crash11/native/ctc-probe
```

The probe needs its binary, `libonnxruntime.so`, model and optional 96,000-sample
16 kHz float32 input in `/data/local/tmp/thabbit-ctc` on the emulator. Run each
mode in a separate process with that directory on `LD_LIBRARY_PATH`. A native
SIGBUS would terminate the probe; Kotlin exception handlers cannot recover it.

The companion `tools/android_ctc_probe_fixture.py` generates a 237-byte ONNX
graph containing raw INT64 tensor attributes. Both legacy/fixed settings load
this fixture on the API24 emulator. The full unchanged model also loads with
legacy settings there (76.488 seconds under software CPU emulation). Thus the
emulator has **not reproduced the Samsung SIGBUS**, despite matching the ABI.
It can verify ARM32 execution, but it cannot establish that the phone's exact
alignment fault is gone. Diagnosis relies on the reported native PC, matching
binary instructions and confirmed upstream bug; Samsung retesting remains
necessary.

Native execution results:

- The first full fixed-profile run completed initialization and inference at
  1, 3 and 6 seconds (13/38/76 CTC frames). After `probe-complete`, the original
  test tool called `dlclose` too early and incurred a separate shutdown
  SIGSEGV. This was a test-harness lifecycle error, not the reported startup
  SIGBUS. Do not count that process as a clean full-run pass.
- The corrected probe keeps ORT loaded until OS process exit. Focused full-model
  startup → 3-second inference → session/environment cleanup tests then pass
  in **both** legacy and fixed modes, each with exit code 0. Their 38 CTC IDs
  are identical and decode to **ملك يوم الدين** from the local Yassin clip.
- A 3-second-only run is selected with a final `3` argument to the probe.
  It uses fresh input data and the same session settings as the corresponding
  app runtime profile.
- Local evidence: `build/crash11/arm32-verification.json`, with raw clean probe
  logs/JSON alongside it. Desktop and ARM use different CPU implementations;
  the equality check is performed before/after CSE exclusion within each
  architecture, not across architectures. Software-emulator durations are
  not phone performance measurements.
- The isolated emulator is stopped after testing. Its AVD and downloaded test
  inputs remain under the ignored `build/crash11` directory for reproduction.

## Retest and rollout

On 2026-11-14 the owner forwarded a tester's report that التسميع now works.
The email does not reconfirm the installed version or every retest step.
The separate report of missing mistake/vibration alerts is tracked in
[`ANDROID_MISTAKE_ALERTS.md`](ANDROID_MISTAKE_ALERTS.md); the owner's successful
red-warning screenshot is from his phone. The native ARM32 fix is unchanged.

Upload the build-11 AAB to the existing open-testing track. The tester should
update through Google Play, retain app data, verify `0.1.9 (11)`, and exercise
model startup, several minutes of recitation, pause/resume and a second session.
Check an ARM64 phone as well. If a closure persists, obtain the updated local
diagnostic report before another initialization and the version-11 native stack.
Production still needs successful testing on the affected Samsung.

## Release artifacts

- Play upload: `release/thabbit-0.1.9-build11.aab` (copy of the release bundle).
  215,988,381 bytes; SHA-256
  `bc76b5190c18f6006eeac8c2fde42859373f1882d4fcfc5d2633d9df0faf9ac1`.
- APK: `build/app/outputs/flutter-apk/app-release.apk`.
  228,851,487 bytes; SHA-256
  `2e84b2ba5d87f109d8106af5ef8c6fc4e318c8bdd650337639f9688ccd4ae1b1`.
- Bundletool 1.18.3 validates the AAB. Both manifests identify version 0.1.9,
  code 11, minimum SDK 24 and target SDK 36.
- Both packages contain six complete native libraries for each of
  `armeabi-v7a` and `arm64-v8a`. ELF headers/dependencies and minimum 16 KB load
  alignment pass; all six protected source/package asset hashes match, and
  there is no bundled MP3 audio. Full metadata:
  `build/compatibility/packages-verification-0.1.9.json`.
- All 393 AAB content entries verify with the existing upload certificate.
  APK Signature Scheme v2 and 16 KB ZIP alignment checks pass. Certificate
  SHA-256: `3217ef9ed9de315da71b5e4541e569da8a2a936a27fed0250822b39c150f5f77`.
- Arabic/English release notes are 279/305 characters under
  `store-assets/google-play/release-notes-0.1.9.txt`.

No Play or website deployment was performed. Update open-test installations
through Play to preserve data and avoid upload-key/app-signing-key mismatches.
