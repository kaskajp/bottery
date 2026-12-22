<p align="center"><img src="assets/icon.svg" width="72" height="72" alt=""></p>

# Bottery

See how much Claude Code and ChatGPT Codex usage you have left, right in the Mac menu bar.

Click the robot for each account’s limits and reset countdowns. Pin your work account, your weekly allowance or the overall balance. Bottery reads the windows your providers report, including five-hour, daily and weekly limits when available.

**[Try the interactive demo](https://bottery.4z.nu/#demo)** · [Build from source](#build-from-source) · [Connect accounts](#connect-accounts) · [Privacy](#privacy) · [Contribute](CONTRIBUTING.md)

## Build from source

You need macOS 14 or later and Xcode with Swift 6. The app has no third-party Swift dependencies.

```sh
git clone https://github.com/kaskajp/bottery.git
cd bottery
swift test
scripts/package.sh
open dist/Bottery.app
```

This builds for your Mac’s architecture and creates a locally signed app and ZIP in `dist/`. Move Bottery to Applications before enabling the optional Claude Code status line. To quit, open the menu and press ⌘Q.

### Try a sample account

Run `cp -i Examples/usage.json ~/Downloads/bottery-sample.json` from the repository. Open **Manage accounts → JSON file**, enter a label, browse to the copy and click **Add account**. The sample shows 65% left today and 39% left this week. Remove the sample when you’re done so it stops contributing to the averages.

## Connect accounts

Sign in with the provider’s own tools first. Choose **Manage accounts** (⌘,) to add or remove a profile. **Find** looks for common profile locations and skips connected folders. **Browse** lets you select a different location. Give each sign-in its own folder and a recognizable label.

| Source | Setup | What Bottery reads |
| --- | --- | --- |
| ChatGPT | Sign in with ChatGPT in Codex. Bottery starts with `~/.codex`. Add separate `CODEX_HOME` folders for other sign-ins. | Subscription limits from the local [Codex app server](https://developers.openai.com/codex/app-server/) via `account/rateLimits/read`. |
| Claude | Sign in to Claude Code and add `~/.claude` or another `CLAUDE_CONFIG_DIR`. | The built-in [`/usage` command](https://code.claude.com/docs/en/commands) in safe mode with session persistence disabled. You can close Terminal. |
| JSON file | Choose one local file per account. | Usage windows written by another tool in the format below. |

Bottery checks Codex and Claude Code every five minutes and local files every 30 seconds. **Refresh** requests a fresh reading. Use **Options** to manage automatic checks for a Claude profile.

### Read the percentages

- **Overall** averages the lowest remaining percentage of each reporting account. If one account has 20% left and another has 80%, the result is 50%. The underlying allowances stay separate.
- **Time windows** average only the accounts reporting that limit. Hover over the average for the list. Duplicate Codex account IDs count once per calculation.
- **Pins** appear when you hover over a row or focus its button. Click to change what the menu bar shows. Pin the overall balance to switch back.
- **Countdowns** show time until a reported reset. Hover for the exact date or hover over the progress bar for the age of the reading.
- **An asterisk** means only some accounts are reporting. A dash means no reading is available. Model-specific chat quotas and API billing can differ from these plan limits.

### Local JSON format

Write an [array of windows](Examples/usage.json). Set `minutes` to the window duration and `usedPercent` to the percentage **consumed** (0–100). The optional `resetsAt` is a Unix timestamp in seconds. Bottery uses the file’s modification time for freshness. Update the file before it reaches one hour old and whenever a window resets.

## Troubleshooting

**Claude is missing or stale.** Check that a recent Claude Code CLI is installed and that `/usage` shows limits for this profile. For a second sign-in, start Claude Code with e.g. `CLAUDE_CONFIG_DIR="$HOME/.claude-personal" claude`. Bottery marks an older reading **Last reported** after an hour or a failed refresh. Claude windows expire individually at reset, or after an hour if no reset was supplied.

**Optional Claude status line.** In **Options**, choose **Enable status line** and start a fresh interactive Claude Code session. This can supply readings between checks. Bottery updates the profile’s `settings.json`, forwards the original input to the previous status command, and writes limits and reset times to `bottery-limits.json`. Profiles may share symlinked settings. Disable the integration before moving or uninstalling Bottery so it can restore the previous command.

**Codex is missing.** Check your ChatGPT sign-in and run `dist/Bottery.app/Contents/MacOS/Bottery --check` to test the default profile. Bottery checks Homebrew, `~/.local/bin`, Codex.app, T3 Code and ChatGPT.app. Codex and JSON readings expire after an hour or when a reported window resets.

## Privacy

Bottery stores profile labels, paths, options and your menu bar selection in macOS preferences. The sandboxed build also saves read-only access to JSON files you choose. Bottery uses existing local sign-ins. The provider tools contact their respective services. Bottery keeps parsed readings in memory and sends no account data to the Bottery website. The optional status line also writes a local usage file as described above.

## Contributing

See the [contributor guide](CONTRIBUTING.md) for the code layout, checks and how to report bugs without sharing private data.

The local build is the functional development path. See [TestFlight preparation](Distribution/README.md) for the sandboxed archive and known provider limitations.

## License

[GNU General Public License, version 3 only](LICENSE) (GPL-3.0-only).
