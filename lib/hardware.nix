# The hardware rules of hardware/*.toml, applied to a nixos-facter report.
# The format of the rules is in hardware/README.md. Available as
# sketch.lib.hardware.
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;

  deviceKeys = [
    "class"
    "vendor"
    "device"
    "device_ranges"
    "compatible"
  ];
  machineKeys = [
    "system_vendor"
    "product_name"
    "product_name_prefix"
    "board_name"
    "chassis_type"
    "has_device"
  ];

  # A rule with its defaults, checked. `key` is unique across the tables.
  rule =
    table: matchKeys: r:
    let
      full = {
        required = false;
        integrated = false;
        group = r.id;
        settings = { };
        packages = [ ];
        graphics_packages = [ ];
        firmware = [ ];
        nvidia_package = null;
        nixos_hardware = null;
        quirks = [ ];
      }
      // r
      // {
        key = "${table}/${r.id}";
      };
      unknown = lib.subtractLists matchKeys (lib.attrNames full.match);
    in
    assert lib.assertMsg (full.match != { }) "hardware/${table}.toml: ${r.id} has an empty match";
    assert lib.assertMsg (
      unknown == [ ]
    ) "hardware/${table}.toml: ${r.id} has unknown match keys: ${toString unknown}";
    assert lib.assertMsg (
      full.nixos_hardware == null || full.free
    ) "hardware/${table}.toml: ${r.id} imports a nixos-hardware module, so it must be free";
    assert lib.assertMsg (lib.all (
      q: q ? reason && q ? settings
    ) full.quirks) "hardware/${table}.toml: each quirk of ${r.id} needs a reason and settings";
    full;

  load =
    table: matchKeys:
    let
      rules = map (rule table matchKeys) (builtins.fromTOML (builtins.readFile ../hardware/${table}.toml))
      .rule;
      ids = map (r: r.id) rules;
    in
    assert lib.assertMsg (lib.allUnique ids) "hardware/${table}.toml: an id is used twice";
    rules;

  tables = {
    graphics = load "graphics" deviceKeys;
    accelerators = load "accelerators" deviceKeys;
    platforms = load "platforms" machineKeys;
  };

  # The value of an ID of the report ({ hex, name, value }), or null.
  idValue = id: if builtins.isAttrs id then id.value or null else null;

  hex2 = n: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString n));

  # Every device of the report once (a device is in the list of each of its
  # classes).
  devices =
    report:
    lib.attrValues (
      lib.listToAttrs (
        map (d: lib.nameValuePair (toString d.index) d) (
          lib.filter (d: builtins.isAttrs d && d ? index) (
            lib.concatLists (lib.filter builtins.isList (lib.attrValues (report.hardware or { })))
          )
        )
      )
    );

  deviceId = d: d.sysfs_bus_id or d.sysfs_id or "index ${toString d.index}";

  # The PCI class and subclass, as 4 hexadecimal digits.
  classOf =
    d:
    let
      base = idValue (d.base_class or null);
      sub = idValue (d.sub_class or null);
    in
    if base == null then "" else hex2 base + (if sub == null then "" else hex2 sub);

  # The devicetree compatible strings of an alias "of:N<name>T<type>C<compatible>C<compatible>...".
  compatibles =
    d:
    let
      alias = d.module_alias or "";
      afterType = lib.concatStringsSep "T" (lib.drop 1 (lib.splitString "T" alias));
    in
    if lib.hasPrefix "of:" alias then lib.drop 1 (lib.splitString "C" afterType) else [ ];

  matchesDevice =
    m: d:
    let
      vendor = idValue (d.vendor or null);
      device = idValue (d.device or null);
    in
    (m ? class -> lib.any (p: lib.hasPrefix (lib.toLower p) (classOf d)) m.class)
    && (m ? vendor -> vendor == m.vendor)
    && (m ? device -> lib.elem device m.device)
    && (
      m ? device_ranges
      ->
        device != null && lib.any (r: device >= lib.elemAt r 0 && device <= lib.elemAt r 1) m.device_ranges
    )
    && (m ? compatible -> lib.any (c: lib.elem c (compatibles d)) m.compatible);

  matchesMachine =
    report: m:
    let
      smbios = report.smbios or { };
      vendor = smbios.system.manufacturer or null;
      product = smbios.system.product or null;
      board = smbios.board.product or null;
      chassis = map (c: idValue (c.chassis_type or null)) (smbios.chassis or [ ]);
    in
    (m ? system_vendor -> lib.elem vendor m.system_vendor)
    && (m ? product_name -> lib.elem product m.product_name)
    && (
      m ? product_name_prefix
      -> product != null && lib.any (p: lib.hasPrefix p product) m.product_name_prefix
    )
    && (m ? board_name -> lib.elem board m.board_name)
    && (m ? chassis_type -> lib.any (c: lib.elem c m.chassis_type) chassis)
    && (m ? has_device -> lib.any (matchesDevice m.has_device) (devices report));

  # The rule with the highest priority; the first in the table for a tie.
  best =
    rules: if rules == [ ] then null else lib.head (lib.sort (a: b: a.priority > b.priority) rules);

  # Among the matching rules: the one that applies, and the non-free ones
  # that would apply with sketch.drivers.nonfree.
  choose =
    nonfree: matches:
    let
      allowed = r: r.free || r.required || nonfree;
      rule = best (lib.filter allowed matches);
    in
    {
      inherit rule;
      nonfreeAvailable = lib.filter (
        r: !allowed r && (rule == null || r.priority > rule.priority)
      ) matches;
    };

  forDevices =
    report: nonfree: table:
    lib.concatMap (
      d:
      let
        matches = lib.filter (r: matchesDevice r.match d) table;
      in
      lib.optional (matches != [ ]) (
        {
          device = d;
          id = deviceId d;
        }
        // choose nonfree matches
      )
    ) (devices report);

  forMachine =
    report: nonfree:
    lib.mapAttrsToList (group: matches: { inherit group; } // choose nonfree matches) (
      lib.groupBy (r: r.group) (lib.filter (r: matchesMachine report r.match) tables.platforms)
    );
