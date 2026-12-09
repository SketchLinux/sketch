{
  description = "My Sketch Linux machines";

  inputs = {
    sketch.url = "github:SketchLinux/sketch/dev";
    # Your own inputs follow the nixpkgs of Sketch.
    nixpkgs.follows = "sketch/nixpkgs";
  };

  outputs =
    inputs@{ sketch, ... }:
    {
      # One system per directory in ./hosts, named after it.
      nixosConfigurations = sketch.lib.mkHosts ./hosts {
        specialArgs = { inherit inputs; };
      };
    };
}
