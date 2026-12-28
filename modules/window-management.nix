{ lib, ... }:
let
  inherit (lib) types;
  direction = types.enum [
    "left"
    "down"
    "up"
    "right"
  ];
  binding = types.submodule {
    options = {
      key = lib.mkOption { type = types.str; };
      shift = lib.mkOption {
        type = types.bool;
        default = false;
      };
      action = lib.mkOption {
        type = types.enum [
          "focus"
          "move"
          "resize"
          "close"
        ];
      };
      direction = lib.mkOption {
        type = types.nullOr direction;
        default = null;
      };
      amount = lib.mkOption {
        type = types.enum [
          (-1)
          1
        ];
        default = 1;
      };
    };
  };
  directions = {
    h = "left";
    j = "down";
    k = "up";
    l = "right";
  };
in
{
  options.flake.windowManagement.bindings = lib.mkOption {
    type = types.listOf binding;
    description = "Shared window actions; adapters supply the modifier, commands, and resize units.";
    default =
      lib.concatLists (
        lib.mapAttrsToList (key: direction: [
          {
            inherit key direction;
            action = "focus";
          }
          {
            inherit key direction;
            action = "move";
            shift = true;
          }
        ]) directions
      )
      ++ [
        {
          key = "q";
          action = "close";
        }
        {
          key = "equal";
          action = "resize";
          amount = 1;
        }
        {
          key = "minus";
          action = "resize";
          amount = -1;
        }
      ];
  };
}
