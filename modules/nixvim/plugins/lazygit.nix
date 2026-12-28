{ ... }:
{
  flake.nixvimModules.plugins.lazygit =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        plugins.lazygit = {
          enable = true;
          settings = {
            floating_window_border_chars = [
              "╭"
              "━"
              "╮"
              "┃"
              "╯"
              "━"
              "╰"
              "┃"
            ];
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
            key = "${navigationPrefix}g";
            action.__raw = ''function() require("window_management").tool("git") end'';
            options.desc = "LazyGit toggle";
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}G";
            action.__raw = ''function() require("window_management").tool("git", true) end'';
            options.desc = "Close LazyGit";
          }
        ];
      };
    };
}
