# Glass Islands + Color Wash

The panes have rounded, translucent backgrounds with the wallpaper visible
through them and through the gaps. The Color Wash status bar keeps the Circus
palette, with a slow lavender/teal field beneath the active context.

Apply the configuration with the usual rebuild, then fully quit and restart
Kitty and open a new Neovim instance. On the MacBook:

```sh
sudo darwin-rebuild switch --flake .#macbook
```

In Neovim, `:ColorWash` reports the status bar's rendering mode;
`:ColorWash pause` and `:ColorWash resume` control continuous animation. The
shader requests a frame every 66 ms while Neovim is focused. Ordinary terminal
redraws can still update its phase when continuous animation is paused.

## Rounded panes

Neovim's `winborder` option only rounds floating windows. The split backgrounds
instead use a transparent RGBA layer rendered with the [Kitty graphics
protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/), beneath the text.
The material is about 30% opaque, has antialiased corners and a subtle rim, and
leaves the wallpaper exposed in the gutters. It does not blur the wallpaper.

The layer follows Neovim's actual split geometry, including horizontal splits,
resizing and tab changes. Windows remain ordinary splits, so normal navigation
and plugins keep working. Popup areas are excluded from the layer. Scrolling
repositions the existing texture; layout changes regenerate it. Suspend and
exit delete only this plugin's image. No wallpaper replacement, global image
clearing, or extra editor windows are used.

This requires Neovim 0.12's `nvim_ui_send()` and Kitty. The Home Manager module
sets `NIXVIM_GLASS=1` to enable it. Other terminals, GUI clients and tmux use
ordinary pane backgrounds; they do not get rounded pane materials. The helper
uses the Python standard library and is packaged with the Neovim configuration.

## Color Wash

Kitty 0.49 or newer enables the status bar shader. Other terminals and tmux get
a static gradient. Animation events use the remote control socket already
configured for Kitty on this MacBook.

The shader recognizes the dedicated opaque status bar color `#1b1c25` without
moving pixels. Keep that color in `modules/nixvim/glass.nix` in sync with
`MASK_COLOR` in `modules/nixvim/glass/color-wash.slang` when changing it. Another
application drawing that exact opaque color will also receive the wash.

The flake-parts module in `modules/nixvim/glass.nix` wires both integrations.
The Lua modules under `modules/nixvim/glass/lua/loris` handle the statusline,
window highlights, layout tracking and graphics lifecycle. `render-panes.py`
creates the material; it does not read or modify buffer content. Set
`loris.nixvim.glass.enable = false` in a nixvim module's `config` to disable the
pane styling and use a basic text statusline.

## Checks

```sh
nvim --headless -u NONE -i NONE -l tests/glass.lua
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -p 'glass_panes.py'
NIXPKGS_ALLOW_UNFREE=1 nix build --impure .#nixvim
```

The raster checks verify rounded cutouts, translucent material, open gutters,
popup exclusions and ownership of graphics commands. The Lua checks cover
split geometry, statusline rendering, diagnostics and terminal fallbacks.
