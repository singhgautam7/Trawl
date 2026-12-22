# Play Console steps for the owner

Checked on 22 December 2026 against Google's pages. Where a page did not answer something, it says so under "Not answered". Do the steps in order.

## At a glance: every permission in the release build

Read from the merged manifest on 22 December 2026. Only the first row needs a form that we know of.

| Permission | Why Trawl has it | In Play Console |
|---|---|---|
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC` | Keeps a download going on Android 10 to 13 | **Declare it, with a video** (step 5) |
| `SCHEDULE_EXACT_ALARM` | Starts the queue at the time the person set | No form found. Granted in Android's settings (step 7) |
| `PACKAGE_USAGE_STATS` | Whole-phone data limit, only when turned on | No form found (step 9) |
| `SYSTEM_ALERT_WINDOW` | Floating progress window, only when turned on | No form found (step 8) |
| `RUN_USER_INITIATED_JOBS` | Downloads on Android 14 and up | No form found (step 6) |
| `CAMERA`, `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `ACCESS_COARSE_LOCATION` | A website in the browser asks for them | No form for these. Explain in the reviewer notes (step 10) |
| `POST_NOTIFICATIONS` | Progress and results | Nothing |
| `INTERNET`, `ACCESS_NETWORK_STATE`, `WAKE_LOCK`, `RECEIVE_BOOT_COMPLETED` | Downloading, and carrying on after a restart | Nothing |

## 1. Account and app

