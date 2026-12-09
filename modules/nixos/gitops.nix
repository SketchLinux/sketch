# comin: the machine pulls its configuration repository and switches to the
# new commit of its own nixosConfigurations.<hostName>. Turn it on with
#   services.comin = {
#     enable = true;
#     remotes = [ { name = "origin"; url = "https://..."; branches.main.name = "main"; } ];
#   };
# Its state persists across the rollback of the root.
{ config, lib, ... }:
{
  config = lib.mkIf config.services.comin.enable {
    environment.persistence."/persist".directories = [ "/var/lib/comin" ];
  };
}
