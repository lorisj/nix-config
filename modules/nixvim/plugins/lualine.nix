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
        lualine_c = [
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
          # Glass uses blank local statuslines as bottom padding and renders
          # its shared dock below them. Keep lualine for the non-glass fallback.
          enable = !config.editor.nixvim.glass.enable;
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
