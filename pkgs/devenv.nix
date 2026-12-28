# nixpkgs' devenv, repaired for 2.4.0 with curl 8.24 (#67). It carries its own
# Nix 2.35, which then has two faults:
#   - nixpkgs 08188e72 builds it with the recipes of Nix's development version,
#     and it does not compile (fixed by NixOS/nixpkgs#607650);
#   - it lacks the patch nixpkgs gives its own Nix 2.35 for curl 8.24, and hangs
#     on its first download (NixOS/nix#17014).
# Any other devenv, a user's own wrapper included, comes back as it is.
# Drop this once nixpkgs' devenv has both.
pkgs:
let
  inherit (pkgs) lib devenv nixVersions;
  recipes = nixVersions.nixComponents_2_35;
  curlFix = pkgs.fetchpatch {
    name = "nix-2.35-curl-8.24-pause-fix.patch";
    url = "https://github.com/NixOS/nix/commit/cd7a5cd9659f1d41c291899f7040d1411f7878a7.patch";
    hash = "sha256-oOFbc+OO7EZMib4BZV1lyfPZjoDqxfWObm7A39mdY88=";
  };
  repaired = recipes // {
    # Skipped where the source already has the patch.
    overrideSource = src: recipes.overrideSource (pkgs.applyPatches {
      inherit (src) name;
      inherit src;
      postPatch = ''
        patch -p1 -R --dry-run --force < ${curlFix} > /dev/null || patch -p1 < ${curlFix}
      '';
    });
  };
in
if
  (devenv.version or null) == "2.4.0"
  && (devenv.override.__functionArgs or { }) ? nixVersions
  && nixVersions ? nixComponents_2_35
  && lib.versionAtLeast pkgs.curl.version "8.24"
then
  devenv.override {
    nixVersions = nixVersions // {
      nixComponents_git = repaired;
      nixComponents_2_35 = repaired;
    };
  }
else
  devenv
