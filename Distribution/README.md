# Distribution builds

## Direct download

Use Xcode 26 or newer and XcodeGen. Run `scripts/archive-direct.sh` to build a universal archive at `dist/Bottery-direct.xcarchive`. This checks the pinned Sparkle distribution against its SHA-256 digest and embeds the framework and its license. The development package and sandbox archive exclude Sparkle.

### Release from a maintainer Mac

The [release command](../scripts/release.py) publishes the app to GitHub Releases and the signed Sparkle feed to the `updates` branch. Installed copies follow that feed. The website download, website content and beta testing issue are managed separately.

Install Python 3.9 or later, Pandoc, XcodeGen and GitHub CLI. Sign in to GitHub CLI with access to the release repository. Keep the following settings on the release Mac.

- Sign in to the distributing team in Xcode. Save the Developer ID export settings from Xcode at `~/Library/Application Support/Bottery/Release/ExportOptions.plist` with file permissions `600`. Use the intended team and the `developer-id` export method.
- Use `xcrun notarytool store-credentials` to configure the local Keychain profile named after the bundle identifier. Use the same team as the Developer ID export.
- Keep the existing Sparkle signing key in Keychain under the bundle identifier. The command checks its public key against the archived app before submission. Forks must use their own signing keys, bundle identifier, repository and feed URL.

### Prepare and review

1. Write one Markdown file such as `releases/1.0.1.md`. Describe user-visible changes without a title. Use paragraphs, lists and HTTPS links. Review it for private information before committing. The Markdown becomes the GitHub release body and Pandoc renders the same text into the signed Sparkle feed.
2. Run `scripts/release.py 1.0.1 --prepare`. This fetches the published feed branch, increments the build number, updates [project.yml](../project.yml) and renders `dist/previews/1.0.1.html`. Omit the flag for a local preview using the last fetched feed. For a prerelease, use a version like `1.0.1-beta.1`. Every published build reaches the same update channel.
3. Review the notes, version and app changes. Run `python3 -m unittest discover -s scripts` and `swift test`. After approval, commit the reviewed files and push to main.

### Publish

From a clean, synchronized main checkout, run `scripts/release.py 1.0.1 --publish` after release approval. It tests and builds the universal app, exports with Developer ID, submits it to Apple, staples and validates the ticket, then creates the ZIP and checksum. It signs and verifies the feed and archive before publishing. The GitHub tag targets the reviewed commit. Only the ZIP and checksum are uploaded as release assets.

The command verifies the public downloads byte for byte before pushing the single-file feed commit. It allows several minutes for caching and verifies the live feed against the signed original. Keep `dist/releases/1.0.1/` until verification succeeds.

If the GitHub upload succeeded but the feed push did not, investigate the failure and run `scripts/release.py 1.0.1 --resume` from the same commit with those files intact. If the feed was already pushed, compare the live response with the generated XML before announcing the release. Never overwrite a published tag or force-push the feed.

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
