# Besidesk

A quiet pixel cherry tree for your Mac that lights up when Claude Code is done.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/tree-dark.gif">
    <img src="docs/tree-light.gif" width="360" alt="A pixel cherry tree in a pot. Its flowers light up in gold one by one, then go out.">
  </picture>
  <br>
  <sub>Shown larger than it is on your desktop.</sub>
</p>

<p align="center">
  <b><a href="https://github.com/now-apps-studio/besidesk/releases/latest">Download the latest version</a></b><br>
  Free, macOS 13 or later, Apple silicon and Intel. Also on <a href="https://now-apps-studio.itch.io/besidesk">itch.io</a>.
</p>

It sits on your desktop and in your menu bar. Most of the time it just drops a petal now and then. When Claude Code finishes a task, its flowers light up in gold, and the menu bar tree stays lit until you go back to the app where the task finished.

Choose "Go to Finished Task" in the menu, or click the notification, to go there. In the Claude app it opens the session itself; for other apps, such as a terminal, it brings the app to the front.

![The tree in the menu bar lights up, then goes out](docs/menu-bar.gif)

## Menu

Click the tree in the menu bar.

<img src="docs/menu.png" width="354" alt="The Besidesk menu">

| Item | What it does |
| --- | --- |
| Go to Finished Task | Takes you to the task that finished last. |
| Connect Claude Code | Lights the tree when Claude Code finishes a task. |
| Show Tree on Desktop | Turn it off to keep only the tree in the menu bar. |
| Notify When an AI Task Is Done | Also shows a Mac notification. Off at first. |
| Start at Login | Opens Besidesk when you log in. |

You can drag the desktop tree anywhere. Petals fall a little faster while you type, and the flowers react to your pointer.

## Install

1. Unzip and move Besidesk to your Applications folder.
2. Open it. macOS will block it the first time, because the app is not notarized by Apple.
3. Go to System Settings > Privacy & Security, scroll down and click "Open Anyway".
4. Choose "Connect" to link Claude Code. You can also do this later from the menu.

To remove it, turn off "Connect Claude Code" and "Start at Login" in the menu, quit, and move the app to the Trash.

## What it touches

| What | How | Code |
| --- | --- | --- |
| `~/.claude/settings.json` | Only when you choose "Connect". Adds one Stop hook, and takes it out again when you disconnect. The rest of the file keeps its exact text. If the file is not in the expected form, it is left alone. | [ClaudeHook.swift](Sources/ClaudeHook.swift) |
| Typing | Compares the system's running count of key presses. It never sees which keys. | [Triggers.swift](Sources/Triggers.swift) |
| Pointer | Its position, so that flowers can react. | [Triggers.swift](Sources/Triggers.swift) |
| Network | Nothing. There is no account and no server. | |

This is the hook it adds. It tells Besidesk which app the task finished in and, in the Claude app, the session's ID, so that it can take you there. It passes on nothing else about the task:

```sh
defaults write local.besidesk doneApps -array-add "${__CFBundleIdentifier:-unknown} ${CLAUDE_CODE_HOST_SESSION_ID:-}"; notifyutil -p app.leaflife.desk.done
```

If you connected with version 0.1, turn "Connect Claude Code" off and on once in the menu. The old hook keeps working, but it only leads to the app, not to the session.

Other tools that can run a command when they finish should be able to use the same line, but only Claude Code has been tried.

## Build it yourself

You need Apple's command line tools (`xcode-select --install`).

```sh
sh build-app.sh            # build/Besidesk.app
sh build-app.sh --install  # also installs it to /Applications and starts it
```

## Settings without a menu item

```sh
defaults write local.besidesk petalIntervalSec -float 6   # seconds between petals
defaults write local.besidesk treeCellSize -float 1.5     # desktop tree size: 1, 1.5 or 2
```

Use `defaults delete local.besidesk <name>` to go back.

## Good to know

- Opening a session uses a link of the Claude app. If a later version of that app changes it, you may only get as far as the app. Archived sessions do not open.
- Tested on one Apple silicon Mac with macOS 26. The Intel version has not been tried on a real Intel Mac.
- The art was made with AI, and the code was written with Claude Code.
- Not affiliated with Anthropic.