1. Open [Play Console](https://play.google.com/console) and create the app: name "Trawl: Download Manager", language, App, Free.
2. Closed testing rule for new personal accounts: [help page](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en). The account needs a closed test with at least 12 testers, all opted in for 14 days in a row. Testers who leave before 14 days do not count, and rejoining restarts their count. Then press "Apply for production" on the Dashboard and answer the three sections: the test, the app, and production readiness. Review takes up to 7 days. This applies to personal accounts created after 13 November 2023. Skip it if the account is an organisation account.

## 2. App signing

[Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756?hl=en).

1. Make an upload key with `keytool`. Keep the keystore and passwords safe and out of git.
2. Fill `android/key.properties` (read by `android/app/build.gradle.kts`). Without it the release build is signed with debug keys, so never upload that build.
3. Upload the first bundle. The app is enrolled in Play App Signing and Google keeps the app signing key. If the upload key is lost, ask for an upload key reset on the Play app signing page.
4. Build the bundle with `flutter build appbundle --release`.

## 3. Target API level

[Policy](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en). New apps and updates must target API 36 or higher from 31 August 2026. Trawl targets 36 (`targetSdk = 36`). An extension to 1 November 2026 existed for older apps, and does not matter for a new one. Nothing to do.

## 4. 16 KB pages

[Android guide](https://developer.android.com/guide/practices/page-sizes). Apps targeting API 35 or higher must support 16 KB pages on 64-bit devices. From 1 February 2027, updates that do not will be blocked.

1. Check the release APK or bundle: `zipalign -c -P 16 -v 4 app.apk`, and read each `.so` with `llvm-objdump -p lib.so | grep LOAD` (alignment must be `2**14`).
2. Expected: the AGP and NDK 28 used here are aligned by default. The main native files are the Flutter engine and libtorrent4j. All were aligned to 16 KB when measured on arm64 (`specs/build/status.md`). Check the final bundle again.
3. Test on a 16 KB emulator image: `adb shell getconf PAGE_SIZE` must print `16384`.

## 5. Foreground service declaration (dataSync)

[Policy](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en). In Play Console: Monitor and improve, Policy and programs, App content, Foreground service permissions.

The form asks, for each service type, for: what the feature does, what happens to the person if the system delays or stops it, a video link, and a use case. Choose "Network transfer: upload or download". The video must show the person starting a download.

Google recommends user-initiated data transfer jobs (step 6) instead of `dataSync` for transfers the person starts. Trawl uses them on Android 14 and up, and a foreground service as the fallback on Android 10 to 13. Declare `dataSync` for that fallback.

The video is ready: [`playstore/foreground-service-demo.mp4`](playstore/foreground-service-demo.mp4) (48 seconds, captions, no sound). Recorded on 22 December 2026 on an Android 11 emulator, where Trawl always uses this service, and checked that `TransferService` was in the foreground. It shows: paste a link, start, leave the app, progress in the notification, pause, resume, finished, open the file. About one second was cut where the emulator's video player showed garbled colours. Record it again if these screens change much.

1. Upload it to YouTube as **Unlisted** (reviewers can't open a private one). Title: "Trawl: foreground service demo".
2. Put this in the description, as the sample file's licence asks: "Sample file: Sintel trailer, (c) Blender Foundation, durian.blender.org, CC BY 3.0."
3. Paste the link in the form under data sync.

Fill the form with:

- Use case: network transfer, upload or download.
- What it does: "Downloads files the person chooses, and keeps going when they leave the app. A notification shows progress, with pause and resume."
- If it is interrupted: "The download stops when the person leaves the app, and they have to come back and resume it."

## 6. User-initiated data transfer jobs

[Android guide](https://developer.android.com/develop/background-work/background-tasks/uidt). The permission is `RUN_USER_INITIATED_JOBS`. The jobs must be scheduled while the app is visible, or under the allowed conditions on that page, and show a notification.

Not answered: the Play Console foreground service page and the permissions policy page do not mention this permission, and Android's guide does not mention a Play declaration. No form has been found for it. Check the App content list in the console when you reach it, and if a form appears, use the same demo video.

## 7. Exact alarms

[Permissions policy](https://support.google.com/googleplay/android-developer/answer/9888170?hl=en). `USE_EXACT_ALARM` is restricted to apps whose core feature is alarms, timers or calendar events, and needs a declaration. Trawl is neither. It uses `SCHEDULE_EXACT_ALARM`, which the person grants in settings, only when they turn on the scheduler. Do not put `USE_EXACT_ALARM` in the manifest. The policy page names `SCHEDULE_EXACT_ALARM` only as the alternative and does not ask for a declaration for it. See also [Android's note](https://developer.android.com/about/versions/14/changes/schedule-exact-alarms): on Android 14 and up it is off by default for new installs.

## 8. Drawing over other apps (SYSTEM_ALERT_WINDOW)

Same [permissions policy](https://support.google.com/googleplay/android-developer/answer/9888170?hl=en). Not answered: the page names it only as an example of a special permission and says to send the person to the system settings page to approve it. It gives no other rule and no declaration form. Trawl asks only when the person turns on the feature that draws over other apps, and opens the system settings page.

## 9. Usage access (PACKAGE_USAGE_STATS)

Not answered: neither [permissions policy page](https://support.google.com/googleplay/android-developer/answer/9888170?hl=en) mentions `PACKAGE_USAGE_STATS`. It is a special permission the person grants on Android's usage access page. Trawl uses it only for the whole-phone data limit, when the person turns that on. Before release, search the console's App content list for a form that names it, and keep the use clear in the privacy policy (it is).

## 10. Camera, microphone and location, and permissions Trawl does not request

Camera, microphone and approximate location are there only for websites in the browser. Trawl asks when a site asks, and never in the background. The [location page](https://support.google.com/googleplay/android-developer/answer/9799150?hl=en) wants a declaration for background location only, which Trawl doesn't have. The permissions policy page wasn't seen to name a form for camera or microphone. Reviewers may ask why a download manager has them, so the reviewer notes in step 13 say it.

Not requested:


- `MANAGE_EXTERNAL_STORAGE`: [policy](https://support.google.com/googleplay/android-developer/answer/9888170?hl=en) allows it only if the Storage Access Framework and other platform ways cannot support the core feature, and needs a declaration. Trawl uses MediaStore and a folder the person picks, which are enough, so it does not ask.
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`: Android's [Doze guide](https://developer.android.com/training/monitoring-device-state/doze-standby) says Play policy prohibits requesting a direct exemption unless the core function is harmed, and its table of acceptable cases lists messaging, safety, task automation and device companion apps, not download managers. It says most apps should send the person to the battery optimisation settings page instead. Trawl does that (D5). Not answered: the Play Console help page that lists the permitted cases was not found by search, so the wording above comes from Android's guide.
- Make sure no library puts either one in the merged manifest: check `build/app/outputs/logs/manifest-merger-release-report.txt`.

## 11. Ad blocking, device and network abuse

[Policy](https://support.google.com/googleplay/android-developer/answer/9888379?hl=en). Points that touch Trawl:

- Apps may not block or interfere with another app's ads. Trawl blocks only inside its own browser. The page does not say whether blocking inside an app's own browser is allowed. Not answered. Keep it opt-in, off for other apps, and say so in the notes for reviewers.
- Apps may not download executable code (dex, native files) from outside Google Play. Trawl downloads only what the person asks for and never runs it. Block lists are text.
- Do not offer a proxy for third parties. Trawl's private DNS is the person's own choice and is not a proxy.
- A WebView with a JavaScript interface must not load untrusted pages. Trawl has none (`addJavascriptInterface` is not used). Its page script can only send text about the links it found, through a message listener, and pages can't call anything in the app.
- Protected (DRM) media is refused. State that in the reviewer notes.
- [Intellectual property](https://support.google.com/googleplay/android-developer/answer/9888072?hl=en): apps may not encourage copyright infringement, and saving streams without permission is one of its examples. It doesn't mention torrents or download managers. So the listing, screenshots and demo video must show only files that are free to share (Debian, Blender films), and never name a video site.

## 12. App content forms

1. Privacy policy: add the hosted URL of `PRIVACY_POLICY.md`.
2. Data safety: answers are in `specs/playstore.md`. Help: [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en). The form is needed for closed tracks too, but not for internal-only tracks, and needs a privacy policy even if nothing is collected.
3. Content rating: [help](https://support.google.com/googleplay/android-developer/answer/9859655?hl=en). Go to App content, Content rating, Start, give an email, choose the category (utility), answer every question, then Submit. Answer honestly that the app has a browser that can open any web page.
4. Ads: No ads. Target audience: 18 and over is the safest. News app: No. Government app: No.
5. App access: all features work without a login. Nothing to give reviewers.

## 13. Listing and release

1. Paste the texts from `specs/playstore.md`.
2. Upload the icon, feature graphic and screenshots.
3. Release to closed testing first (step 1), then production.
4. Reviewer notes: Trawl is a download manager. It downloads only what the person chooses. It has no accounts, no ads and no analytics. Protected media is refused and there is no support for specific video sites. Blocking is only inside the in-app browser. Camera, microphone and approximate location are used only when a website the person opens in the in-app browser asks for them, and only after they allow it. Torrents start only when the person adds one.

## Not answered, in short

- A Play declaration for `RUN_USER_INITIATED_JOBS`.
- Any Play rule for `SYSTEM_ALERT_WINDOW` beyond "use the settings page".
- Any Play rule for `PACKAGE_USAGE_STATS`.
- The Play help page for `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (the rule is taken from Android's guide).
- Whether ad blocking inside an app's own browser is allowed.
