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
            action = "<cmd>FloatermToggle<cr><cmd>startinsert<cr>";
            options.desc = "Toggle terminal";
          }
          {
            mode = "t";
            key = "${navigationPrefix}t";
            action = "<cmd>FloatermToggle<cr><cmd>startinsert<cr>";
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
            action = "<cmd>FloatermHide<cr>";
            options.desc = "Close terminal";
          }
        ];
      };
    };
}
