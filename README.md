# Hustle Blocker

A macOS menu bar focus app.

- Adult sites: hard-blocked, always, by a Network Extension content filter (StevenBlack porn-only list).
- Social media: soft-blocked. Open the gate, say what you're there for, and an AI judge decides. A specific task
  ("reply to Mia's DM about Saturday") gets a 2 to 15 minute pass for that site only. Vague intents ("just checking")
  are denied. Passes expire and the site locks again by itself. Every request is logged.
- The AI runs on-device with Apple's Foundation Models on macOS 26 with Apple Intelligence, and falls back to a strict
  rule-based judge elsewhere. Nothing leaves the Mac.

## Build

CI builds an unsigned app on every push (Actions tab, artifact `HustleBlocker-unsigned`).
Locally: `brew install xcodegen && bash scripts/update-blocklist.sh && xcodegen generate && open HustleBlocker.xcodeproj`.

The content filter only runs once the app is signed with a team that has the Network Extension (content filter)
capability and the App Group `group.com.wiztek.hustleblocker`, so an Apple Developer account is needed to actually block.
