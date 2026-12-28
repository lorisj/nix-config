{ ... }:
{
  flake.nixvimModules.plugins.floaterm =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        plugins.floaterm = {
          enable = true;
          settings = {
            width = 0.8;
            height = 0.8;
            borderchars = "━┃━┃╭╮╯╰";
            title = "";
          };
        };
        keymaps = [
          {
            mode = [
              "n"
              "i"
              "v"
            ];
            key = "${navigationPrefix}t";
            action.__raw = ''function() require("window_management").tool("terminal") end'';
            options.desc = "Toggle terminal";
          }
          {
            mode = "t";
            key = "${navigationPrefix}t";
            action.__raw = ''function() require("window_management").tool("terminal") end'';
            options.desc = "Toggle terminal";
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}T";
            action.__raw = ''function() require("window_management").tool("terminal", true) end'';
            options.desc = "Close terminal";
          }
        ];
      };
    };
}
