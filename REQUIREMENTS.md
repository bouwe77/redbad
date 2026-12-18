# Redbad requirements

Redbad is a small, open source terminal app for macOS with shortcuts that are easy to
understand. It does what is listed here and nothing more.

## Principles

1. **`Cmd` is for the app.** All other keys go to the program in the terminal.
2. **Arrows always mean a direction.**
3. **Every shortcut is visible in the menu bar.** Nothing has to be memorized.
4. **Use existing parts.** Prefer macOS features and open source components over
   our own code.

## Version 1

### Windows, tabs and panes

- Open multiple windows, each with one or more tabs.
- Use the tabs built into macOS.
- Give every window a unique name: two random West Frisian words. The title bar shows it
  before the title of the current pane.
- Show an overview of all windows, tabs and panes, to go to one or open a new window.
  Each pane shows its program and folder. At the prompt, the program is the shell.
- Split a tab into panes, in any direction and as often as needed.
- Each pane runs its own shell.
- A new tab or pane starts in the folder of the current pane.
- Make it clear which pane has focus: other panes are darker, and with more than one pane
  the focused pane has a red line around it, in the window that gets the keys.
- Use one color of its own, the red of the pond-lily leaves on the Frisian flag: in the
  icon, the focus line and the Copied label. Leave everything that macOS draws as it is.
- Resize panes by dragging the divider with the mouse.
- When a pane closes, its neighbor takes the free space.
- When a shell exits, its pane closes.
- Ask for confirmation before closing a pane, tab or window, or quitting, while a
  program is still running in it.

### Layouts

- A layout describes one window: its tabs, panes, folders and commands.
- Layouts are in one file that you can edit by hand, `redbad-config.json`. Settings… in the
  Redbad menu opens it.
- The file is in `~/.config/redbad/`, unless you choose another folder from the Redbad
  menu. Redbad copies the current file to a folder that has none yet, and leaves the old
  file where it was. The menu shows the current folder.
- If the chosen folder is gone, Redbad says so and lets you choose another one.
- A JSON Schema, installed with the app, describes the file for editors and AI agents.
  Redbad adds its path to the file. Redbad itself checks the same rules in Swift.
- Each layout can be set to open at start, in order of name. Otherwise Redbad opens a normal
  window.
- A window from a layout has the name of that layout.
- The overview also lists the layouts that are not open, to open one in a new window.
- The overview shows which windows don't belong to a layout, and which have a layout that
  changed in the file since they were opened.
- Save the current window as a layout, with all its tabs and the sizes of its panes. Panes
  from a layout keep the folder and command from the file. Added panes get their current
  folder. The window takes the name you save it with.
- Ask before replacing another layout with the same name. A name used by another open
  window can't be chosen.
- Open a layout with a link such as `redbad://layout/website`, from Terminal or another app.
  This starts Redbad if needed, also with the layouts that open at start. If the layout is
  already open, its window comes to the front.
- Reopen a layout to replace the current window with the version in the file. Asks for
  confirmation if a program is still running.
- A mistake in the file gives a message that says what is wrong and where. Redbad never
  overwrites a file it can't read.
- A pane whose folder doesn't exist starts in the home folder, without running its command.

### Shortcuts

| Action | Keys |
|---|---|
| New window | `Cmd+N` |
| New tab | `Cmd+T` |
| Show the overview | `Cmd+K` |
| Add a pane on the right | `Cmd+D` |
| Add a pane on that side | `Cmd+Shift+arrow` |
| Move to the pane on that side | `Cmd+arrow` |
| Go to the previous / next tab | `Cmd+Option+Left` / `Cmd+Option+Right` |
| Go to tab 1 to 9 | `Cmd+1` to `Cmd+9` |
| Close the current pane | `Cmd+W` |
| Copy / paste | `Cmd+C` / `Cmd+V` |
| Save this window as a layout | `Cmd+S` |
| Reopen the layout of this window | `Cmd+R` |
| Open the config file | `Cmd+,` |
| Quit | `Cmd+Q` |

- Closing the last pane closes the tab. Closing the last tab closes the window.
- Moving towards a side without a pane does nothing.
- Shortcuts are fixed. There is no screen or file to change them.

### Terminal basics

- Select, copy and paste text. Selecting text copies it to the clipboard right
  away, and a short "Copied" label confirms it.
- Scroll back through earlier output, up to 10,000 lines per pane.
- Open links with `Cmd+click`, so selecting text never opens one by accident.
- Claude Code works well, including its colors, keyboard input and screen updates.

## Technical choices

- macOS 27 or newer, written in Swift.
- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT) is the terminal
  engine.
- The engine can be replaced without changing tabs, panes or shortcuts. Only the
  pane view knows about SwiftTerm.
- Redbad uses the MIT license. All its dependencies are open source, apart from
  macOS itself.

## Later

- Restore tabs, panes and their folders after a restart.

## Not planned

- Settings screen, themes or plugins
- AI features
- SSH manager
- Special support for `vim`, `tmux` or `lazygit`
