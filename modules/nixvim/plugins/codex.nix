{ ... }:
{
  flake.nixvimModules.plugins.codex =
    {
      aiAssistant ? "claude-code",
      config,
      lib,
      pkgs,
      ...
    }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
      codex-nvim = pkgs.vimUtils.buildVimPlugin {
        name = "codex.nvim";
        src = pkgs.fetchFromGitHub {
          owner = "johnseth97";
          repo = "codex.nvim";
          rev = "e1149cbc875ff71ee21f8832b9fe815a270442b3";
          hash = "sha256-hvBsqLzV3oCVWK4Ll/YDrDhZSTjpvUjTpDQz6SFbtVo=";
        };
      };
    in
    {
      config = lib.mkIf (aiAssistant == "codex") {
        extraPlugins = [
          codex-nvim
        ];
        extraConfigLua = ''
          require('codex').setup({
            keymaps = {
              toggle = nil,
              quit = '<C-q>',
            },
            border = 'rounded',
            width = 0.45,
            height = 0.8,
            autoinstall = false,
            panel = true,
            use_buffer = false,
          })
        '';
        keymaps = [
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}c";
            action.__raw = ''function() require("window_management").tool("codex") end'';
            options.desc = "Toggle Codex";
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}C";
            action.__raw = ''function() require("window_management").tool("codex", true) end'';
            options.desc = "Close Codex";
          }
        ];
      };
    };
}
