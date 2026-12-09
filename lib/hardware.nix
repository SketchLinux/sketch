# The hardware rules of hardware/*.toml, applied to a nixos-facter report.
# The format of the rules is in hardware/README.md; the installer reads the
# same tables and chooses rules in the same way. Available as
# sketch.lib.hardware.
{ inputs }:
let
  inherit (inputs.nixpkgs) lib;

  # The keys of the shared format, and (last) the keys that only this module
  # reads.
  deviceRuleKeys = [
    "id"
    "free"
    "priority"
    "required"
    "sets"
    "package"
    "match"
    "settings"
    "packages"
    "graphics_packages"
    "nvidia_package"
    "integrated"
  ];
  deviceMatchKeys = [
    "vendor"
    "devices"
    "device_min"
    "device_max"
    "class"
    "compatible"
  ];
  platformRuleKeys = [
    "id"
    "sets"
    "match"
    "reason"
    "nixos_hardware"
    "settings"
    "packages"
  ];
  platformMatchKeys = [
    "vendor"
    "product"
    "chassis"
    "pci"
    "pci_class"
  ];

  # A rule with its defaults, checked. `key` is unique across the tables.
  rule =
    table: ruleKeys: matchKeys: r:
    let
      where = "hardware/${table}.toml: rule ${r.id or "without id"}";
      unknown = lib.subtractLists ruleKeys (lib.attrNames r);
      unknownMatch = lib.subtractLists matchKeys (lib.attrNames (r.match or { }));
      full = {
        free = true;
        priority = 0;
        required = false;
        integrated = false;
        settings = { };
        packages = [ ];
        graphics_packages = [ ];
        nvidia_package = null;
        nixos_hardware = null;
      }
      // r
      // {
        key = "${table}/${r.id}";
      };
    in
    assert lib.assertMsg (r ? id && r ? sets && r ? match) "${where}: id, sets and match are required";
    assert lib.assertMsg (unknown == [ ]) "${where}: unknown keys: ${toString unknown}";
    assert lib.assertMsg (unknownMatch == [ ]) "${where}: unknown match keys: ${toString unknownMatch}";
    assert lib.assertMsg (full.free || r ? package) "${where}: a non-free rule needs a package";
    full;

  load =
    table: ruleKeys: matchKeys:
    let
      rules =
        map (rule table ruleKeys matchKeys)
          (builtins.fromTOML (builtins.readFile ../hardware/${table}.toml)).rule;
    in
    assert lib.assertMsg (lib.allUnique (
      map (r: r.id) rules
    )) "hardware/${table}.toml: an id is used twice";
    rules;

  tables = {
    graphics = load "graphics" deviceRuleKeys deviceMatchKeys;
    accelerators = load "accelerators" deviceRuleKeys deviceMatchKeys;
    platforms = load "platforms" platformRuleKeys platformMatchKeys;
  };

  # A glob, where `*` matches any run of characters, as a regular expression.
  globRegex =
    glob:
    lib.concatMapStrings (
      c:
      if c == "*" then
        ".*"
      else if lib.elem c (lib.stringToCharacters "\\.[](){}+?^$|") then
        "\\${c}"
      else
        c
    ) (lib.stringToCharacters glob);
  globMatches = glob: s: s != null && builtins.match (globRegex glob) s != null;

  # The value of an ID of the report ({ hex, name, value }), or null.
  idValue = id: if builtins.isAttrs id then id.value or null else null;
  hex = width: n: lib.fixedWidthString width "0" (lib.toLower (lib.toHexString n));

  # Every device of the report once (a device is in the list of each of its
  # classes).
  allDevices =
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

  # The PCI class, subclass and programming interface, as up to 6
  # hexadecimal digits ("0c0340" for a USB4 host). hwinfo numbers its own
  # classes of devices that are not PCI devices (monitors, keyboards,
  # network interfaces) from 0x100 on; those have no PCI class: "".
  classOf =
    d:
    let
      byte = id: idValue (d.${id} or null) != null && idValue d.${id} >= 0 && idValue d.${id} <= 255;
      digits = id: hex 2 (idValue d.${id});
    in
    if !byte "base_class" then
      ""
    else if !byte "sub_class" then
      digits "base_class"
    else
      digits "base_class"
      + digits "sub_class"
      + lib.optionalString (byte "pci_interface") (digits "pci_interface");

  # The devicetree compatible strings of a device: its `compatible`, or the
  # part of its module alias "of:N<name>T<type>C<compatible>C<compatible>...".
  compatibles =
    d:
    let
      alias = d.module_alias or "";
      afterType = lib.concatStringsSep "T" (lib.drop 1 (lib.splitString "T" alias));
    in
    if d ? compatible then
      lib.toList d.compatible
    else if lib.hasPrefix "of:" alias then
      lib.drop 1 (lib.splitString "C" afterType)
    else
      [ ];

  # The devices that a table applies to.
  graphicsDevice = d: lib.hasPrefix "03" (classOf d) || compatibles d != [ ];
  acceleratorDevice =
    d: lib.hasPrefix "11" (classOf d) || lib.hasPrefix "12" (classOf d) || compatibles d != [ ];

  matchesDevice =
    m: d:
    let
      vendor = idValue (d.vendor or null);
      device = idValue (d.device or null);
    in
    lib.any (k: m ? ${k}) [
      "vendor"
      "devices"
      "class"
      "compatible"
    ]
    && (m ? vendor -> vendor != null && hex 4 vendor == lib.toLower m.vendor)
    && (m ? devices -> device != null && lib.elem (hex 4 device) (map lib.toLower m.devices))
    && (m ? device_min -> device != null && device >= lib.fromHexString m.device_min)
    && (m ? device_max -> device != null && device <= lib.fromHexString m.device_max)
    && (m ? class -> lib.any (p: lib.hasPrefix (lib.toLower p) (classOf d)) m.class)
    && (m ? compatible -> lib.any (g: lib.any (globMatches g) (compatibles d)) m.compatible);

  # The SMBIOS chassis types, by number, as the SMBIOS specification names
  # them in lower case. hwinfo names only types up to 25, so the report has no
  # name for a tablet (30), a convertible (31) or a detachable (32).
  chassisNames = [
    null
    "other"
    "unknown"
    "desktop"
    "low profile desktop"
    "pizza box"
    "mini tower"
    "tower"
    "portable"
    "laptop"
    "notebook"
    "hand held"
    "docking station"
    "all in one"
    "sub notebook"
    "space-saving"
    "lunch box"
    "main server chassis"
    "expansion chassis"
    "subchassis"
    "bus expansion chassis"
    "peripheral chassis"
    "raid chassis"
    "rack mount chassis"
    "sealed-case pc"
    "multi-system chassis"
    "compact pci"
    "advancedtca"
    "blade"
    "blade enclosure"
    "tablet"
    "convertible"
    "detachable"
    "iot gateway"
    "embedded pc"
    "mini pc"
    "stick pc"
  ];
  chassisName =
    c:
    let
      n = idValue (c.chassis_type or null);
    in
    if n != null && n < lib.length chassisNames then lib.elemAt chassisNames n else null;

  matchesMachine =
    report: m:
    let
      smbios = report.smbios or { };
      chassis = map chassisName (lib.toList (smbios.chassis or [ ]));
      pciIds = map (d: "${hex 4 (idValue d.vendor)}:${hex 4 (idValue d.device)}") (
        lib.filter (d: idValue (d.vendor or null) != null && idValue (d.device or null) != null) (
          allDevices report
        )
      );
    in
    m != { }
    && (m ? vendor -> globMatches m.vendor (smbios.system.manufacturer or null))
    && (m ? product -> globMatches m.product (smbios.system.product or null))
    && (m ? chassis -> lib.any (c: lib.elem c m.chassis) chassis)
    && (m ? pci -> lib.any (id: lib.elem (lib.toLower id) pciIds) m.pci)
    && (
      m ? pci_class
      -> lib.any (d: lib.any (p: lib.hasPrefix (lib.toLower p) (classOf d)) m.pci_class) (
        allDevices report
      )
    );

  # The rule for a device, as the installer chooses it: a required rule of
  # the highest priority applies always; with `nonfree` the highest non-free
  # rule; otherwise the highest free rule. `nonfreeAvailable` is the non-free
  # rule that `nonfree` would add.
  choose =
    nonfree: matches:
    let
      sorted = lib.sort (a: b: a.priority > b.priority) matches;
      firstFree = lib.findFirst (r: r.free) null sorted;
      firstNonfree = lib.findFirst (r: !r.free) null sorted;
      rule =
        if (lib.head sorted).required then
          lib.head sorted
        else if nonfree && firstNonfree != null then
          firstNonfree
        else
          firstFree;
    in
    {
      inherit rule;
      nonfreeAvailable = lib.optional (firstNonfree != null && rule != firstNonfree) firstNonfree;
    };

  forDevices =
    report: nonfree: applies: table:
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
    ) (lib.filter applies (allDevices report));
in
rec {
  inherit tables;

  # The rules for a report. graphics and accelerators: one entry per device
  # that a rule matches, with the rule that applies (`rule`, or null) and the
  # non-free rule that `nonfree` would add (`nonfreeAvailable`). platforms:
  # the platform rules that match.
  select =
    {
      report,
      nonfree ? false,
    }:
    rec {
      graphics = forDevices report nonfree graphicsDevice tables.graphics;
      accelerators = forDevices report nonfree acceleratorDevice tables.accelerators;
      platforms = lib.filter (r: matchesMachine report r.match) tables.platforms;
      rules = lib.unique (
        lib.filter (r: r != null) (map (e: e.rule) (graphics ++ accelerators)) ++ platforms
      );
    };

  # The nixos-hardware modules of the platform rules for a report file. They
  # must be in `imports`, which NixOS reads before the configuration, so they
  # come from the file and not from hardware.facter.report.
  platformModules =
    reportPath:
    map (r: inputs.nixos-hardware.nixosModules.${r.nixos_hardware}) (
      lib.filter (r: r.nixos_hardware != null)
        (select { report = builtins.fromJSON (builtins.readFile reportPath); }).platforms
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
