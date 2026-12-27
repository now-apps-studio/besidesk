# Besidesk

A quiet pixel cherry tree for your Mac that lights up when Claude Code is done.

![The tree in the menu bar lights up, then goes out](docs/menu-bar.gif)

It sits on your desktop and in your menu bar. Most of the time it just drops a petal now and then. When Claude Code finishes a task, its flowers light up in gold, and the menu bar tree stays lit until you go back to the app where the task finished.

**[Download the latest version](https://github.com/now-apps-studio/besidesk/releases/latest)** (free, macOS 13 or later, Apple silicon and Intel). It is also on [itch.io](https://now-apps-studio.itch.io/besidesk).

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

This is the hook it adds. It tells the app which app the task finished in, and nothing about the task:

```sh
defaults write local.besidesk doneApps -array-add "${__CFBundleIdentifier:-unknown}"; notifyutil -p app.leaflife.desk.done
```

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

- Tested on one Apple silicon Mac with macOS 26. The Intel version has not been tried on a real Intel Mac.
- The art was made with AI, and the code was written with Claude Code.
- Not affiliated with Anthropic.
