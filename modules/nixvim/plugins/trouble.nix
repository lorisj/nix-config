{ ... }:
{
  flake.nixvimModules.plugins.trouble =
    { config, ... }:
    let
      navigationPrefix = config.editor.nixvim.navigationPrefix;
    in
    {
      config = {
        plugins.trouble = {
          enable = true;
          settings = {
            auto_preview = true;
            focus = true;
            keys = {
              j = "next";
              k = "prev";
              q = false;
              "<cr>" = "jump_close";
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
            key = "${navigationPrefix}d";
            action.__raw = ''function() require("window_management").tool("diagnostics") end'';
            options = {
              desc = "toggle trouble diagnostics";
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
            key = "${navigationPrefix}D";
            action.__raw = ''function() require("window_management").tool("diagnostics", true) end'';
            options = {
              desc = "Close trouble diagnostics";
              silent = true;
            };
          }
          {
            mode = "n";
            key = "gd";
            action = "<cmd>Trouble lsp_definitions toggle<cr>";
            options = {
              desc = "goto definition (trouble)";
              silent = true;
            };
          }
          {
            mode = "n";
            key = "gr";
            action = "<cmd>Trouble lsp_references toggle<cr>";
            options = {
              desc = "goto references (trouble)";
              silent = true;
            };
          }
        ];
      };
    };
}
