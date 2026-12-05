{ lib, ... }:
{
  flake.modules.nixos.time = {
    imports = [
      (
        { config, ... }:
        {
          systemd.tmpfiles.rules = lib.mkAfter [
            "z ${config.services.chrony.directory}/chrony.keys 0640 root chrony - -"
          ];
        }
      )
    ];

    config = {
      time.timeZone = lib.mkDefault "America/Chicago";
      services.timesyncd.enable = false;
      services.chrony.enable = true;
    };
  };
}
