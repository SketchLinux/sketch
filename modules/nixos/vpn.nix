# VPN: WireGuard, with an optional kill switch (sketch.vpn.killSwitch).
#
# The kill switch is an nftables table that drops the packets that the
# machine sends, or forwards for containers and VMs, unless they go:
#   * through a WireGuard interface,
#   * to the endpoint of a WireGuard peer (the encrypted tunnel itself),
#   * to the local networks: loopback, 10.0.0.0/8, 172.16.0.0/12,
#     192.168.0.0/16, 169.254.0.0/16, fc00::/7, fe80::/10, and link-local
#     multicast,
#   * to a DHCP server, or as IPv6 neighbor discovery,
#   * as a reply to a connection that another machine opened.
# So the machine stays reachable on the local network and the network can
# always be repaired, also when the tunnel is down.
#
# The WireGuard interfaces and the endpoints of their peers change at run
# time. sketch-vpn-kill-switch.service writes them into two sets of the table:
# when the firewall loads, and on each NetworkManager event.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  table = "sketch-vpn-kill-switch";

  # Fill the sets of the table from the WireGuard interfaces that exist now.
  refresh = pkgs.writeShellApplication {
    name = "sketch-vpn-kill-switch-refresh";
    runtimeInputs = [
      pkgs.wireguard-tools
      pkgs.nftables
    ];
    text = ''
      {
        echo "flush set inet ${table} wg_interfaces"
        echo "flush set inet ${table} wg_endpoints4"
        echo "flush set inet ${table} wg_endpoints6"
        for interface in $(wg show interfaces); do
          echo "add element inet ${table} wg_interfaces { \"$interface\" }"
        done
        # Lines of "<interface> <public key> <address>:<port>", or "(none)".
        wg show all endpoints | while read -r _ _ endpoint; do
          case "$endpoint" in
            \[*\]:*)
              address=''${endpoint%]:*}
              echo "add element inet ${table} wg_endpoints6 { ''${address#[} . ''${endpoint##*:} }"
              ;;
            *.*:*)
              echo "add element inet ${table} wg_endpoints4 { ''${endpoint%:*} . ''${endpoint##*:} }"
              ;;
          esac
        done
      } | nft -f -
    '';
  };
in
{
  options.sketch.vpn.killSwitch = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Block the traffic that leaves the machine outside of WireGuard, so that
      nothing goes to the internet when the tunnel is down.

      These packets are not blocked, so that the machine stays reachable and
      the network can always be repaired: packets through a WireGuard
      interface; to the endpoints of the WireGuard peers; to loopback and the
      local networks (10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16,
      169.254.0.0/16, fc00::/7, fe80::/10, link-local multicast); DHCP and
      IPv6 neighbor discovery; and replies to connections that other machines
      opened. The same rules apply to the traffic of containers and VMs.

      The endpoints are read from the WireGuard interfaces when the firewall
      loads and on each NetworkManager event. To connect to an endpoint given
      by a host name, the DNS server must be on the local network.
    '';
  };

  config = lib.mkIf config.sketch.vpn.killSwitch {
    environment.systemPackages = [ pkgs.wireguard-tools ];

    networking.nftables.tables.${table} = {
      family = "inet";
      content = ''
        set wg_interfaces {
          type ifname
        }
        set wg_endpoints4 {
          type ipv4_addr . inet_service
        }
        set wg_endpoints6 {
          type ipv6_addr . inet_service
        }

        chain allowed {
          oifname "lo" accept
          oifname @wg_interfaces accept
          ct direction reply accept

          ip daddr . udp dport @wg_endpoints4 accept
          ip6 daddr . udp dport @wg_endpoints6 accept

          ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/24 } accept
          ip6 daddr { fc00::/7, fe80::/10, ff02::/16 } accept

          udp sport 68 udp dport 67 accept
          icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
        }

        chain output {
          type filter hook output priority filter; policy drop;
          jump allowed
        }

        chain forward {
          type filter hook forward priority filter; policy drop;
          jump allowed
        }
      '';
    };

    # The sets are empty after each load of the firewall: fill them again.
    systemd.services.sketch-vpn-kill-switch = {
      description = "WireGuard interfaces and endpoints for the VPN kill switch";
      wantedBy = [ "nftables.service" ];
      after = [ "nftables.service" ];
      partOf = [ "nftables.service" ];
      unitConfig.ReloadPropagatedFrom = [ "nftables.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe refresh;
        ExecReload = lib.getExe refresh;
      };
    };

    networking.networkmanager.dispatcherScripts = [
      {
        type = "basic";
        source = lib.getExe refresh;
      }
    ];
  };
}
