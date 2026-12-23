# Contributing to Bottery

## Reproduce a problem

For display or calculation bugs, include the reported limits, reset times and expected percentages. Use made-up values that reproduce the problem.

For provider bugs, include the macOS version, Bottery commit, CLI version, steps, expected result and actual result. Describe the affected window and whether you use multiple profiles. Replace real data with a small synthetic example.

Keep tokens, account IDs, profile paths, session logs, settings and raw CLI output out of public issues and pull requests. Crop or redact screenshots. For a suspected security issue, contact the [maintainer](https://github.com/kaskajp) privately using the email on the profile.

## Make a change

- [Sources/Bottery](Sources/Bottery) contains the AppKit menu bar item, SwiftUI dropdown, account preferences and refresh loop.
- [Sources/Quota](Sources/Quota) contains provider discovery, parsers and quota calculations. Keep provider-specific formats here.
- [Tests/QuotaTests](Tests/QuotaTests) uses Swift Testing. Use fixed dates and temporary folders so tests run without a provider login.

Run `swift test` and `scripts/package.sh` from the repository root. For UI changes, open `dist/Bottery.app` and check the menu bar, account list and pinning with a connected profile. The app shares preferences with other local builds, so quit any running copy before launching another.

For changes to packaging or sandbox access, also follow the [archive checks](Distribution/README.md). Edit [project.yml](project.yml) to change the generated Xcode project.

Keep pull requests focused. Describe the behavior you changed, the checks you ran and anything you couldn’t verify.
