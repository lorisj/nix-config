{ ... }:
let
  # Fallback pane colors. The opaque bar color is the shader's mask.
  material = {
    editor = "#20242c";
    sidebar = "#232630";
    terminal = "#22272e";
    bar = "#1b1c25";
  };
in
{
  flake.nixvimModules.glass =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.editor.nixvim.glass.enable =
        lib.mkEnableOption "Glass Islands and the Color Wash statusline"
        // {
          default = true;
        };
      config = lib.mkIf config.editor.nixvim.glass.enable {
        extraPlugins = [
          (pkgs.vimUtils.buildVimPlugin {
            pname = "glass";
            version = "1.0";
            src = ./glass;
          })
        ];
        opts = {
          termguicolors = true;
          laststatus = 2;
          cmdheight = 1;
          winborder = "rounded";
          # Keep ordinary splits and their navigation/resizing behavior.
          fillchars = lib.mkForce {
            eob = " ";
            vert = " ";
            horiz = " ";
            horizup = " ";
            horizdown = " ";
            vertleft = " ";
            vertright = " ";
            verthoriz = " ";
          };
        };
        extraConfigLua = ''
          require("glass").setup(vim.json.decode([==[${
            builtins.toJSON (material // { python = lib.getExe pkgs.python3; })
          }]==]))
        '';
      };
    };

  flake.homeModules.terminal.kittyGlass =
    { config, lib, ... }:
    let
      shaderSupported = lib.versionAtLeast config.programs.kitty.package.version "0.49.0";
      palette = config.colorScheme.palette;
    in
    {
      config = lib.mkIf config.programs.kitty.enable {
        programs.kitty.settings = lib.optionalAttrs shaderSupported {
          custom_shaders = "nixvim-color-wash";
        };
        programs.kitty.extraConfig = ''
          env NIXVIM_GLASS=1
        ''
        + lib.optionalString shaderSupported ''
          env NIXVIM_COLOR_WASH=1
        '';
        xdg.configFile = lib.mkIf shaderSupported {
          "kitty/shaders/nixvim-color-wash.slang".source = ./glass/color-wash.slang;
          "kitty/shaders/nixvim-color-wash.pipeline".text = ''
            var uint ACCENT_PURPLE = 0x${palette.base0E}
            var uint ACCENT_TEAL = 0x${palette.base0C}

            # Keep a wash visible while animation is paused.
            startgroup
                animation_step 0
                shaders nixvim-color-wash
            endgroup

            # Neovim starts/stops this clock on focus, suspend, and exit.
            startgroup
                animation_start user:nixvim-wash-on
                animation_stop user:nixvim-wash-off | os-window-focus-out
                animation_step 66
                var bool CLOCK_ONLY = true
                shaders nixvim-color-wash
            endgroup
          '';
        };
      };
    };
}
