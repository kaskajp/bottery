# TestFlight preparation

The sandboxed macOS archive is for local compatibility testing. Hold TestFlight until testers can connect Claude Code and Codex accounts and get automatic updates without running a separate exporter.

## Create a local archive

Use full Xcode and XcodeGen. From the repository root, run

```sh
brew install xcodegen
scripts/archive.sh
```

The script generates the Xcode project, archives the Release scheme for macOS, and checks the signature, sandbox and file entitlements, bundled icon and privacy manifest. The local archive at `dist/Bottery.xcarchive` uses ad hoc signing. No team credentials, upload or registration are needed. Edit [project.yml](../project.yml) to change the project. XcodeGen replaces local project edits.

## Provider compatibility

The regular build launches the [Codex app server](https://developers.openai.com/codex/app-server/) and Claude Code’s `/usage` command. Both executables failed to launch in a local sandbox probe.

Before inviting testers, verify all of the following with a signed, sandboxed build.

- Choose a supported provider integration that works without launching external CLI installations. Test separate sign-ins, refresh, expiration and reset handling for both providers.
- Review entitlement scope, privacy declarations and required reasons against the final implementation. Keep tester data out of public issue reports.

## Distribution checklist

1. Set the marketing version and a new build number in [project.yml](../project.yml). Regenerate the project with `scripts/archive.sh`.
2. Open the generated project in Xcode. Select the distributing team for the Bottery target and confirm the registered identifier `nu.4z.bottery`. Use the macOS app record in App Store Connect.
3. Archive again in Xcode with the team selected. Validate the archive in Organizer, check its entitlements, and review the privacy report and export compliance questions.
4. After release approval, upload through Organizer and follow [Apple’s TestFlight guidance](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/). Confirm installation on a clean Mac and test feedback delivery before expanding access.
