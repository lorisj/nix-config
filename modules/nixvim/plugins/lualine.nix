{ ... }:
{
  flake.nixvimModules.plugins.lualine =
    { config, ... }:
    let
      # Nixvim prunes ordinary empty lists; an explicit Lua table is required
      # to stop lualine from restoring its default components around the dock.
      empty.__raw = "{}";
      sections = {
        lualine_a = empty;
        lualine_b = empty;
        lualine_c =
          if config.loris.nixvim.glass.enable then
            [
              {
                __unkeyed-1.__raw = ''function() return require("loris.glass").statusline() end'';
                padding = 0;
                separator = "";
              }
            ]
          else
            [
              "mode"
              "filename"
              "branch"
            ];
        lualine_x = empty;
        lualine_y = empty;
        lualine_z = empty;
      };
    in
    {
      config = {
        plugins.lualine = {
          enable = true;
          settings = {
            options = {
              globalstatus = true;
              always_divide_middle = false;
              component_separators = "";
              section_separators = "";
              theme = {
                normal.c = {
                  fg = "#a7a7a7";
                  bg = "NONE";
                };
                inactive.c = {
                  fg = "#a7a7a7";
                  bg = "NONE";
                };
              };
            };
            inherit sections;
            inactive_sections = sections;
          };
        };
      };
    };
}
