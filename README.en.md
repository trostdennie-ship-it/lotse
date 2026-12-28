<h1 align="center">Lotse</h1>

<p align="center"><a href="README.md">Deutsch</a> · English</p>

<p align="center">An island at your Mac's notch. It shows what Claude Code is working on, when your next event starts, what music is playing and what other apps have to say.</p>

<p align="center"><img src="docs/bilder/ueberblick-en.webp" width="840" alt="The expanded island: music, weather and next event at the top, below them a Claude session at step 3 of 5 with usage levels, two notifications at the bottom"></p>

"Lotse" is the German word for a harbour pilot. The app speaks English and German: it follows the language of your Mac, and you can switch it under Settings → General. Only the log file is always in German.

Lotse sits at the top centre of the screen, at the notch of a MacBook or as a pill on an external display. Rest the pointer on it and the island expands.

## What Lotse can do

- **Keep an eye on Claude Code:** running sessions with status, progress and duration, plus your usage over the last five hours and the week. One click opens the session.
- **Answer questions from the island:** when Claude Code asks a question that takes a single answer, you click it right there, even if Claude is the frontmost app. The question appears in the chat only after you choose "Answer in Claude" or after 45 seconds. "Later" keeps it open in the small island for up to ten minutes.
- **Add something to a running session:** "Message" next to the working session opens a text field. Claude gets your text after the current step, without being interrupted. "Delivered" appears only once it has been handed over. If the task ends first or you cancel it, you see "Not delivered" and can copy the text. After cancelling with Esc, Lotse only finds out with your next prompt, or after ten minutes at the latest. Claude Code only, and only for sessions started after connecting.
- **What Claude changed:** the card shown when Claude Code is done lists the files it changed in this task with its editing tools. Changes made through terminal commands are not counted, nor are those of the other coding AIs.
- **Approve from the island:** allow or deny a permission request without switching windows. For risky commands, Lotse states the reason and blocks the keyboard shortcut for allowing.
- **Give files to Claude:** drag a file onto the island and drop it on a running session, or start a new session from the shelf with the task and folder already filled in.
- **Other coding AIs:** Codex, GitHub Copilot in VS Code, Grok Build (formerly Cursor) and Antigravity can show up the same way if you connect them. What works with each is listed [below](#other-coding-ais).
- **Calendar:** next event, week view, reminders, and a join button for Zoom, Teams and Meet. If you like, Lotse tells you when to leave. Calendars can be marked as work or private.
- **Notifications:** mirrors what other apps report (Mail, Slack, Chrome and others). A filter decides which of them may expand the island.
- **While you were away:** if the screen was off or locked for at least two hours, a card sums up what happened in the meantime.
- **Meeting mode:** during a call, Lotse shows notifications without their content. While you share your screen, nothing expands on its own. Private events appear without a title.
- **Music:** controls Spotify from a slim lip at the right edge of the screen, optionally on other devices in your home too, including their volume.
- **Volume:** overall volume, output device and the apps currently playing sound. Spotify and Apple Music get their own slider.
- **Next to the Dock:** usage levels, next event and the shelf.
- **Shelf:** park files on the island and drag them into any app later. Lotse can convert images (JPG, PNG, HEIC, PDF and others) and keeps the original.
- **Pay invoices by GiroCode:** the island shows the code for you to scan with your banking app, next to the amount, payee, IBAN and purpose. How an invoice gets there is explained [below](#paying-by-girocode).
- **Workspace:** focus timer, clipboard history, call recording (audio only) with on-device transcription.
- **Small things:** weather with forecast, window snapping at the screen edges, quick access to folders, battery and headphone notices, five colour schemes.

<p align="center"><img src="docs/bilder/freigabe-en.webp" width="840" alt="Claude asks for permission: the ring glows golden, below it are the command npm test and the buttons Deny and Allow"></p>

## Requirements

- macOS 26 (Tahoe) or later
- the Claude app for Mac with its "Code" tab, or Claude Code in the terminal
- Apple's Command Line Tools; if they are missing, the install script opens the dialog for them

## Install

The easiest way is through Claude. In the "Code" tab of the Claude app, pick a folder and write:

> Install Lotse from the repo `trostdennie-ship-it/lotse` and walk me through the setup. Follow the CLAUDE.md in the repo.

By hand:

```bash
git clone https://github.com/trostdennie-ship-it/lotse.git ~/Lotse
~/Lotse/install.sh
```

The script checks the requirements, creates its own signing certificate once, builds the app into `/Applications` and starts it. The setup assistant then opens.

## Set up

Everything is optional and can be done later: right-click the island → Settings … → Help → "Open setup again".

| Step | What for | What you do |
|---|---|---|
| Connect Claude | sessions, status and approvals in the island | one click, then restart your Claude sessions |
| Other AIs | Codex, Copilot, Grok Build, Antigravity in the island | click "Connect"; for Codex, confirm the hooks afterwards |
| Calendar | events and reminders | allow full access in the macOS dialog |
| Notifications | notifications from other apps | turn on Full Disk Access for Lotse, then restart Lotse |
| Extras | window snapping, weather location, colours | as you like |

macOS asks for further permissions (location, microphone, system audio, control of Spotify) only when you use the feature.

## Other coding AIs

Lotse listens to the hooks each tool offers, so not every tool can do the same:

| | working / done | needs you | approve from the island | usage levels |
|---|---|---|---|---|
| Claude Code | yes | yes | yes | yes |
| Codex (ChatGPT app, terminal, VS Code) | yes | for approvals | yes | no |
| GitHub Copilot (VS Code, terminal) | yes | for questions; for approvals reliably only in the terminal | no | no |
| Grok Build, formerly Cursor | yes | only on errors | no | no |
| Antigravity | yes | for questions and errors | no | no |

After you connect it, Codex asks once whether to trust Lotse's hooks: in the ChatGPT app under Settings → Hooks, in the terminal with `/hooks`. When an approval is pending there, it appears in the island first; after 45 seconds without an answer, or when you choose "View in Codex", Codex asks itself. Cloud tasks do not run on your Mac and therefore do not appear.

These four connections are new. Codex has been tested with the ChatGPT app; the other three so far only follow the vendors' documentation (as of December 2026).

## Paying by GiroCode

A GiroCode is a QR code that fills in a SEPA transfer (standard EPC069-12). It is common in Germany and some other European countries, and your banking app has to support it.

Lotse shows the code; you pay in your banking app. Lotse does not trigger transfers, does not send anything anywhere and does not know whether you have paid.

1. **Hand over the invoice.** Give Claude Code the invoice and write:

   > Save this invoice as a payment for Lotse. The format is described in README.en.md of `trostdennie-ship-it/lotse` under "Paying by GiroCode". Show me the payee, IBAN, amount and purpose first.

2. **Scan.** The card expands in the island. Scan the code with your banking app, compare the details with the invoice, and approve the payment in the app.
3. **Clear it.** "Done" moves the file to the Trash and shows the next payment. "Later" closes the card; the payment stays in Lotse's menu in the menu bar.

You can also create the file yourself: one JSON file per payment in the folder `~/Claude/Lotse/Zahlungen/`. Lotse does not create this folder.

```json
{
  "girocode": "BCD\n002\n1\nSCT\n\nMuster GmbH\nDE89370400440532013000\nEUR1234.56\n\n\nRechnung 2027-17",
  "faellig": "2027-01-15",
  "sphaere": "Privat"
}
```

The lines of the code are, in order: service tag, version, character set, transfer type, BIC (may be empty), payee, IBAN, amount, purpose code (empty), RF reference or empty, remittance text. Use either the reference or the text, never both. `faellig` (due date) and `sphaere` (which account or budget it comes from) are optional.

Lotse checks the structure, the amount and the IBAN check digits. It does not show files with errors and notes them in the log. Lotse cannot know whether the IBAN and amount match the invoice, so compare them before you approve. In meeting mode the card stays hidden.

## Keyboard shortcuts

| Shortcut | Effect |
|---|---|
| ⌃⌥I | open the island and keep it open, Esc closes it |
| ⌃⌥J | jump to the session that needs you |
| ⌃⌥Y | allow the visible request, blocked for risky commands |
| ⌃⌥N | deny the visible request |

## Privacy

Lotse has no server of its own, no account and no usage tracking. These features talk to the outside world:

| Feature | Where to | What |
|---|---|---|
| Weather | Open-Meteo | the place you enter and its rounded coordinates |
| Time to leave | Apple Maps | the event's address and your location |
| Open route | Google Maps in the browser | the event's address, only after you click |
| Spotify devices | Spotify | sign-in with your own client ID, playback commands |
| Cover art | Spotify's image server | fetches the image for the current track |
| Sonos | your Wi-Fi network | search for speakers, playback commands |
| Transcript | Apple | downloads the speech model once, the recording stays on your Mac |
| Claude usage | Anthropic, through the installed Claude Code | queries your usage levels, runs by itself once Claude Code is present |
| File or task to Claude | Claude app | whatever you hand over yourself |

This is stored on your Mac:

- `~/.claude/settings.json`: connecting Claude adds hook entries. A one-time backup, `settings.json.vor-lotse`, is made first, and entries from others are left alone.
- Likewise, only if you connect them: `~/.codex/hooks.json`, `~/.copilot/hooks/lotse.json`, `~/.cursor/hooks.json` and `~/.gemini/config/hooks.json`.
- `~/Library/Application Support/Lotse/`: hook scripts, short-lived events, filter rules and the Spotify sign-in (readable only by your user account). The hooks leave out prompts, file contents and tool output. For an approval, the folder briefly holds what you are asked to allow, meaning the command or the tool's parameters; for a question from Claude, its wording and the answers to choose from. Lotse deletes these files as soon as it has read them. A message to the running session waits in the `messages` subfolder until Claude picks it up, for ten minutes at most. Lotse then deletes it, also at the next launch. Its text never goes into the log.
- `~/Claude/Lotse/Zahlungen/`: open payments as JSON files, only if you put them there or have them put there. "Done" moves them to the Trash.
- `~/Library/Logs/Lotse.log`: a log without event, project or file names, at most two files of 1 MB.
- `~/Documents/Lotse Mitschnitte/`: recordings and transcripts, only if you record something yourself.
- Login keychain: the self-made certificate "Lotse Dev".

**Recordings:** only record if everyone involved has agreed beforehand. In Germany, secretly recording private conversations is a criminal offence (Section 201 of the Criminal Code), and many other countries have similar laws.

## Good to know

In three places Lotse relies on interfaces that nobody guarantees: the Notification Center database, the Claude app's session links and Claude Code's usage query. An update to macOS or Claude can break these features for a while. The risk detection for approvals is an aid and does not replace reading the command.

## Update and remove

```bash
cd ~/Lotse && git pull && ./install.sh
```

```bash
~/Lotse/uninstall.sh
```

The second script removes the hooks from Claude Code and the other coding AIs, deletes the app and tells you what is left behind.

## Contributing

Lotse is a Swift package using AppKit and SwiftUI and is built without an Xcode project. Issues and pull requests are welcome in English. The details are in German: [CONTRIBUTING.md](CONTRIBUTING.md) covers building and testing, [CLAUDE.md](CLAUDE.md) the architecture and all known pitfalls. Please report security issues privately, see [SECURITY.md](SECURITY.md).

## License

Lotse is released under the [MIT License](LICENSE). The Geist typeface is under the [SIL Open Font License](Resources/Geist-OFL.txt).

Lotse is an independent project and is not affiliated with Anthropic, Apple, Spotify, Sonos, Google, OpenAI, Microsoft, GitHub or xAI. All trademarks belong to their owners.
