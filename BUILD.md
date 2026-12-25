### Code Signing

This project uses a Local.xcconfig file to handle code signing so that signing info stays out of the repo (`project.pbxproj`). Copy `Local.xcconfig.example` to `Local.xcconfig`. You can leave the defaults for local development. See the comments in the file for more info.

```
cp Local.xcconfig.example Local.xcconfig
```

### Package a release

`scripts/package-release.sh notes.md` builds the app, signs it with a Developer ID, has Apple notarize it and writes the ZIP, its checksum, the ZIP for updates and `appcast.xml` to `dist/`. Upload all four to the release: the app looks for updates in the latest release's `appcast.xml`, and shows the notes in it.

`scripts/notarize-app.sh` says how to set up the certificate and Apple credentials it needs.

Before publishing 1.3, rename the repository from ItsycalPlus to PetitCal: the script stops if the new address doesn't work. Never create another repository called ItsycalPlus, because copies of 1.2 look for updates at the old address and GitHub only redirects it while that name is free.

Raise both `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` first, because updates are compared by the second one.

Updates are signed with a private key that's in the Keychain of the Mac that makes the releases, in the `ItsycalPlus` account. Keep a copy of it somewhere safe: without it, installed copies can't be updated. A fork needs its own key and address, in `SUPublicEDKey` and `SUFeedURL` in `Itsycal/Info.plist`. See [Sparkle's documentation](https://sparkle-project.org/documentation/).

### The App Store version

The `PetitCalStore` target builds the version for the Mac App Store from the same code. It runs in the sandbox and leaves out what the sandbox or the store don't allow: updates with Sparkle, and following the calendars hidden in Calendar and its default duration for new events. It also leaves out what only makes sense outside the store: your own `beep.mp3` and the `itsycalplus://` address. In code, `APP_STORE` tells them apart. The target doesn't include `Updater.swift`, `Migration.swift` or `Sparkle.framework`, and has its own `Info-Store.plist` and `PetitCalStore.entitlements`. Both versions have the same bundle identifier, so macOS treats them as the same app: keep only one installed.

`Design/AppStore` has the store's texts (`listing.md`) and screenshots, and `screenshots.sh`, which makes them from a debug build with made-up events.

### Sounds

`Design/make-sounds.py` makes the alarm and the hourly beep.

### Resources

[Notarizing Your App Before Distribution](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution?language=objc)

[Customizing the Notarization Workflow](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution/customizing_the_notarization_workflow?language=objc)

[Resolving Common Notarization Issues](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution/resolving_common_notarization_issues?language=objc)