in
rec {
  inherit tables;

  # The rules for a report. graphics and accelerators: one entry per device
  # that a rule matches; platforms: one entry per group. Each entry has the
  # rule that applies (`rule`, or null) and the non-free rules that would
  # apply with `nonfree` (`nonfreeAvailable`).
  select =
    {
      report,
      nonfree ? false,
    }:
    rec {
      graphics = forDevices report nonfree tables.graphics;
      accelerators = forDevices report nonfree tables.accelerators;
      platforms = forMachine report nonfree;
      rules = lib.unique (
        lib.filter (r: r != null) (map (e: e.rule) (graphics ++ accelerators ++ platforms))
      );
    };

  # The nixos-hardware modules of the platform rules for a report file. They
  # must be in `imports`, which NixOS reads before the configuration, so they
  # come from the file and not from hardware.facter.report.
  platformModules =
    reportPath:
    map (r: inputs.nixos-hardware.nixosModules.${r.nixos_hardware}) (
      lib.filter (r: r.nixos_hardware != null)
        (select { report = builtins.fromJSON (builtins.readFile reportPath); }).rules
    );

  # "0000:01:00.0" -> "PCI:1@0:0:0", the form of hardware.nvidia.prime.
  busId =
    sysfsBusId:
    let
      parts = lib.splitString ":" sysfsBusId;
      slot = lib.splitString "." (lib.elemAt parts 2);
      dec = s: toString (lib.fromHexString s);
    in
    "PCI:${dec (lib.elemAt parts 1)}@${dec (lib.elemAt parts 0)}:${dec (lib.elemAt slot 0)}:${dec (lib.elemAt slot 1)}";
}
