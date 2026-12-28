{ ... }:
{
  flake.nixvimModules.plugins.aerial =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        plugins.aerial = {
          enable = true;
          settings = {
            attach_mode = "global";
            backends = [
              "treesitter"
              "lsp"
              "markdown"
              "man"
            ];
            keymaps = {
              "<CR>" = "actions.jump";
              "j" = "actions.down_and_scroll";
              "k" = "actions.up_and_scroll";
              "q" = false;
              "?" = "actions.show_help";
            };
          };
        };
        keymaps = [
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}a";
            action.__raw = ''function() require("window_management").tool("symbols") end'';
            options.silent = true;
            options.desc = "Toggle aerial";
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}A";
            action.__raw = ''function() require("window_management").tool("symbols", true) end'';
            options = {
              desc = "Close aerial";
              silent = true;
            };
          }
        ];

      };
    };
}
