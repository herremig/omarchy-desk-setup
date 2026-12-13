# Desk Setup

Set up your desk for the work you're doing today. A **desk** is the set of apps a kind of work needs (browser, terminals in the right folders, editor, chat), each on its own workspace. Pick one and Desk Setup opens everything and puts each window where it belongs.

![The Desk Setup panel with three desks: Web Dev (4 of 5 apps open), Writing (1 of 3) and Research (Ready)](preview.png)

## Using it

- **Set up a desk** from the bar icon: click a desk, press Enter, or press its number 1–9. Apps that are already open on their workspace are skipped. Each new window is moved to its workspace, and a notification tells you when the desk is ready.
- **See what's open**: each desk shows its apps grouped by workspace, with their icons, and whether the desk is ready, partly open, or not open yet.
- **Save this desk**: arrange your windows, type a name and press Save (or S, then type and press Enter). Saving under an existing name replaces that desk.
- **Remove** a desk by pressing Delete twice or right-clicking its row twice.
- **After a reboot**, the panel opens by itself to ask what you're working on. Turn this off with the `askAtLogin` setting.
- **From Super + Space**: type "Set Up My Desk" and pick a desk. You can rename the entry:

      omarchy bar set herremig.desk-setup menuLabel "Start My Day"

## Installing

    omarchy plugin add https://github.com/herremig/omarchy-desk-setup --enable

To open the panel from a key, add a line like this to `~/.config/hypr/bindings.lua`:

    o.bind("SUPER + ALT + W", "Desk Setup", { panel = "herremig.desk-setup" })

## The desks file

Desks live in `~/.config/omarchy/desk-setup.json`. Use **Edit** in the panel to open it and fine-tune a desk: change a terminal's directory, add a `"label"`, or set `"focus"` to the workspace to land on when it's done. Window classes listed in `ignore` are never saved.

    {
      "desks": [
        {
          "name": "Web Dev",
          "focus": 1,
          "apps": [
            { "workspace": 1, "desktop": "google-chrome.desktop", "class": "google-chrome" },
            { "workspace": 2, "command": ["ghostty", "--working-directory=~/src/app"], "class": "com.mitchellh.ghostty" },
            { "workspace": 3, "command": ["code", "~/src/app"], "class": "com.microsoft.VSCode" }
          ]
        }
      ],
      "ignore": ["org.omarchy.agent"]
    }

An app opens from a desktop entry (`"desktop"`) or from an argv list (`"command"`, never a shell line). Its `"class"` is how the new window is recognised, moved to its workspace, and skipped when it's already open.

The Super + Space rows are written into `~/.config/omarchy/extensions/omarchy-menu.jsonc`, between `>>> desk-setup` and `<<< desk-setup` markers. The rest of that file is left alone.

## From scripts

    omarchy-shell herremig.desk-setup toggle
    omarchy-shell herremig.desk-setup launch "Web Dev"
    ~/.config/omarchy/plugins/herremig.desk-setup/bin/desk-setup launch "Web Dev"

## Limits

- A terminal that was busy running something when you saved (rather than sitting at a prompt) is saved without its folder. Add it in the desks file.
- Browsers reopen as a new window, not with the tabs you had.

## Tests

    tests/run.sh
