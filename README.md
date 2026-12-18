# AFL Scorer

Simple AFL score tracking app for iPad/iPhone (SwiftUI, iOS 16+).

Features: tournaments with rounds and scheduled matches, auto round-robin fixture,
teams and players saved on the device, quarter timer (settable), goal/behind scoring that
asks for the player, scorers list, undo, live ladder, six soft colour themes.

## Build the IPA
1. Create a GitHub repo and push everything in this folder to the `main` branch
   (make sure the hidden `.github` folder is included).
2. Open the repo's **Actions** tab. The "Build IPA" workflow runs on every push
   (or press "Run workflow").
3. When it finishes, open the run and download the **AFLScore-ipa** artifact (a zip containing `AFLScore.ipa`).
4. Sideload `AFLScore.ipa` with AltStore, SideStore or Sideloadly (they sign it with your Apple ID).

The IPA is built unsigned on purpose; the sideloading tool signs it.
