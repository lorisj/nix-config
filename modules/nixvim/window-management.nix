{ lib, self, ... }:
{
  flake.nixvimModules.windowManagement =
    { config, pkgs, ... }:
    let
      cfg = config.editor.nixvim.windowManagement;
      prefix = config.editor.nixvim.navigationPrefix;
      renderKey =
        binding:
        if binding.key == "equal" then
          (if binding.shift then "+" else "=")
        else if binding.key == "minus" then
          (if binding.shift then "_" else "-")
        else if binding.shift then
          lib.toUpper binding.key
        else
          binding.key;
      mapping = key: desc: call: {
        mode = [
          "n"
          "i"
          "t"
          "v"
        ];
        key = "${prefix}${key}";
        action.__raw = "function() require('window_management').dispatch(function() ${call} end) end";
        options = {
          silent = true;
          inherit desc;
        };
      };
      sharedMapping =
        binding:
        let
          argument =
            if binding.action == "close" then
              ""
            else if binding.action == "resize" then
              builtins.toString binding.amount
            else
              builtins.toJSON binding.direction;
        in
        mapping (renderKey binding) "${binding.action} pane"
          "require('window_management').${binding.action}(${argument})";
    in
    {
      options.editor.nixvim.windowManagement = {
        resizeColumns = lib.mkOption {
          type = lib.types.ints.positive;
          default = 5;
          description = "Columns added or removed by a horizontal resize step.";
        };
        resizeRows = lib.mkOption {
          type = lib.types.ints.positive;
          default = 2;
          description = "Rows added or removed by a vertical resize step.";
        };
      };
      config = {
        extraPlugins = [
          (pkgs.vimUtils.buildVimPlugin {
            pname = "window-management";
            version = "1.0";
            src = ./window-management;
          })
        ];
        extraConfigLua = ''
          require("window_management").setup(vim.json.decode([==[${builtins.toJSON cfg}]==]))
        '';
        # Keep ordinary buffers loaded when their last view is closed.
        opts.hidden = true;
        keymaps = map sharedMapping self.windowManagement.bindings ++ [
          (mapping "<CR>" "New editor pane" "require('window_management').new()")
          (mapping "m" "Focus last editor pane" "require('window_management').focus_editor()")
        ];
      };
    };
}
