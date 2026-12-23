# Distribution builds

## Direct download

Use Xcode 26 or newer and XcodeGen. Run `scripts/archive-direct.sh` to build a universal archive at `dist/Bottery-direct.xcarchive`. This checks the pinned Sparkle distribution against its SHA-256 digest and embeds the framework and its license. The development package and sandbox archive exclude Sparkle.

The release archive uses [direct.yml](../direct.yml) on top of [project.yml](../project.yml). Increment the build number for every release, including betas with the same marketing version. Keep the local build number in [scripts/package.sh](../scripts/package.sh) in sync.

For distribution, export with Developer ID, notarize, staple the ticket to the app and create the final ZIP. Generate a signed appcast from this exact ZIP using Sparkle’s [publishing tools](https://sparkle-project.org/documentation/). Verify the feed and archive signatures before publishing. The feed and application bundle identifier must match the installed app. Forks distributing their own builds need their own bundle identifier, update URL and public verification key.

## TestFlight (deferred)

The sandboxed macOS archive is for local compatibility testing. Hold TestFlight until testers can connect Claude Code and Codex accounts and get automatic updates without running a separate exporter.

### Create a local sandbox archive

Use full Xcode and XcodeGen. From the repository root, run

```sh
brew install xcodegen
scripts/archive.sh
```

The script generates the Xcode project, archives the Release scheme for macOS, and checks the signature, sandbox and file entitlements, bundled icon and privacy manifest. The local archive at `dist/Bottery.xcarchive` uses ad hoc signing. No team credentials, upload or registration are needed. Edit [project.yml](../project.yml) to change the project. XcodeGen replaces local project edits.

### Provider compatibility

The regular build launches the [Codex app server](https://developers.openai.com/codex/app-server/) and Claude Code’s `/usage` command. Both executables failed to launch in a local sandbox probe.

Before inviting testers, verify all of the following with a signed, sandboxed build.

- Choose a supported provider integration that works without launching external CLI installations. Test separate sign-ins, refresh, expiration and reset handling for both providers.
- Review entitlement scope, privacy declarations and required reasons against the final implementation. Keep tester data out of public issue reports.

### Distribution checklist

1. Set the marketing version and a new build number in [project.yml](../project.yml). Regenerate the project with `scripts/archive.sh`.
2. Open the generated project in Xcode. Select the distributing team for the Bottery target and confirm the registered identifier `nu.4z.bottery`. Use the macOS app record in App Store Connect.
3. Archive again in Xcode with the team selected. Validate the archive in Organizer, check its entitlements, and review the privacy report and export compliance questions.
4. After release approval, upload through Organizer and follow [Apple’s TestFlight guidance](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/). Confirm installation on a clean Mac and test feedback delivery before expanding access.
