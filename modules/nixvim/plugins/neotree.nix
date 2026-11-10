{ ... }:
{

  flake.nixvimModules.plugins.neotree =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        keymaps = [
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}b";
            # if focused close, else focus/open if needed
            action.__raw = ''
              function()
                if vim.bo.filetype == "neo-tree" then
                  vim.cmd("Neotree close")
                else
                  vim.cmd("Neotree action=focus reveal")
                end
              end
            '';
            options.silent = true;
            options.desc = "Toggle file browser";
          }
          {
            mode = [
              "n"
              "i"
              "t"
              "v"
            ];
            key = "${navigationPrefix}B";
            action = "<cmd>Neotree close<cr>";
            options = {
              desc = "Close file browser";
              silent = true;
            };
          }
        ];
        plugins.neo-tree = {
          enable = true;
          settings = {
            close_if_last_window = true;
            window = {
              width = 30;
              auto_expand_width = true;
              mappings.q = "noop";
            };
          };

        };
      };
    };
}
