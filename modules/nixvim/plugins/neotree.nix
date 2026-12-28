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
            action.__raw = ''function() require("window_management").tool("browser") end'';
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
            action.__raw = ''function() require("window_management").tool("browser", true) end'';
            options = {
              desc = "Close file browser";
              silent = true;
            };
          }
        ];
        plugins.neo-tree = {
          enable = true;
          settings = {
            close_if_last_window = false;
            # Directory arguments select a workspace; qb opens the browser.
            filesystem.hijack_netrw_behavior = "disabled";
            open_files_do_not_replace_types = [
              "terminal"
              "trouble"
              "qf"
              "codex"
              "aerial"
            ];
            event_handlers = [
              {
                event = "file_open_requested";
                handler.__raw = ''
                  function(event)
                    if event.open_cmd ~= "edit" then return end
                    local buf = event.bufnr
                    if not buf or buf < 0 then buf = vim.fn.bufadd(event.path) end
                    require("window_management").focus_editor(buf)
                    vim.cmd.buffer(buf)
                    return { handled = true }
                  end
                '';
              }
            ];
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
