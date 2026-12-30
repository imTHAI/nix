# GNOME Shell stylesheet: Stylix's own, plus what it has no hook for (bubble bar, dock
# outline, login background). Used by the session and by the login screen.
{ lib, runCommand, writeText, callPackage, inputs, colors, ambiance }:
let
  c = colors.withHashtag;
  base = callPackage "${inputs.stylix}/modules/gnome/theme.nix" {
    inherit colors;
    inherit (inputs.stylix) inputs;
  };
  background = callPackage ./wallpaper.nix { inherit ambiance; bootMenu = true; };

  # Top bar without a bar: each item floats in its own bubble. Panel buttons are
  # filled with an inset box-shadow, not a background, because GNOME fakes their
  # padding with a transparent border. The clock paints its child instead of itself.
  extra = writeText "extra.css" ''
    #panel, #panel:overview {
      background-color: transparent;
      box-shadow: none;
      height: 2.6em;
    }
    #panel .panel-button,
    #panel:overview .panel-button,
    #panel.login-screen .panel-button,
    #panel.unlock-screen .panel-button {
      color: ${c.base05};
      box-shadow: inset 0 0 0 100px ${c.base01};
    }
    #panel .panel-button.clock-display .clock {
      color: ${c.base05};
      box-shadow: inset 0 0 0 100px ${c.base01};
    }
    #panel .panel-button:hover,
    #panel .panel-button:checked,
    #panel .panel-button.clock-display:hover .clock,
    #panel .panel-button.clock-display:checked .clock {
      box-shadow: inset 0 0 0 100px ${c.base02};
    }
    #panel .panel-button#panelActivities .workspace-dot {
      background-color: ${c.base0D};
    }
    #dashtodockContainer #dash .dash-background {
      border: 2px solid ${c.base02};
      border-radius: 28px;
    }
    #lockDialogGroup {
      background-color: ${c.base00};
      background-image: url("file://${background}");
      background-size: cover;
    }
  '';
in
runCommand "naboo-shell-theme" { } ''
  mkdir $out
  cat ${base}/share/gnome-shell/gnome-shell.css ${extra} > $out/gnome-shell-light.css
  ln -s gnome-shell-light.css $out/gnome-shell-dark.css
''
