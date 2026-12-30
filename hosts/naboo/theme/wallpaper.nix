# Draws the 1920x1080 wallpaper of an ambiance from its palette: soft gradient, pale
# bubbles, hearts and dots, then the mascot scene when there is one. With `bootMenu`
# the scene shrinks and moves down, leaving the middle to the Limine entries or the
# login box, and the last lines to Limine's countdown.
{ lib, runCommand, resvg, writeText, ambiance, bootMenu ? false }:
let
  inherit (ambiance) palette mascot;
  heart = x: y: s: r: ''
    <path transform="translate(${toString x} ${toString y}) rotate(${toString r}) scale(${toString s})"
      d="M0 12 C-26 -6 -18 -26 -5 -22 Q0 -20 0 -13 Q0 -20 5 -22 C18 -26 26 -6 0 12 Z"/>'';
  dot = x: y: r: ''<circle cx="${toString x}" cy="${toString y}" r="${toString r}"/>'';
  scene = lib.optionalString (mascot != null) (lib.concatMapStrings builtins.readFile mascot.scene);
  svg = writeText "wallpaper.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1920 1080" width="1920" height="1080">
      <defs>
        <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#${palette.base00}"/>
          <stop offset="1" stop-color="#${palette.base01}"/>
        </linearGradient>
      </defs>
      <rect width="1920" height="1080" fill="url(#bg)"/>
      <g fill="#${palette.base02}" opacity=".35">
        ${dot 210 260 150} ${dot 1720 210 190} ${dot 1010 160 110} ${dot 640 380 70} ${dot 1560 520 90}
      </g>
      <g fill="#${palette.base02}" opacity=".8">
        ${heart 330 160 1.5 (-14)} ${heart 1180 230 1.2 12} ${heart 1600 330 1.6 16}
        ${heart 700 210 1.0 (-8)} ${heart 130 520 1.2 10} ${heart 1790 560 1.1 (-12)}
      </g>
      <g fill="#${palette.base02}" opacity=".7">
        ${dot 480 270 9} ${dot 860 130 7} ${dot 1380 140 10} ${dot 1480 250 6} ${dot 250 400 7}
        ${dot 90 180 8} ${dot 1840 400 8} ${dot 560 120 6} ${dot 1090 330 7} ${dot 1700 460 6}
      </g>
      ${if bootMenu then ''
        <g transform="translate(960 1000) scale(.5) translate(-960 -1000)">
          ${scene}
        </g>'' else scene}
    </svg>
  '';
in
runCommand "naboo-wallpaper.png" { nativeBuildInputs = [ resvg ]; } ''
  resvg ${svg} $out
''
