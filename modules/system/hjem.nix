{ constants, inputs, pkgs, ... }:
{
  imports = [ inputs.hjem.nixosModules.default ];

  # Read Cargo.lock from the pinned source so read-only flake checks can evaluate it.
  hjem.cli.package = pkgs.callPackage (inputs.hjem.outPath + "/cli/package.nix") {
    rustPlatform = pkgs.rustPlatform // {
      buildRustPackage =
        package:
        pkgs.rustPlatform.buildRustPackage (
          finalAttrs:
          (package finalAttrs)
          // {
            cargoLock.lockFile = inputs.hjem.outPath + "/cli/Cargo.lock";
          }
        );
    };
  };

  hjem.users.${constants.username} = { };
}
