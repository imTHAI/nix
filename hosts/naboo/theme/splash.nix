# Plymouth theme: the mascot wobbles like a pudding on the ambiance colours. Without a
# mascot, a heart does. Frames are drawn at build time because Plymouth scripts can
# only move, scale and rotate whole images.
{ lib, runCommand, resvg, gawk, writeText, nunito, ambiance }:
let
  inherit (ambiance) palette mascot;
  frames = 30;
  figure =
    if mascot != null then builtins.readFile mascot.splash
    else ''<path fill="#${palette.base0D}" transform="translate(900 740) scale(10)"
      d="M0 12 C-26 -6 -18 -26 -5 -22 Q0 -20 0 -13 Q0 -20 5 -22 C18 -26 26 -6 0 12 Z"/>'';
  # Squashed and skewed around the middle of its base, which stays put.
  frame = writeText "frame.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="600 250 600 650" width="300" height="325">
      <g transform="translate(900 862) skewX(@skew@) scale(@sx@ @sy@) translate(-900 -862)">
        ${figure}
      </g>
    </svg>
  '';
  name = writeText "name.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" width="400" height="70">
      <text x="200" y="48" text-anchor="middle" font-family="Nunito" font-size="40"
        font-weight="700" letter-spacing="6" fill="#${palette.base05}">naboo</text>
    </svg>
  '';
  # Scaled down by 2 %: Plymouth adds noise to its background gradient, and a channel
  # at 255 wraps around to 0, which covers the cream in cyan pixels.
  channel = i: c: toString (0.98 * (lib.fromHexString (builtins.substring i 2 c)) / 255.0);
  rgb = c: lib.concatMapStringsSep ", " (i: channel i c) [ 0 2 4 ];
  script = writeText "purin.script" ''
    Window.SetBackgroundTopColor(${rgb palette.base00});
    Window.SetBackgroundBottomColor(${rgb palette.base01});
    cx = Window.GetWidth() / 2;
    cy = Window.GetHeight() / 2;

    for (i = 0; i < ${toString frames}; i++)
      frame[i] = Image("frame-" + i + ".png");
    mascot = Sprite(frame[0]);
    mascot.SetPosition(cx - frame[0].GetWidth() / 2, cy - frame[0].GetHeight() * 0.65, 1);

    name.image = Image("name.png");
    name.sprite = Sprite(name.image);
    name.sprite.SetPosition(cx - name.image.GetWidth() / 2, cy + frame[0].GetHeight() * 0.42, 1);

    # Called about 50 times per second.
    tick = 0;
    fun refresh () {
      tick = (tick + 1) % ${toString (frames * 2)};
      mascot.SetImage(frame[Math.Int(tick / 2)]);
    }
    Plymouth.SetRefreshFunction(refresh);

    # fsck progress and similar.
    fun message (text) {
      note.image = Image.Text(text, ${rgb palette.base05});
      note.sprite = Sprite(note.image);
      note.sprite.SetPosition(cx - note.image.GetWidth() / 2, Window.GetHeight() * 0.88, 1);
    }
    Plymouth.SetMessageFunction(message);
  '';
in
runCommand "naboo-plymouth" { nativeBuildInputs = [ resvg gawk ]; } ''
  dir=$out/share/plymouth/themes/naboo
  mkdir -p $dir
  for i in $(seq 0 ${toString (frames - 1)}); do
    set -- $(LC_ALL=C awk -v i=$i 'BEGIN { t = 6.2831853 * i / ${toString frames}
      printf "%.4f %.4f %.4f", 2.2 * cos(t), 1 - 0.035 * sin(t), 1 + 0.045 * sin(t) }')
    substitute ${frame} frame.svg --subst-var-by skew $1 --subst-var-by sx $2 --subst-var-by sy $3
    resvg frame.svg $dir/frame-$i.png
  done
  resvg --skip-system-fonts --use-fonts-dir ${nunito}/share/fonts ${name} $dir/name.png
  cp ${script} $dir/naboo.script
  cat > $dir/naboo.plymouth <<PLY
  [Plymouth Theme]
  Name=naboo
  ModuleName=script

  [script]
  ImageDir=$dir
  ScriptFile=$dir/naboo.script
  PLY
''
