{ ... }:
{
  flake.nixvimModules.keymappings =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        globals = {
          mapleader = " ";
          maplocalleader = " ";
        };
        keymaps = [
          # Custom-prefixed navigation/actions.
          {
            mode = "n";
            key = navigationPrefix;
            action = "<Nop>";
            options = {
              desc = "disabled bare navigation prefix";
              silent = true;
            };
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}n";
            action = "<C-\\><C-n>";
            options = {
              desc = "enter normal mode";
              silent = true;
            };
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}v";
            action = "<C-\\><C-n>v";
            options = {
              desc = "enter visual mode";
              silent = true;
            };
          }
        ];
      };
    };
}
