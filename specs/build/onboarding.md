# Brief: onboarding

Owns: `lib/features/onboarding`, `lib/features/about/about_page.dart`, `lib/features/permissions`, `lib/core/settings/settings_store.dart` (the onboarded flag only), their tests. In `lib/app/routes.dart` and `router.dart` only the onboarding lines.
Read: decisions D5, D19, D22, D23; Kuber's `lib/features/onboarding` (flow, entrance, dots, nav bar, terms page and its consent row); boards `Welcome`, `Setup`, `SetupNotify`, `Permissions`.

Four steps in one pager with Kuber's motion (page slide, entrance, dots, Back, and a primary button that changes its label), honouring the motion setting:
1. **Welcome** (O1): title stays "Bring any file in". Text says Trawl is one app for everything: files, videos and streams, torrents, a browser that finds downloads. Fast, in the background, no account, no ads. Three or four short lines with icons from existing components are fine if they fit at 320 dp.
2. **Set up** (O2): folder, sort by type, theme. The notifications block moves to step 3.
3. **Permissions:** each with its reason and its state, updated on return to the app: notifications (progress and results), unrestricted battery (long downloads), exact alarms (starting at the time you pick). Say it is used only for downloads. Folder: no permission needed. Optional ones (draw over apps, usage access, camera, microphone, location) in one line: asked only when you turn on what needs them. Nothing blocks going on: people can say no, and Google Play forbids forcing it.
4. **Terms:** as in Kuber, two required boxes: "I will only download and share what I have the right to." and "I understand my files and list stay on this phone, and that nobody can recover them for me." Also a line that sharing a torrent shows your network address to others. Privacy policy link (D23). "Agree and start" is off until both are ticked.
A link that opened the app is still handled after the last step. People who already finished setup are not asked again.
About: set `privacyPolicyUrl` to D23 and drop the "isn't published yet" branch.
Tests: goldens light and dark for each step, 320 dp and 200% text, back and forward keep choices, the button stays off until both boxes are ticked, link after onboarding.
