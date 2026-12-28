{ self, ... }:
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
        lib.mkEnableOption "static frosted panes and the Color Wash statusline"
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
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      shaderSupported = lib.versionAtLeast config.programs.kitty.package.version "0.49.0";
      blurSupported = lib.versionAtLeast config.programs.kitty.package.version "0.50.0";
      palette = config.colorScheme.palette;
      wallpaper = self.assetGenerators.${pkgs.stdenv.hostPlatform.system}.starSpecks {
        inherit palette;
      };
      blurWatcher = pkgs.replaceVars ./glass/kitty/watcher.py {
        python = lib.getExe (
          pkgs.python3.withPackages (ps: [
            ps.pillow
            ps.numpy
          ])
        );
        renderer = ./glass/kitty/blur-background.py;
        background =
          if pkgs.stdenv.hostPlatform.isDarwin then
            "${wallpaper}/frames/terminal/frame-00.png"
          else
            "${wallpaper}/wall-pattern.png";
      };
    in
    {
      config = lib.mkIf config.programs.kitty.enable {
        programs.kitty.settings = lib.optionalAttrs shaderSupported {
          custom_shaders = "nixvim-color-wash";
        };
        programs.kitty.extraConfig = ''
          env NIXVIM_GLASS=1
        ''
        + lib.optionalString blurSupported ''
          env NIXVIM_PANE_BLUR=1
          watcher ${blurWatcher}
        ''
        + lib.optionalString shaderSupported ''
          env NIXVIM_COLOR_WASH=1
        '';
        xdg.configFile = lib.mkIf shaderSupported {
          "kitty/shaders/nixvim-color-wash.slang".source = ./glass/color-wash.slang;
          "kitty/shaders/nixvim-color-wash.pipeline".text = ''
            var uint ACCENT_ROSE = 0x${palette.base08}
            var uint ACCENT_GOLD = 0x${palette.base0A}

            # A static wash; Kitty's existing background animation is separate.
            startgroup
                animation_step 0
                shaders nixvim-color-wash
            endgroup
          '';
        };
      };
    };
}
