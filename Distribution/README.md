# TestFlight preparation

The sandboxed macOS archive is for compatibility testing. Distribution is blocked until the provider integrations work inside the sandbox.

## Create a local archive

Use full Xcode, XcodeGen and ImageMagick. From the repository root, run

```sh
brew install xcodegen imagemagick
scripts/archive.sh
```

The script generates the icon and Xcode project, archives the Release scheme for macOS, and checks the signature, sandbox entitlement, icon and privacy manifest. The local archive at `dist/Bottery.xcarchive` uses ad hoc signing. No team credentials, upload or registration are needed. Edit [project.yml](../project.yml) to change the project. XcodeGen replaces local project edits.

## Provider compatibility

Bottery launches user-installed executables and discovers profiles outside the app container. In a local probe with these entitlements, Codex and Claude Code both failed to launch, even though both ran outside the sandbox. Access to a user-selected folder alone does not grant permission to execute its programs. See [Apple’s sandbox file access guide](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox).

Before inviting testers, verify all of the following with a signed, sandboxed build.

- Choose a supported provider integration that works without launching external CLI installations. Test separate sign-ins, refresh, expiration and reset handling for both providers.
- Persist user-approved file access with security-scoped bookmarks. Verify access after quitting and reopening, including moved folders, revoked grants and custom JSON files.
- Check the optional status line workflow, including shared settings and restoration. Only present integrations that work in the distributed build.
- Review entitlement scope, privacy declarations and required reasons against the final implementation. Keep tester data out of public issue reports.

## Distribution checklist

1. Set the marketing version and a new build number in [project.yml](../project.yml). Regenerate the project with `scripts/archive.sh`.
2. Open the generated project in Xcode. Select the distributing team for the Bottery target and confirm the registered identifier `nu.4z.bottery`. Use the macOS app record in App Store Connect.
3. Archive again in Xcode with the team selected. Validate the archive in Organizer, check its entitlements, and review the privacy report and export compliance questions.
4. After release approval, upload through Organizer and follow [Apple’s TestFlight guidance](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/). Confirm installation on a clean Mac and test feedback delivery before expanding access.
