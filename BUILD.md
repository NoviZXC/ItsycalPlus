### Code Signing

This project uses a Local.xcconfig file to handle code signing so that signing info stays out of the repo (`project.pbxproj`). Copy `Local.xcconfig.example` to `Local.xcconfig`. You can leave the defaults for local development. See the comments in the file for more info.

```
cp Local.xcconfig.example Local.xcconfig
```

### Package a release

`scripts/package-release.sh notes.md` builds the app with an ad hoc signature and writes the ZIP, its checksum and `appcast.xml` to `dist/`. Upload all three to the release: the app looks for updates in the latest release's `appcast.xml`, and shows the notes in it.

Raise both `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` first, because updates are compared by the second one.

Updates are signed with a private key that's in the Keychain of the Mac that makes the releases, in the `ItsycalPlus` account. Keep a copy of it somewhere safe: without it, installed copies can't be updated. A fork needs its own key and address, in `SUPublicEDKey` and `SUFeedURL` in `Itsycal/Info.plist`. See [Sparkle's documentation](https://sparkle-project.org/documentation/).

### Build and Notarize

1. In Xcode, choose Product > Archive

2. In Xcode Organizer, choose Distribute App and follow flow
   for uploading Developer ID app for notarization. The default
   selections should be ok.

3. Wait for notification that app is successfully notarized.

4. Export notarized app to the Desktop.

### Resources

[Notarizing Your App Before Distribution](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution?language=objc)

[Customizing the Notarization Workflow](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution/customizing_the_notarization_workflow?language=objc)

[Resolving Common Notarization Issues](https://developer.apple.com/documentation/security/notarizing_your_app_before_distribution/resolving_common_notarization_issues?language=objc)

