{ self, ... }:
{
  flake.darwinModules.display.sketchybar =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      palette = config.home-manager.users.${config.system.primaryUser}.colorScheme.palette;
      # TODO: generalized option for font
      textFont =
        config.home-manager.users.${config.system.primaryUser}.programs.kitty.font.name or "Iosevka";
      alpha = opacity: base: "0x${opacity}${palette.${base}}";
      colors = {
        barBackground = alpha "40" "base00";
        barBorder = alpha "66" "base03";
        surface = alpha "a6" "base00";
        text = alpha "ff" "base07";
        border = alpha "dd" "base03";
        selected = alpha "ff" "base0D";
        selectedText = alpha "ff" "base07";
        accent = alpha "ff" "base0C";
        # The former border accents now provide translucent neon baseline rails.
        frontApp = alpha "cc" "base08";
        caltrain = alpha "cc" "base0D";
        wifi = alpha "cc" "base0B";
        volume = alpha "cc" "base0C";
        battery = alpha "cc" "base0A";
        time = alpha "cc" "base0E";
        frontAppBorder = alpha "ff" "base08";
        caltrainBorder = alpha "ff" "base0D";
        wifiBorder = alpha "ff" "base0B";
        volumeBorder = alpha "ff" "base0C";
        batteryBorder = alpha "ff" "base0A";
        timeBorder = alpha "ff" "base0E";
        accentText = alpha "ff" "base07";
        batteryAccent = alpha "ff" "base0A";
        wifiAccent = alpha "ff" "base0B";
      };
      iconDir = self.assets.directories.programIcons;
      powerlineFont = "${pkgs.nerd-fonts.symbols-only}/share/fonts/truetype/NerdFonts/Symbols/SymbolsNerdFont-Regular.ttf";
      caltrainPlugin = pkgs.replaceVarsWith {
        src = ./plugins/caltrain.js;
        isExecutable = true;
        replacements = {
          node = "${pkgs.nodejs}/bin/node";
        };
      };
      assetGenerators = self.assetGenerators.${pkgs.stdenv.hostPlatform.system};
      textureSource = assetGenerators.starSpecks {
        inherit palette;
      };
      barTexture = assetGenerators.sketchybarTexture {
        source = "${textureSource}/wall-pattern.png";
        frameSource = "${textureSource}/frames/terminal";
      };
      textureAnimationController = pkgs.writeText "animate-terminal-textures.py" ''
        import glob
        import os
        import stat
        import subprocess
        import time


        FRAME_INTERVAL_SECONDS = 0.05
        BAR_FRAMES = sorted(glob.glob("${barTexture}/frames/frame-*.png"))


        def run(command):
            subprocess.run(
                command,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )


        frame = 0
        next_frame_at = time.monotonic()

        while True:
            run(
                [
                    "sketchybar",
                    "--set",
                    "bar.texture",
                    f"background.image={BAR_FRAMES[frame]}",
                    "background.image.drawing=on",
                ]
            )

            for socket in glob.glob("/tmp/kitty-background-*"):
                try:
                    if not stat.S_ISSOCK(os.stat(socket).st_mode):
                        continue
                except FileNotFoundError:
                    continue

                run(
                    [
                        "kitten",
                        "@",
                        "--to",
                        f"unix:{socket}",
                        "set-background-image",
                        "--no-response",
                        # The pane watcher marks every terminal in an OS window
                        # while it owns that window's static blurred background.
                        "--match",
                        "not var:glass_static_background",
                        "--layout",
                        "tiled",
                        str(frame),
                    ]
                )

            frame = (frame + 1) % len(BAR_FRAMES)
            next_frame_at += FRAME_INTERVAL_SECONDS
            now = time.monotonic()
            if next_frame_at <= now:
                # Do not skip visual states after a scheduling stall. Re-anchor
                # the clock and continue with the next adjacent frame.
                next_frame_at = now + FRAME_INTERVAL_SECONDS
            time.sleep(next_frame_at - now)
      '';
      textureAnimation = pkgs.writeShellApplication {
        name = "animate-terminal-textures";
        runtimeInputs = [
          pkgs.kitty
          pkgs.python3
          pkgs.sketchybar
        ];
        text = "exec python ${textureAnimationController}";
      };
      configDir = pkgs.runCommand "sketchybar-pill-config" { } ''
        mkdir -p $out/plugins

        cp ${./sketchybar/sketchybarrc.zsh} $out/sketchybarrc
        cp ${./sketchybar/plugins}/*.sh $out/plugins/

        substituteInPlace $out/sketchybarrc \
          --replace "@pluginDir@" "$out/plugins" \
          --replace "@zsh@" "${pkgs.zsh}" \
          --replace "@sketchybar@" "${pkgs.sketchybar}" \
          --replace "@aerospace@" "${pkgs.aerospace}" \
          --replace "@iconDir@" "${iconDir}" \
          --replace "@barTexture@" "${barTexture}/frames/frame-00.png" \
          --replace "@powerlineFont@" "${powerlineFont}" \
          --replace "@barBackground@" "${colors.barBackground}" \
          --replace "@barBorder@" "${colors.barBorder}" \
          --replace "@surface@" "${colors.surface}" \
          --replace "@text@" "${colors.text}" \
          --replace "@border@" "${colors.border}" \
          --replace "@selected@" "${colors.selected}" \
          --replace "@selectedText@" "${colors.selectedText}" \
          --replace "@accent@" "${colors.accent}" \
          --replace "@frontApp@" "${colors.frontApp}" \
          --replace "@caltrain@" "${colors.caltrain}" \
          --replace "@wifi@" "${colors.wifi}" \
          --replace "@volume@" "${colors.volume}" \
          --replace "@battery@" "${colors.battery}" \
          --replace "@time@" "${colors.time}" \
          --replace "@frontAppBorder@" "${colors.frontAppBorder}" \
          --replace "@caltrainBorder@" "${colors.caltrainBorder}" \
          --replace "@wifiBorder@" "${colors.wifiBorder}" \
          --replace "@volumeBorder@" "${colors.volumeBorder}" \
          --replace "@batteryBorder@" "${colors.batteryBorder}" \
          --replace "@timeBorder@" "${colors.timeBorder}" \
          --replace "@accentText@" "${colors.accentText}" \
          --replace "@batteryAccent@" "${colors.batteryAccent}" \
          --replace "@wifiAccent@" "${colors.wifiAccent}" \
          --replace "@textFont@" "${textFont}"

        substituteInPlace $out/plugins/*.sh \
          --replace "@sketchybar@" "${pkgs.sketchybar}" \
          --replace "@aerospace@" "${pkgs.aerospace}" \
          --replace "@caltrainPlugin@" "${caltrainPlugin}" \
          --replace "@iconDir@" "${iconDir}" \
          --replace "@text@" "${colors.text}" \
          --replace "@selected@" "${colors.selected}" \
          --replace "@selectedText@" "${colors.selectedText}"

        chmod +x $out/sketchybarrc $out/plugins/*.sh
      '';
    in
    {
      config = {
        environment.systemPackages = with pkgs; [
          sketchybar
          nerd-fonts.symbols-only
        ];
        fonts.packages = [ pkgs.iosevka ];

        system.defaults.NSGlobalDomain._HIHideMenuBar = true;

        services.aerospace.settings.exec-on-workspace-change = lib.mkAfter [
          "${pkgs.bash}/bin/bash"
          "-c"
          "${pkgs.sketchybar}/bin/sketchybar --trigger aerospace_workspace_change FOCUSED_WORKSPACE=$AEROSPACE_FOCUSED_WORKSPACE PREV_WORKSPACE=$AEROSPACE_PREV_WORKSPACE"
        ];

        services.aerospace.settings.on-window-detected = lib.mkAfter [
          {
            run = "exec-and-forget ${pkgs.sketchybar}/bin/sketchybar --trigger aerospace_workspace_change";
          }
        ];

        services.aerospace.settings.on-focus-changed = lib.mkAfter [
          "exec-and-forget ${pkgs.sketchybar}/bin/sketchybar --trigger aerospace_workspace_change"
        ];

        launchd.user.agents.sketchybar = {
          serviceConfig = {
            ProgramArguments = [
              "${pkgs.sketchybar}/bin/sketchybar"
              "--config"
              "${configDir}/sketchybarrc"
            ];
            KeepAlive = true;
            RunAtLoad = true;
            StandardOutPath = "/tmp/sketchybar.out.log";
            StandardErrorPath = "/tmp/sketchybar.err.log";
          };
        };

        launchd.user.agents.terminal-texture-animation = {
          serviceConfig = {
            ProgramArguments = [
              "${textureAnimation}/bin/animate-terminal-textures"
            ];
            KeepAlive = true;
            RunAtLoad = true;
            ProcessType = "Interactive";
            StandardOutPath = "/tmp/terminal-texture-animation.out.log";
            StandardErrorPath = "/tmp/terminal-texture-animation.err.log";
          };
        };
      };
    };
}
