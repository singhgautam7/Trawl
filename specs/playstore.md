# Play Store listing

Counts were checked with a script on 22 December 2026. Torrents ship in the first release (D20).

## Title (23 of 30)

Trawl: Download Manager

## Short description (69 of 80)

Fast, private downloads. Resume, queue, schedule. No ads, no account.

## Full description (1991 of 4000)

```text
Trawl is a download manager for Android. Give it a link, or open a web page, and it brings the files home. It is fast, it picks up where it left off, and it keeps everything on your phone.

DOWNLOAD FASTER
- Splits a file into parts and fetches them at once
- Resumes after a lost connection, a restart or a pause
- Tells you plainly why a download failed and what to try

STAY IN CONTROL
- Queue downloads and set how many run at once
- Schedule downloads for the night, or for Wi-Fi only
- Set speed limits and a data limit
- Pause, resume, retry and reorder from the app, the notification, a widget or a Quick Settings tile

FIND FILES ON ANY PAGE
- A built-in browser lists the files a page offers
- Share a link to Trawl from any app, or paste one
- Add many links at once
- Optional blocking of ads and trackers in the browser, with a block list you choose

STREAMS
- Saves HLS and DASH streams and joins their parts into one MP4 where the sound and picture allow it

TORRENTS
- Opens magnet links and .torrent files, and lets you pick which files to get
- You decide whether and how long to share

YOUR FILES, YOUR FOLDERS
- Pick any folder, or use Downloads
- Sort by type, rename, open, share and clean up
- Backup and restore your list when you ask

Download only what you have the right to. Protected (DRM) media is refused.

PRIVATE BY DESIGN
- No account, no ads, no analytics
- Your list, links and history never leave the phone
- Trawl connects only to addresses you open or download from, and to the few services you turn on
- Clear settings for the clipboard, notifications and battery, each with a reason

LOOKS LIKE YOUR PHONE
- Material You colours, light, dark and pure black themes
- Smooth, calm motion that follows your phone's settings

Also included: a speed test, download statistics, and per-site settings.

WHY "TRAWL"
A trawl is a net pulled slowly through the water. It gathers everything in its path. Trawl does the same with a web page: it gathers the files.
```

## What's new (132 of 500)

First release. Fast, resumable downloads, a built-in browser that finds files on a page, queue and schedule, and no ads or accounts.

## Category and tags

- App category: Tools. Free, no in-app purchases, no ads.
- Tags (pick up to five that Play offers): Download manager, File manager, Browsers, Utilities, Productivity.
- Contact email: singhgautam.dev@gmail.com. Website: none for now. Privacy policy URL: `PRIVACY_POLICY.md` in the public GitHub repo (D17).

## Screenshots

Phone, at least 2 and up to 8. Use the boards in `specs/design/Trawl-project` as the guide. Take them on a real build with the sample data off.

1. Downloads list with three active downloads
2. Add link sheet
3. Browser finder listing files on a page
4. Download details with parts
5. Queue and schedule
6. Folders and file sorting
7. Theme choices, light and dark
8. About: "A net, drawn slowly"

Also needed: icon 512 x 512, feature graphic 1024 x 500. Tablet screenshots are optional.

## Data safety answers

Source: [Data safety help](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en). "Collected" means sent off the device. Trawl keeps its data on the phone and runs no server.

| Question | Answer |
|---|---|
| Does the app collect or share any user data types? | No |
| Is all data encrypted in transit? | Not applicable, as nothing is collected. If the form insists, answer Yes: the app uses HTTPS for its own requests, though a link the person chooses may be plain HTTP |
| Can people ask for data to be deleted? | Not applicable. All data is on the phone and is removed by clearing data or uninstalling |
| Privacy policy | Required. Link the hosted `PRIVACY_POLICY.md` |
| Data types (all 14 groups) | None collected, none shared |

Notes on single answers (checked against the help page on 22 December 2026):

- **The browser.** Data a page collects needs declaring only when the app controls that page. People browse the open web in Trawl, so it doesn't.
- **Camera, microphone, approximate location.** Android's permissions exist only so a website can ask. The site gets the data, not the developer. Answer No, and explain it in the reviewer notes.
- **Torrents.** Trackers and other people sharing the same torrent see the phone's network address. It goes to them, not to the developer, and only after the person adds a torrent. The page has no example for this; `PRIVACY_POLICY.md` says it plainly.

Open points before release:

- The speed test uses Cloudflare (D16). Trawl sends no results, but Cloudflare sees the network address, as any website does. Check the data safety form wording against this before release.
- Block list addresses and Google Safe Browsing (through WebView) are fetched by the phone. Neither sends data to the developer, so the answer stays No.
- Do not ship any SDK that sends data off the phone without re-answering this form.
