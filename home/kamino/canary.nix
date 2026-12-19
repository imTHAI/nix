{ pkgs, ... }:
let
  # Stdlib only, so writePython3Bin rather than a uv shebang: nothing to resolve
  # at run time, and flake8 checks the script at build time.
  canary = pkgs.writers.writePython3Bin "canary" { flakeIgnore = [ "E501" ]; }
    (builtins.readFile ./canary.py);
in
{
  home.packages = [ canary ];
}
