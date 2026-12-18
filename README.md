# Redbad

<table border="0">
<tr>
<td valign="top" style="margin:0;padding:0">
A small terminal app for macOS with keyboard shortcuts to manage windows, tabs and panes.
</td>
<td valign="top">
<img src="App/icon.png" alt="Redbad logo: a bearded king with a helmet, in white on red" width="60" style="margin:0;padding:0">
</td>
</tr>
</table>


## Shortcuts

| Action | Keys |
|---|---|
| New window | `Cmd+N` |
| New tab | `Cmd+T` |
| Show all windows, tabs, panes and layouts, and go to one | `Cmd+K` |
| Previous / next tab | `Cmd+Option+Left` / `Cmd+Option+Right` |
| Go to tab 1 to 9 | `Cmd+1` to `Cmd+9` |
| Add a pane on the right | `Cmd+D` |
| Add a pane on that side | `Cmd+Shift+arrow` |
| Focus the pane on that side | `Cmd+arrow` |
| Close the current pane | `Cmd+W` |
| Save this window as a layout | `Cmd+S` |
| Reopen the layout of this window | `Cmd+R` |
| Open the config file | `Cmd+,` |
| Open a link | `Cmd+click` |

Every window gets a random name in West Frisian, so you can find it in the overview.
New tabs and panes start in the folder you are in. Redbad asks before it closes
something that still has a program running.

## Layouts

A layout is a window with its tabs, panes, folders and commands. To make one, arrange a
window and press `Cmd+S`. To add commands, press `Cmd+,` (**Redbad > Settings…**), which
opens your config file `redbad-config.json`:

```json
{
  "layouts": {
    "website": {
      "openAtStart": true,
      "tabs": [
        { "dir": "~/dev/website", "run": "claude" },
        {
          "row": [
            { "dir": "~/dev/website", "run": "npm start", "size": 2 },
            { "column": [{ "dir": "~/dev/website" }, { "dir": "~/dev/api" }] }
          ]
        }
      ]
    }
  }
}
```

- `openAtStart`: `true` opens the layout when Redbad starts. Without any, you get one
  normal window.
- Each item in `tabs` is a tab: a pane, a `row` or a `column`. You can nest rows and columns.
- `dir`: the folder. Starts with `/` or `~/`. Without it, the pane starts in your home folder.
- `run`: a command to run in the shell.
- `size`: how much space a part gets compared to the others in its row or column. The default is 1.

The overview (`Cmd+K`) lists the layouts that are not open yet. You don't have to restart
Redbad after you change the file. An open window doesn't change by itself: the overview shows
`changed` next to it, and `Cmd+R` closes it and opens the new version.

Saving a window again keeps `openAtStart`, and the folder and command of each pane from the layout, also when
you used `cd` in it. Panes you added get their current folder and no command. Saving
rewrites the file, so your own line breaks and order are not kept.

If there is a mistake in the file, Redbad tells you what is wrong, and doesn't save.

To open a layout from Terminal or another app, use a `redbad://` link:

```sh
open "redbad://layout/website"
```

This starts Redbad if it isn't running, and opens the layout, or brings its window to the
front if it is already open. This only works with the installed app, not with `swift run`.

## Config file

Redbad keeps `redbad-config.json` in `~/.config/redbad/`. To keep it somewhere else, such
as in your dotfiles, choose **Redbad > Choose Config Folder…**. If that folder has no
`redbad-config.json` yet, Redbad copies your current one there. The old file stays where it
was.

A JSON Schema describes what the file may contain. It comes with the app:

```
/Applications/Redbad.app/Contents/Resources/redbad-config.schema.json
```

Redbad adds a `"$schema"` line with this path to your config file, so editors such as VS
Code show mistakes while you type. You can also point an AI agent to it: "I use Redbad, its
config schema is in the file above, help me make a layout for this project."

## Install

You need macOS 27 or newer and Apple's Command Line Tools
(`xcode-select --install`). Xcode is not needed.

```sh
git clone https://github.com/bouwe77/redbad.git
cd redbad
./install.sh
```

This builds `Redbad.app` and puts it in `/Applications`. There is no ready-made
download yet.

## Development

Use `swift run` to build and start Redbad without installing it.

- `Sources/Redbad/main.swift`: windows, the menu and its shortcuts
- `Sources/Redbad/Config.swift`: reads and checks the config file
- `App/redbad-config.schema.json`: the same rules as a JSON Schema. Change it together with
  `Config.swift`.
- `Sources/Redbad/WindowNames.swift`: the words for window names, easy to change
- `Sources/Redbad/TabView.swift`: the panes in a tab
- `Sources/Redbad/PaneView.swift`: one terminal, and the only file that knows about SwiftTerm

## Redbad?

The UX of this app is inspired by Rex. Since "rex" is Latin for "king", I named my app
after our own medieval Frisian king,
[Redbad](https://en.wikipedia.org/wiki/Radbod_of_Frisia), who ruled Frisia around the
year 700.

## Thanks

[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza does the
hard part: the terminal itself.

## License

[MIT](LICENSE)
