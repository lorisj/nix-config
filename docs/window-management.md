# Window management

`modules/window-management.nix` defines `flake.windowManagement.bindings`.
AeroSpace and Neovim generate their window bindings from this shared list.
Each entry describes a key, Shift modifier, action, and direction or resize sign.

The AeroSpace adapter uses `displayModKey` (`cmd` on the MacBook), translates
actions into AeroSpace commands, and refreshes Sketchybar after moves and closes.
The Neovim adapter uses `editor.nixvim.navigationPrefix` (`q`) and calls the
local `window_management` Lua plugin. Both the Home Manager editor and the
standalone `packages.nixvim` consume the same bindings.

## Shared bindings

Here `!` means Cmd in AeroSpace and the `q` prefix in Neovim.

| Binding | Action |
| --- | --- |
| `!h/j/k/l` | Focus left/down/up/right |
| `!H/J/K/L` | Move left/down/up/right |
| `!=` | Grow |
| `!-` | Shrink |
| `!q` | Close the focused window/pane (`Cmd+q` / `qq`) |

Shifted `+` is not bound. Resizing follows the parent split's orientation.
AeroSpace changes sizes by 50 pixels; Neovim defaults to 5 columns or 2 rows,
configured through `editor.nixvim.windowManagement.resizeColumns/resizeRows`.

Close is defined once as `{ key = "q"; action = "close"; }`. Neovim translates
it to the pane manager's `close()`. AeroSpace owns Cmd+q and runs
`close-focused-window`. For most apps this calls `aerospace close` on the
focused OS window.

For Kitty, the helper matches AeroSpace's window ID to Kitty's
`platform_window_id` over the existing per-process socket and asks Kitty to
run `close_os_window`. This keeps the window in AeroSpace's layout while
Kitty asks about running commands. If the two apps disagree about focus,
the helper leaves the window alone.

Neovim moves real windows, retaining their buffers, views, and plugin window
IDs. Movement reorders siblings, enters neighboring split groups, leaves a
group, or forms an outer row/column at a boundary. Focus stops at the edge.

## Neovim bindings

| Binding | Action |
| --- | --- |
| `q<Enter>` | Open a fresh editor pane beside/below the last editor |
| `qm` | Return to the most recently focused editor pane |
| `qb` / `qB` | Toggle/focus the file browser / close it |
| `qc` / `qC` | Toggle/focus Codex / close it |
| `qa` / `qA` | Toggle/focus symbols / close them |
| `qd` / `qD` | Toggle/focus diagnostics / close them |
| `qg` / `qG` | Toggle/focus floating Git / close it |
| `qt` / `qT` | Toggle/focus the floating terminal / hide it |

Tool bindings reuse a visible pane anywhere in the Neovim instance. Pressing
the lowercase binding while that tool is focused hides it and restores the
originating focus. Uppercase closes the tool even from another pane.
Tiled tools remember their size and position relative to a surviving neighboring
pane. Codex and shell sessions survive hiding; closing Git ends its temporary
terminal job.

Directional focus from a float dismisses it and navigates the underlying
layout. Resizing a float adjusts the float itself. Pane commands work in normal,
insert, visual, and terminal modes; focusing a terminal resumes terminal input.
The optional Claude Code integration retains its existing selection bindings.

`vim .` (or `vim` without a file) starts with a blank workspace: no file tab
and no browser. A directory argument sets the tab's working directory. Use
`qb` to open the browser, then select a file to create an editor pane; `qc`
can also open Codex directly in the blank workspace. Tools do not require an
editor pane. `q<Enter>` creates exactly one editor when none exists.

`qq` preserves loaded file buffers and unsaved edits. Closing the last editor
leaves any tools open; closing the final pane returns to the blank workspace.
Neovim still requires an internal buffer, so that workspace uses an unlisted,
noneditable placeholder without file tabs, line numbers, or a file statusline.
`J/K` cycle file buffers. `X` closes a file with the usual save/discard/cancel
prompt, selecting another file or retiring its pane. Tool buffers are never
used as replacement files, which prevents a second view of Codex appearing.

## AeroSpace bindings

Desktop launchers and workspace controls remain local to AeroSpace:
Cmd+Enter opens Kitty, Cmd+b opens Chrome, Cmd+0–9 switches workspaces, and
Cmd+Shift+0–9 moves a window to a workspace. Other desktop bindings, including
the command palette, are unchanged.

## Validation

Run the layout and lifetime checks with:

```sh
nvim --headless -u NONE -i NONE -l tests/window_management.lua
```

Build the editor and run `tests/window_management_plugins.lua` with that build's
`bin/nvim --headless -i NONE -c 'luafile tests/window_management_plugins.lua'`.
Also run `bin/nvim --headless -i NONE . -c 'luafile tests/window_management_workspace.lua'`
to check blank startup and closing/reopening files alongside a live Codex session.
Use temporary `XDG_DATA_HOME`, `XDG_CACHE_HOME`, and `XDG_STATE_HOME` directories
to isolate plugin state. The plugin test substitutes local echo processes for
Codex, the shell, and Git; it does not send assistant requests or perform Git
operations. The existing standalone editor dependency on Barbar may require
`NIXPKGS_ALLOW_UNFREE=1 nix build --impure`.
