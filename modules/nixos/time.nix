# Time zone. With sketch.timeZone = null (the default) automatic-timezoned
# sets the zone from the location that geoclue finds, and the system runs on
# UTC until the first fix. Set a zone for a machine that does not move, or
# whose location geoclue gets wrong (for example behind a VPN).
#
# systemd-timedated has only CAP_SYS_TIME, so /etc must be owned by root:
# keep /persist, /persist/etc and /persist/var owned by root:root, because
# impermanence copies their owners to /etc at boot.
{ config, lib, ... }:
{
  options.sketch.timeZone = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "Europe/Berlin";
    description = "A fixed time zone, or null to follow the location.";
  };

  config = lib.mkMerge [
    (lib.mkIf (config.sketch.timeZone == null) { services.automatic-timezoned.enable = true; })
    (lib.mkIf (config.sketch.timeZone != null) { time.timeZone = config.sketch.timeZone; })
  ];
}
