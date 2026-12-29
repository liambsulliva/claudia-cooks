# Claudia Cooks

One repo holds two apps, Claudia Cooks for macOS and for iOS.

## Change both apps together

- When you change one app, make the same change in the other in the same piece of work, whether you started on macOS or iOS. This covers features, fixes, copy, colors, icons and prompts.
- Match what the change does and how it looks, and follow each platform's own controls and gestures. The Mac's popup menu is a system menu on the iPhone, for example.
- Before you start, find the matching code in the other app. If the other app already does it, say so in your reply.
- Skip the other app when Liam explicitly asks for a platform-independent change, such as one for only the iPhone or only the Mac.
- Skip it too when the change has no counterpart there, such as window chrome or Live Activities. Name what you skipped and why in your reply.
- If your branch doesn't have the other app's code, tell Liam which branch still needs the change.
- Build both apps before you commit: the `claudia-cooks` scheme for macOS and `claudia-cooks-ios` for iOS.

## Where the code lives

| Folder | Used by |
|---|---|
| `claudia-cooks/` | both apps, except the macOS-only files |
| `claudia-cooks-ios/` | iOS |
| `claudia-cooks-ios-timers/` | the iOS kitchen timer's Live Activity |
| `Packages/TurboFieldfareKit/` | both apps |

- Put logic, prompts and the recipe page in `claudia-cooks/`, so both apps get them from one place. Add `#if os(iOS)` or `#if os(macOS)` only where the platforms differ.
- Xcode adds every new file in `claudia-cooks/` to both apps. For a macOS-only file, add its path to the `membershipExceptions` list for the `claudia-cooks-ios` target in `claudia-cooks.xcodeproj/project.pbxproj`. Most of the macOS views are already on that list.
