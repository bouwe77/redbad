# Redbad

<table>
<tr>
<td style="margin:0;padding:0">
A small terminal app for macOS with keyboard shortcuts to manage windows, tabs and panes.
</td>
<td>
<img src="App/logo.jpeg" alt="Redbad logo: a bearded king with a helmet" width="60">
</td>
</tr>
</table>


## Shortcuts

| Action | Keys |
|---|---|
| New window | `Cmd+N` |
| New tab | `Cmd+T` |
| Show all windows, tabs and panes, and go to one | `Cmd+K` |
| Previous / next tab | `Cmd+Option+Left` / `Cmd+Option+Right` |
| Go to tab 1 to 9 | `Cmd+1` to `Cmd+9` |
| Add a pane on the right | `Cmd+D` |
| Add a pane on that side | `Cmd+Shift+arrow` |
| Focus the pane on that side | `Cmd+arrow` |
| Close the current pane | `Cmd+W` |
| Open a link | `Cmd+click` |

Every window gets a random name in West Frisian, so you can find it in the overview.
New tabs and panes start in the folder you are in. Redbad asks before it closes
something that still has a program running.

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
