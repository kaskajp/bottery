<p align="center"><img src="assets/icon.svg" width="72" height="72" alt=""></p>

# Bottery

See how much Claude Code and ChatGPT Codex usage you have left, right in the Mac menu bar.

Click the robot for each account’s limits and reset countdowns. Pin an individual limit or a combined average to the menu bar. Bottery reads the windows your providers report, including five-hour, daily and weekly limits when available.

**[Download for Mac](https://github.com/kaskajp/bottery/releases/latest)** · [Try the interactive demo](https://bottery.4z.nu/#demo) · [Build from source](#build-from-source) · [Connect accounts](#connect-accounts) · [Privacy](#privacy) · [Contribute](CONTRIBUTING.md)

## Install and update

Download the universal ZIP for Apple silicon and Intel, unzip it and move Bottery to **Applications**. If you have Beta 4 or earlier, quit it and replace it manually once. Beta 5 users can click **Update available…** to upgrade.

Bottery checks for updates automatically. Click the circled up arrow in the dropdown header to review an available update. The arrow stays visible even if you choose **Remind Me Later** or **Skip This Version**. Right-click the Bottery logo in the dropdown to check manually or turn automatic checks on or off.

## Build from source

You need macOS 14 or later and Xcode with Swift 6. The local build has no third-party Swift dependencies.

```sh
git clone https://github.com/kaskajp/bottery.git
cd bottery
swift test
scripts/package.sh
open dist/Bottery.app
```

This builds for your Mac’s architecture and creates a locally signed app and ZIP in `dist/`. To quit, click the power icon in the header or press ⌘Q with the dropdown open.

## Connect accounts

Sign in with the provider’s own tools first. Choose a provider from **Add account**. To add another profile, click the account icon in the header or press ⌘, to open **Manage accounts**. Bottery looks for profile folders that aren’t already connected. If it finds several, use the arrow beside the path to switch profiles. Click the path to type or paste a folder such as `~/.claude-work`, or click the folder icon to browse.

Click **Add**. Bottery checks for a live plan limit before saving. A single weekly limit or a fully used allowance qualifies. API-only billing and cost reports aren’t supported. If the check fails, confirm your sign-in and connection, then try again.

Drag an account up or down in the usage list or **Manage accounts** to reorder it. Bottery remembers the order and keeps **Combined** at the top.

Hover over a provider name or label in the usage list to reveal a pencil. Click the name or pencil to edit the label. Press Return to save or Escape to cancel. Clear the label to restore its default name.

| Source | Setup | What Bottery reads |
| --- | --- | --- |
| ChatGPT | Sign in with ChatGPT in Codex. Bottery checks `~/.codex` on first launch. Add separate `CODEX_HOME` folders for other sign-ins. | Subscription limits from the local [Codex app server](https://developers.openai.com/codex/app-server/) via `account/rateLimits/read`. |
| Claude | Sign in to Claude Code and add `~/.claude` or another `CLAUDE_CONFIG_DIR`. | The built-in [`/usage` command](https://code.claude.com/docs/en/commands) in safe mode with session persistence disabled. You can close Terminal. |

Bottery checks accounts every five minutes and when your Mac wakes up. Opening the dropdown also refreshes accounts last checked more than a minute ago.

### Read the percentages

- **Combined** shows an average for each limit reported by at least two distinct accounts. Hover over the row to see which accounts contribute. Duplicate Codex account IDs count once. Each account keeps its own allowance and reset time.
- **Pins** appear beside limit labels such as **Weekly** and **5 hours** on hover or keyboard focus when there’s more than one choice. Click a pin to show that percentage alongside the robot in the menu bar. The filled pin marks the current selection.
- **Default selection** is the lowest combined percentage, or the lowest individual percentage when there are no shared limits. If a pinned reading becomes unavailable, Bottery uses this default until the reading returns.
- **Countdowns** show time until a reported reset. Hover for the exact date or hover over the progress bar for the age of the reading.
- **The warning triangle** in the header appears when accounts aren’t reporting. Hover over it or click it to see which accounts are missing. A dash means no reading is available. Model-specific chat quotas and API billing can differ from these plan limits.

## Troubleshooting

**Claude is missing or stale.** Check that a recent Claude Code CLI is installed and that `/usage` shows limits for this profile. For a second sign-in, start Claude Code with e.g. `CLAUDE_CONFIG_DIR="$HOME/.claude-personal" claude`. Bottery marks an older reading **Last reported** after an hour or a failed refresh. Claude windows expire individually at reset, or after an hour if no reset was supplied.

**Upgrading from the Claude status line integration.** Bottery restores your previous Claude Code status line on upgrade. Restart any open Claude Code sessions to pick up the change. If Bottery can’t safely restore a command, **Manage accounts** shows a warning.

**Codex is missing.** Check your ChatGPT sign-in and run `dist/Bottery.app/Contents/MacOS/Bottery --check` to test the default profile. Bottery checks Homebrew, `~/.local/bin`, Codex.app, T3 Code and ChatGPT.app. Codex readings expire after an hour or when a reported window resets.

## Privacy

Bottery stores profile labels, paths and your menu bar selection in macOS preferences. Bottery uses existing local sign-ins. The provider tools contact their respective services. Bottery keeps parsed readings in memory and sends no account data to the Bottery website. The direct build uses [Sparkle](https://sparkle-project.org/) to check the update feed at bottery.4z.nu and downloads updates from GitHub Releases. These requests contain no provider credentials or usage readings.

## Contributing

See the [contributor guide](CONTRIBUTING.md) for the code layout, checks and how to report bugs without sharing private data.

See [distribution builds](Distribution/README.md) for the Sparkle-enabled direct download and the sandboxed compatibility archive.

## License

[GNU General Public License, version 3 only](LICENSE) (GPL-3.0-only).

The [OpenAI](https://github.com/simple-icons/simple-icons/blob/13.21.0/icons/openai.svg) and [Claude](https://github.com/simple-icons/simple-icons/blob/13.21.0/icons/claude.svg) marks come from [Simple Icons](https://github.com/simple-icons/simple-icons/blob/13.21.0/LICENSE.md). The trademarks belong to their respective owners.
