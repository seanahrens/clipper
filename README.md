# Applicata

A small Mac app for writing applications: grants, fellowships, jobs, programs.
Put each question on the form in a heading, write your answers underneath, and Applicata
keeps a live character or word count for every question, tracks which answers are finished,
and keeps every version of your work.

## Download

| | |
|---|---|
| **[Download Applicata](https://github.com/seanahrens/applicata/releases/latest/download/Applicata.zip)** | The general app. |
| **[Download Applicata for AI Safety](https://github.com/seanahrens/applicata/releases/latest/download/Applicata-AI-Safety.zip)** | The same app with the **AI Safety Applications** template pack built in: funding and program forms with every question and limit ready to fill in. |

Needs macOS 15 (Sequoia) or later. Works on Apple silicon and Intel Macs.

### Opening it the first time

Applicata isn't yet signed with an Apple Developer ID, so macOS asks you to confirm the
first time:

1. Unzip the download and drag **Applicata** into your **Applications** folder.
2. Double-click it. macOS says it can't verify the developer: click **Done**.
3. Open **System Settings › Privacy & Security**, scroll down to the message about
   Applicata, and click **Open Anyway**. Confirm with your password.

You only do this once. After that it opens like any other app.

### Already have Applicata? Add the AI Safety pack

In the welcome window, click **Add Template Pack…** and paste:

```
github.com/seanahrens/applicata/packs/ai-safety
```

## How it works

```
# About you

## Why do you want this fellowship? (1,500 chars)
### Long text · Required · Help text from the form goes in subheadings. It's never counted.
I've spent five years building tools for researchers...
```

- `#` lines are form sections, `##` lines are questions, `###` lines are help text.
- A limit in a question, like `(1,500 chars)` or `(300 words)`, shows a live count such as
  **141 / 1,500 C** next to the question and in the side panel.
- Mark unfinished work: text starting with `??` needs a final review (orange), text starting
  with `!!` is a work in progress (red). Answers with final text get a green check, and draft
  text alongside a final answer isn't counted.
- Everything is a plain Markdown file you own. Every change is saved automatically, and a
  History panel keeps a copy of every version.
- **Help › Applicata Help** explains everything, including a prompt you can give ChatGPT,
  Claude or Gemini to turn any form (a link, PDF or saved web page) into a template.

## Template packs

A pack is a folder of templates that Applicata keeps up to date. When a funder changes their
form, the pack's maintainer updates the template, every installed copy picks it up within a few
hours, and anyone who already started an application from the old version sees a banner
listing the questions that were added, removed or given new limits.

A pack folder holds a `pack.json` and one `.md` file per template:

```json
{
  "id": "ai-safety",
  "name": "AI Safety Applications",
  "description": "Application forms for AI safety funding and programs.",
  "homepage": "https://github.com/seanahrens/applicata/tree/main/packs/ai-safety",
  "templates": [
    {
      "file": "tailwind.md",
      "name": "Project Tailwind Funding Proposal",
      "version": 1,
      "updated": "2026-12-01",
      "deadline": "Rolling",
      "formURL": "https://…",
      "note": "What changed in this version."
    }
  ]
}
```

- **To update a template**, edit its `.md` file and increase its `version`. Put a short summary
  in `note`; people see it in the update banner.
- **To add a template**, add the file and a new entry.
- **Hosting:** any https folder works. On GitHub, people add a pack with
  `github.com/<owner>/<repo>/<folder>` (the `main` branch) or
  `github.com/<owner>/<repo>/tree/<branch>/<folder>`.
- **Moving a pack:** set `"source"` in `pack.json` to the new location; installed copies follow it.
- **Share a one-click link:** `applicata://add-pack?source=github.com/<owner>/<repo>/<folder>`
  (many chat apps won't make custom links clickable, so share the plain address too).

Suggestions for the AI Safety pack are welcome: open an issue or a pull request against
[`packs/ai-safety`](packs/ai-safety).

## Building from source

```bash
./build.sh                     # build/Applicata.app
EDITION=ai-safety ./build.sh   # build/ai-safety/Applicata.app
./install.sh                   # copy build/Applicata.app to /Applications
```

An edition is the standard app plus `editions/<name>.json`, which names packs from `packs/` to
bundle and keep updated. Requires the Xcode command-line tools.

Tests: `swiftc Sources/Parser.swift Sources/Templates.swift Sources/DebugLog.swift Sources/History.swift Tests/main.swift -o /tmp/applicata-tests && /tmp/applicata-tests`

The app's text uses the [Merriweather](https://fonts.google.com/specimen/Merriweather) typeface,
under the SIL Open Font License (`Resources/Fonts/Merriweather-OFL.txt`).
