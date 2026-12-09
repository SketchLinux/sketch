# SSH server: public keys only, no root login, post-quantum key exchange.
#
#   * sshd listens on sketch.ssh.port (5678); port 22 belongs to the
#     honeypot (honeypot.nix) while that is on.
#   * Host keys live in /persist/etc/ssh, so they survive the rollback of the
#     root. The first is ML-DSA-44 + Ed25519, which stays secure while either
#     algorithm does. The Ed25519 key is for clients that do not know the
#     hybrid yet.
#   * Login keys come from sketch.users.<name>.keys. Use ML-DSA-44 + Ed25519
#     keys: ssh-keygen -t mldsa44-ed25519.
{ config, lib, ... }:
let
  # Post-quantum key exchange: Streamlined NTRU Prime (under its two names),
  # then the two ML-KEM methods.
  postQuantumKex = [
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
    "mlkem768x25519-sha256"
    "mlkem768nistp256-sha256"
  ];

  # Classical key exchange above 256 bits, for clients without any of the
  # post-quantum methods. A quantum computer can break these. The 256-bit
  # curves and the 2048-bit group are not offered.
  classicalKex = [
    "ecdh-sha2-nistp521"
    "ecdh-sha2-nistp384"
    "diffie-hellman-group18-sha512"
    "diffie-hellman-group16-sha512"
  ];
in
{
  options.sketch.ssh.port = lib.mkOption {
    type = lib.types.port;
    default = 5678;
    description = "Port of the real SSH server. Port 22 is the honeypot's while sketch.honeypot.enable is on.";
  };

  config = {
    assertions = [
      {
        assertion = !(config.sketch.honeypot.enable && config.sketch.ssh.port == 22);
        message = "sketch.ssh.port: port 22 is the honeypot's. Choose another port or turn off sketch.honeypot.enable.";
      }
    ];

    services.openssh = {
      enable = true;
      ports = [ config.sketch.ssh.port ];
      openFirewall = true;

      settings = {
        KexAlgorithms = postQuantumKex ++ classicalKex;
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        AuthenticationMethods = "publickey";
        PermitRootLogin = "no";
      };

      hostKeys = [
        {
          path = "/persist/etc/ssh/ssh_host_mldsa44_ed25519_key";
          type = "mldsa44-ed25519";
        }
        {
          path = "/persist/etc/ssh/ssh_host_ed25519_key";
          type = "ed25519";
        }
      ];
    };

    # The client takes the first method of its own list that the server has.
    # "^" puts the post-quantum methods first and keeps the others for other
    # servers.
    programs.ssh.extraConfig = "KexAlgorithms ^${lib.concatStringsSep "," postQuantumKex}";
  };
}
