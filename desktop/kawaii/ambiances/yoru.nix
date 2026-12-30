# Yoru: night blue, lavender and star yellow, a cat asleep under the moon.
{
  polarity = "dark";
  cursor   = "Lavender";
  folders  = "violet";
  mascot = {
    # Back to front, in the 1920x1080 frame of the wallpaper.
    scene = [ ./yoru/back.svg.part ./yoru/cloud.svg.part ./yoru/cat.svg.part ./yoru/star.svg.part ];
    # The part that moves on the boot splash.
    splash = ./yoru/cat.svg.part;
  };
  palette = {
    base00 = "1b1d36"; base01 = "262947"; base02 = "363a61"; base03 = "6a6f9e";
    base04 = "a3a7d0"; base05 = "e6e4f7"; base06 = "f1effc"; base07 = "fffdf2";
    base08 = "f28ba0"; base09 = "f5b58a"; base0A = "f7dc8a"; base0B = "a6dba0";
    base0C = "8fd6d6"; base0D = "b9a7f2"; base0E = "e5a3dc"; base0F = "c99b86";
  };
}
