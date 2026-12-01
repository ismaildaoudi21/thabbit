# Publishing Android 0.1.7 build 9

Prepared 2026-11-08. This is an update to the existing Play listing for
`com.iddigitals.quran_warsh_hifdh`, not a new app. Nothing has been uploaded,
submitted for review or published by Codex.

## 1. Publish the current privacy policy first

The live `https://appthabbit.com/privacy-policy/` was checked on 2026-11-08.
It responds successfully, but still displays **2 September 2026** and omits
EveryAyah downloads. The previously updated Markdown and in-app policy were
not enough: the standalone website HTML was still old.

The local HTML is now updated in `docs/privacy-policy/index.html`, with a
matching copy in the ignored static export at
`github-pages/privacy-policy/index.html`. Publish the HTML to your existing
website's `/privacy-policy/index.html`, retaining its existing URL. The page
should show **8 November 2026**, name EveryAyah, explain optional HTTPS
downloads, IP/request metadata, offline microphone processing, local audio
storage and deletion. The app's in-app policy already describes these flows.

Open the live URL while signed out after deployment and confirm the new date
and download section appear. In Play Console, open **App content > Privacy
policy** and save/confirm `https://appthabbit.com/privacy-policy/`. A local file
or an updated policy only inside the APK does not update the public website.

## 2. Review Data safety using actual behavior

Open **App content > Data safety > Manage/Edit**. These code-audited facts are
known:

| Item | Current app behavior |
| --- | --- |
| Microphone audio | Processed in local memory; no recording file or upload. On-device-only processing is outside the collected-data declaration. |
| Progress, mistakes, preferences and typed Quran search | Local; not uploaded. |
| Downloaded recitations | Public provider content received by the app, not recordings collected from the user. A download alone is not collection of the user's audio files. |
| Network use | Optional whole-surah download after a button press, directly from EveryAyah over HTTPS. Other core features and saved playback work offline. |
| Accounts and ads | No account creation/login, ads or analytics SDK. Keep Ads = No and App access = all functionality available without login, if the Console asks. |
| Deletion | Users can delete local downloads/progress, clear Android app data or uninstall. This does not delete any provider-side connection logs. There is no app account to delete. |

**The overall collection/sharing Yes/No response is not finalized from code
alone.** EveryAyah receives the connection IP and requested reciter/surah,
plus normal HTTP request metadata. Its actual logging, retention, use and
onward disclosure were not verified. Request those details before claiming
that no user data is collected/shared. Relevant categories may include device
or other IDs and app interactions, depending on actual use; do not select
approximate location just because an IP exists, unless location is inferred.

Questions to establish with the provider: are client IPs, URLs/reciter/surah
and user agents retained; for how long; for which purposes; is location or
profiling inferred; are any parties given the logs; and what deletion process
exists? Do not invent a retention period or claim that local deletion removes
their logs.

Ephemeral processing still needs to be represented in the form when it
involves a required user-data type. It is only ephemeral if memory-only and
kept no longer than servicing the real-time request; server logs do not meet
that description. A user-initiated transfer may have a sharing exception when
the user reasonably expects it, but that does not automatically exempt data
collection. EveryAyah should not be assumed to be a contracted service
provider processing solely under your instructions.

If download-related user data needs declaring, optional collection and app
functionality describe the current app-side design; include any other
provider purposes only when confirmed. HTTPS supports encrypted-in-transit
for the app's downloads. Match deletion and other security answers to the
provider's actual handling. Do not add nonexistent account-deletion or
server-log deletion capabilities to complete the form.

The Android INTERNET permission is already included in build 9. It is a
normal install-time permission and requires no new runtime permission dialog.
Downloading does not itself require a special sensitive-permission
declaration for INTERNET. Microphone permission remains separate.

## 3. Update the store listing

Open **Main store listing**. Keep the existing application identity and
describe the offline/online boundary accurately. Suggested Arabic paragraph:

> القراءة والتسميع والتفسير تعمل دون إنترنت. يتطلب تحميل تسجيلات القراء اتصالًا بالإنترنت لكل سورة، ثم يعمل الاستماع دون اتصال. لا يُرفع صوت الميكروفون إلى الإنترنت.

Do not describe every feature as requiring no internet: optional recitation
downloads need a connection. Review App content's outstanding tasks and
change audience, ads, content rating or app-access declarations only when
the actual corresponding behavior has changed. Confirm the content usage
rights already noted in `THIRD_PARTY_NOTICES.md` and the tafsir source terms
before public distribution; download availability alone is not a rights grant.

## 4. Upload the AAB to internal testing

1. In the existing app, open **Test and release > Testing > Internal testing**.
2. Click **Create new release** (or edit an existing draft).
3. Upload `build/app/outputs/bundle/release/app-release.aab`.
4. Confirm version name **0.1.7**, version code **9** and both ARM ABIs.
   Code 9 must be unused on Play and greater than the versions being replaced;
   if Play has already used it, a new higher-code build is needed.
5. Name the release `0.1.7 (9)` and add the release notes from
   `store-assets/google-play/release-notes-0.1.7.txt`, using the language tags
   shown by your listing. Each prepared language is under 500 characters.
6. Save, review and start the internal test using the buttons shown by Console.
7. Add/select your testers and use the Play opt-in link. Install/update through
   Google Play for the authoritative signing and delivery test.

Use the **AAB** for this Play upload. The universal APK is a separate direct
testing artifact and includes both ABIs, so it is larger than the per-device
Play delivery. Do not create a new listing or change signing keys for this
update. If an upload-key mismatch is reported, resolve it against the existing
listing's upload certificate instead of creating another app.

## 5. Check the affected phone and an existing ARM64 phone

Once the bundle is processed, open **Device catalog** and inspect
SM-E135F / `m13` against build 9. Confirm the ABI exclusion is removed and
check for any other Console exclusions. Test installation on the actual
Samsung, then model initialization and microphone recognition, automatic
page turns, a full-surah download, offline replay in airplane mode, selected
range/repeat, cancellation and deleting downloads. Test an existing-user
update and retention of reading progress on ARM64 too.

Local verification already passes 114 tests, clean analysis, bundletool
validation, both simulated device profiles, both complete native-library sets,
protected asset hashes and signatures. Real Samsung installation/inference
is still unverified. Check the Play pre-launch report where available.

## 6. Release to production

After the tests and disclosures are ready, promote the tested release from
internal testing to production if Console offers that action; otherwise open
**Test and release > Production > Create new release** and select build 9
from the library. Reuse the tested artifact instead of uploading another copy
with the same version code.

Review the release notes, countries and device coverage, resolve blocking
errors and select a staged rollout percentage (for example 10%). Use
**Publishing overview** to send the pending changes for review. If managed
publishing is enabled, explicitly publish the approved changes when ready.
The Console may combine some of these steps according to the current release
state. Expand the rollout after monitoring Android vitals, crashes/ANRs,
download failures and feedback; approval and propagation are not immediate
guarantees.

## Primary sources

- Google Play release procedure: https://support.google.com/googleplay/android-developer/answer/9859348?hl=en
- Internal testing: https://support.google.com/googleplay/android-developer/answer/9845334
- Staged rollouts: https://support.google.com/googleplay/android-developer/answer/6346149
- Review and managed publishing: https://support.google.com/googleplay/android-developer/answer/9859654
- Data safety definitions and form: https://support.google.com/googleplay/android-developer/answer/10787469?hl=en
- User Data and privacy-policy requirements: https://support.google.com/googleplay/android-developer/answer/10144311?hl=en
- Android normal network permissions: https://developer.android.com/training/basics/network-ops/connecting
