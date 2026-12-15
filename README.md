# Desk Setup

Set up your desk for the work you're doing today. A **desk** is the set of apps a kind of work needs (browser, terminals in the right folders, editor, chat), each on its own workspace. Pick one and Desk Setup opens everything and puts each window where it belongs.

![The Desk Setup panel with three desks: Web Dev (4 of 5 apps open), Writing (1 of 3) and Research (Ready)](preview.png)

## Using it

- **Set up a desk** from the bar icon: click a desk, press Enter, or press its number 1–9. Apps that are already open on their workspace are skipped. Each new window is moved to its workspace, and a notification tells you when the desk is ready.
- **See what's open**: each desk shows its apps grouped by workspace, with their icons, and whether the desk is ready, partly open, or not open yet.
- **Save this desk**: arrange your windows, type a name and press Save (or S, then type and press Enter). Saving under an existing name replaces that desk. Chrome, Chromium and Brave windows are saved with their tabs and reopen with them, in the same profile. A Ghostty terminal that was running something, like `npm run dev`, reopens in its folder with that command typed at the prompt: press Enter to run it.
- **Remove** a desk by pressing Delete twice or right-clicking its row twice.
- **After a reboot**, the panel opens by itself to ask what you're working on. Turn this off with the `askAtLogin` setting.
- **From Super + Space**: type "Set Up My Desk" and pick a desk. You can rename the entry:

      omarchy bar set herremig.desk-setup menuLabel "Start My Day"

## Installing

    omarchy plugin add https://github.com/herremig/omarchy-desk-setup --enable

To open the panel from a key, add a line like this to `~/.config/hypr/bindings.lua`:

    o.bind("SUPER + ALT + W", "Desk Setup", { panel = "herremig.desk-setup" })

## Uninstalling

    omarchy plugin remove herremig.desk-setup

Then, if you want them gone too:

- Delete your desks: `rm ~/.config/omarchy/desk-setup.json`
- Delete the Super + Space rows: remove the lines from `>>> desk-setup` to `<<< desk-setup` in `~/.config/omarchy/extensions/omarchy-menu.jsonc`
- Delete the key binding you added to `~/.config/hypr/bindings.lua`

## The desks file

Desks live in `~/.config/omarchy/desk-setup.json`. Use **Edit** in the panel to open it and fine-tune a desk: change a terminal's directory, add a `"label"`, or set `"focus"` to the workspace to land on when it's done. Window classes listed in `ignore` are never saved.

    {
      "desks": [
        {
          "name": "Web Dev",
          "focus": 1,
          "apps": [
            { "workspace": 1, "desktop": "google-chrome.desktop", "class": "google-chrome",
              "profile": "Default", "tabs": ["https://github.com/me/app/pulls", "http://localhost:3000/"] },
            { "workspace": 2, "command": ["ghostty", "--working-directory=~/src/app"], "class": "com.mitchellh.ghostty",
              "prompt": "npm run dev" },
            { "workspace": 3, "command": ["code", "~/src/app"], "class": "com.microsoft.VSCode" }
          ]
        }
      ],
      "ignore": ["org.omarchy.agent"]
    }

A Ghostty terminal's `"prompt"` is typed into it when it opens and waits there for Enter. Add `"run": true` to have it run straight away: saving never adds that, so only commands you choose run by themselves.

A browser's `"tabs"` reopen together in one new window of its `"profile"`. Leave `"tabs"` out for an empty window.

An app opens from a desktop entry (`"desktop"`) or from an argv list (`"command"`, never a shell line). Its `"class"` is how the new window is recognised, moved to its workspace, and skipped when it's already open.

The Super + Space rows are written into `~/.config/omarchy/extensions/omarchy-menu.jsonc`, between `>>> desk-setup` and `<<< desk-setup` markers. The rest of that file is left alone.

## From scripts

    omarchy-shell herremig.desk-setup toggle
    omarchy-shell herremig.desk-setup launch "Web Dev"
    ~/.config/omarchy/plugins/herremig.desk-setup/bin/desk-setup launch "Web Dev"

## Limits

- A terminal's folder and command are read from its shell. Terminals in one process (Ghostty in single-instance mode, as Omarchy's terminal key starts it) are told apart by their titles; a window that can't be matched for certain, or one with tabs or splits, is saved with the folder its title shows, if any, and no command.
- The command saved is what was running, as the system sees it: an alias comes back expanded, and environment variables or an activated virtualenv are not saved. Commands needing root (`sudo`), ones that delete or kill, and ones whose arguments look like a password, token or key are never saved. Only Ghostty can have a command typed in; other terminals reopen in their folder.
- Tabs are read from the browser's own session file, which it updates every few seconds: a tab opened just before saving may be missed. A window is matched to its tabs by its title, so two windows showing pages with the same title can swap tabs. Firefox windows reopen without their tabs.
- Some tabs are never saved, because reopening them could do something or they hold a secret: sign-in, sign-out, unsubscribe, confirm and password-reset pages, addresses carrying a token, code, key or signature (also inside a `returnTo=`-style link), and anything that isn't a web page or a local file. Private windows are never saved.
- The desks file holds the addresses of your saved tabs and the commands your terminals were running. If you keep `~/.config` in a dotfiles repository, they go wherever it goes.

## Tests

    tests/run.sh
