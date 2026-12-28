# nixpkgs' devenv, repaired for 2.4.0 (#67). It carries its own Nix 2.35, with two faults:
#   - nixpkgs 08188e72 builds it with the recipes of Nix's development version,
#     and it does not compile (fixed by NixOS/nixpkgs#607650);
#   - with curl 8.24 it hangs on its first download, because it lacks the patch
#     nixpkgs gives its own Nix 2.35 (NixOS/nix#17014).
# Any other devenv, a user's own wrapper included, comes back as it is.
# Drop this once nixpkgs' devenv has both.
pkgs:
let
  inherit (pkgs) lib devenv;
  curlFix = pkgs.fetchpatch {
    name = "nix-2.35-curl-8.24-pause-fix.patch";
    url = "https://github.com/NixOS/nix/commit/cd7a5cd9659f1d41c291899f7040d1411f7878a7.patch";
    hash = "sha256-oOFbc+OO7EZMib4BZV1lyfPZjoDqxfWObm7A39mdY88=";
  };
  needsCurlFix = src:
    lib.versionAtLeast pkgs.curl.version "8.24"
    && !lib.any (p: lib.hasInfix "curl-8.24" (p.name or "")) (src.patches or [ ]);
  # `args` are the package's own, so recipes a user chose in an overlay stay.
  repair = args:
    let
      recipes = args.nixVersions.nixComponents_2_35;
      repaired = recipes // {
        overrideSource = src: recipes.overrideSource (
          if needsCurlFix src then
            pkgs.applyPatches {
              inherit (src) name;
              inherit src;
              # Skipped where the source has the patch under another name.
              postPatch = ''
                patch -p1 -R --dry-run --force < ${curlFix} > /dev/null || patch -p1 < ${curlFix}
              '';
            }
          else
            src
        );
      };
    in
    lib.optionalAttrs (args.nixVersions ? nixComponents_2_35) {
      nixVersions = args.nixVersions // {
        nixComponents_git = repaired;
        nixComponents_2_35 = repaired;
      };
    };
in
if (devenv.version or null) == "2.4.0" && (devenv.override.__functionArgs or { }) ? nixVersions then
  devenv.override repair
else
  devenv
