# Play Store release checklist for ثَبِّتْ

Android package: `com.iddigitals.quran_warsh_hifdh`

> Package names are permanent in Google Play. If a Play Console app was already
> created with the previous package, create a new Play Console app before the
> first publication. Do not upload another debug-signed bundle.

## 1. Create a private upload key

Run these commands once in PowerShell. The keystore must stay outside the
repository.

```powershell
New-Item -ItemType Directory -Path 'C:\Users\PC\Documents\AndroidKeys'
keytool -genkeypair -v `
  -keystore 'C:\Users\PC\Documents\AndroidKeys\thabbit-upload-key.jks' `
  -alias upload `
  -keyalg RSA `
  -keysize 4096 `
  -validity 10000
```

Use a long, unique password. Back up the `.jks`, alias, store password, and key
password in two encrypted locations. Never commit the keystore or passwords.

## 2. Configure this checkout

Copy the included template:

```powershell
Copy-Item android\key.properties.example android\key.properties
notepad android\key.properties
```

Set the real values:

```properties
storeFile=C:/Users/PC/Documents/AndroidKeys/thabbit-upload-key.jks
storePassword=YOUR_PRIVATE_STORE_PASSWORD
keyAlias=upload
keyPassword=YOUR_PRIVATE_KEY_PASSWORD
```

`android/key.properties`, `*.jks`, and `*.keystore` are ignored by Git. The
Gradle release task refuses to run without the private configuration and never
falls back to the Android debug key.

## 3. Build and verify the release bundle

Increase `version: 0.1.0+1` in `pubspec.yaml` for every Play update, then run:

```powershell
flutter clean
flutter pub get
flutter analyze
flutter test
flutter build appbundle --release
```

The output is:

`build/app/outputs/bundle/release/app-release.aab`

Verify its signature:

```powershell
jarsigner -verify -verbose -certs build\app\outputs\bundle\release\app-release.aab
keytool -list -v -keystore 'C:\Users\PC\Documents\AndroidKeys\thabbit-upload-key.jks' -alias upload
```

The certificate must be the private upload certificate, not `Android Debug`.

## 4. Enable Play App Signing

1. Create the app in Play Console with the exact package
   `com.iddigitals.quran_warsh_hifdh`.
2. Accept the Play App Signing terms during app creation/first release.
3. For a new Play-only app, let Google generate and protect the app-signing key.
4. Upload the AAB signed with the local upload key. Google verifies the upload
   certificate and signs delivered APKs with the separate app-signing key.
5. Download/save both public certificates shown under **Test and release >
   Setup > App signing**. Public certificates are safe to share; private keys
   and passwords are not.

If the same signing identity must be used outside Google Play, review the
multi-store key options before accepting the default Google-generated key.

## 5. Publish the privacy policy for free

GitHub Pages supplies a free public HTTPS subdomain. A custom `.com` domain is
normally paid, but it is not required by Google Play.

Follow GitHub's user-site quickstart. Your existing résumé at
An existing personal or portfolio site can remain unchanged:

1. Use the GitHub Pages repository connected to `appthabbit.com`. If it
   already exists, clone/open that repository instead of creating a duplicate.
2. Find the Markdown file that contains the CV front matter and keep it
   unchanged.
3. Copy this project's `docs/privacy-policy.md` beside the CV Markdown file.
   For the common Academic Pages layout this produces
   `_pages/privacy-policy.md` beside `_pages/cv.md`.
4. Commit and push the new Markdown file. Jekyll uses its
   `permalink: /privacy-policy/` front matter to generate the public URL.
5. In the repository, open **Settings > Pages** and choose **Deploy from a
   branch**, branch `main`, folder `/ (root)`.
6. Wait for the deployment and verify this URL while signed out of GitHub:

   `https://appthabbit.com/privacy-policy/`

The in-app privacy screen and Android browser button already use that URL. Do
not upload the app until the URL returns the policy without login, redirects,
geographic restrictions, or a 404.

In Play Console, add the same URL under **Policy > App content > Privacy
policy**, and complete **Data safety** from the behavior of the final bundle.
The current app processes microphone audio on-device, stores progress locally,
has no accounts/ads/analytics, and does not request Android Internet access.
Re-check these declarations if any SDK or network feature is added.
