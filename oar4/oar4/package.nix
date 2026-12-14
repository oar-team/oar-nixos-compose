{
  lib,
  rustPlatform,
  pkg-config,
  protobuf,
  python3,
  sqlite,
  xauth,
  bash,
  gnused,
  gnugrep,
  coreutils,
  grpcNode ? false,
  debug ? false,
  withApi ? true,
}:

let
  pname = "oar4";
  version = "0.1.0";
  buildType = if debug then "debug" else "release";

  # The admission-rule engine embeds CPython through pyo3; the interpreter
  # itself is the only build input.  SQLAlchemy and the database driver are
  # provided at runtime through PYTHONPATH (see `nix/module.nix`).

  # Only build the crates that provide the packaged binaries.  oar-scheduler-bench
  # and oar-scheduler-redox are development-only crates and pull in Python.
  cargoPackages = [
    "oar-cli"
    "oar-server"
    "oar-client"
    "oar-node"
    "oar-tools"
    "oar-scheduler-meta"
  ] ++ lib.optionals withApi [ "oar-api" ];

  binaries = [
    "oarsub"
    "oarstat"
    "oarnodes"
    "oarnodesetting"
    "oardel"
    "oarproperty"
    "oarqueue"
    "oarconnect"
    "oarhold"
    "oarnotify"
    "oarresume"
    "oarwalltime"
    "oaraccounting"
    "oarremoveresource"
    "oarproxycleaner"
    "oar2trace"
    "oar-automaton"
    "oar-job-runner"
    "oar-node-change-state"
    "oar-node-state-checker"
    "oar-checker"
    "oar-energy-saver"
    "oar-clientd"
    "oar"
    "oar-node"
    "oar-scheduler-meta"
  ] ++ lib.optionals withApi [ "oar-api" ];
in
rustPlatform.buildRustPackage {
  inherit pname version;
  inherit buildType;

  # Keep the source hash stable when only the NixOS module, test or
  # documentation changes.  The Rust build never needs those directories.
  src = lib.cleanSourceWith {
    src = /home/auguste/dev/oar4;
    filter =
      path: type:
      let
        name = baseNameOf path;
        # Exclude the OAR3 reference submodule but keep the packaged rules in
        # `admission_rules/oar3/`.
        root_oar3 = path == (toString ./.. + "/oar3");
      in
      !root_oar3
      && !(builtins.elem name [
        "nix"
        "docs"
        "target"
        ".git"
        "flake.nix"
        "flake.lock"
        "result"
      ])
      && lib.cleanSourceFilter path type;
  };

  cargoLock.lockFile = /home/auguste/dev/oar4/Cargo.lock;

  nativeBuildInputs = [
    pkg-config
    protobuf
  ];
  buildInputs = [
    sqlite
    xauth
  ] ++ [
    python3
  ];

  # oar-tools freezes the installation paths at build time, exactly like the
  # generated OAR3 wrappers.  `placeholder` is expanded when the package is
  # built, so the setuid wrapper installed by the NixOS module points at the
  # final store paths.
  env = {
    PROTOC = "${protobuf}/bin/protoc";
    PROTOC_INCLUDE = "${protobuf}/include";
    OARDO_OARDIR = "${placeholder "out"}/lib/oar";
    OARDO_OARCONFDIR = "/etc/oar";
    OARDO_XAUTHCMDPATH = "${xauth}/bin/xauth";
    OARDO_OARUSER = "oar";
    OARDO_ROOTUSER = "root";
    OARDO_OARDOPATH = lib.concatStringsSep ":" [
      "${placeholder "out"}/bin"
      "${placeholder "out"}/lib/oar/oardodo"
      "/run/wrappers/bin"
      "/run/current-system/sw/bin"
    ];
    OARDO_CMD_WRAPPER = "${placeholder "out"}/bin/oarsub";
    PYO3_PYTHON = "${python3}/bin/python3";
  };

  cargoBuildFlags =
    lib.concatMap (package: [
      "--package"
      package
    ]) cargoPackages
    ++ lib.optionals grpcNode [
      "--features"
      "oar-server/grpc-node"
    ];

  doCheck = false;

  # Debug builds must keep their DWARF data so that gdb can resolve types and
  # source lines.  The default fixup phase would strip it.
  dontStrip = debug;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin" "$out/lib/oar/oardodo" "$out/share/oar/sql"

    # rustPlatform builds with an explicit --target, so the artifacts live in
    # target/<triple>/${buildType}.  Keep a fallback for builders without a
    # target.
    binaryDir=""
    for candidate in target/*/${buildType} target/${buildType}; do
      if [ -x "$candidate/oarsub" ]; then
        binaryDir="$candidate"
        break
      fi
    done
    if [ -z "$binaryDir" ]; then
      echo "OAR4 ${buildType} binaries not found under target/" >&2
      exit 1
    fi

    for binary in ${lib.concatStringsSep " " binaries}; do
      install -Dm755 "$binaryDir/$binary" "$out/bin/$binary"
    done

    # The setuid wrapper is installed separately from the ordinary command so
    # that the NixOS module can wrap it with security.wrappers.  It executes the
    # ordinary oarsub binary from $out/bin.
    install -Dm755 "$binaryDir/oardo" "$out/lib/oar/oarsub"

    # oardodo is OAR's small sudo replacement used by oar-node and the job
    # runner.  It must be started through security.wrappers to obtain root.
    install -Dm755 "$binaryDir/oardodo" "$out/lib/oar/oardodo/oardodo"

    # The module can initialise a fresh SQLite database and the PostgreSQL
    # schema is shipped for administrators who provision the database themselves.
    install -Dm644 crates/oar-db/src/sql/up-sqlite.sql "$out/share/oar/sql/up-sqlite.sql"
    install -Dm644 crates/oar-db/src/sql/up-postgres.sql "$out/share/oar/sql/up-postgres.sql"
    install -Dm644 crates/oar-db/src/sql/default-admission-rules-sqlite.sql "$out/share/oar/sql/default-admission-rules-sqlite.sql"
    install -Dm644 crates/oar-db/src/sql/default-admission-rules-postgres.sql "$out/share/oar/sql/default-admission-rules-postgres.sql"

    # OAR3 default admission rules (Python), loaded by
    # ADMISSION_RULES_PATH=/etc/oar/admission_rules.d by default in the module.
    # Legacy ssh/oarexec execution path (interactive jobs and non-gRPC nodes).
    install -Dm755 tools/oarexec "$out/share/oar/oarexec"
    install -Dm644 tools/Tools.pm "$out/share/oar/Tools.pm"

    # OAR3 cgroup v2/systemd workflow.  The scripts keep their historical
    # `%%NAME%%` placeholders, which are expanded here against the store paths
    # of this package.  Runtime values such as OAR_RUNTIME_DIRECTORY are read
    # from /etc/oar/oar.conf, so a substituted default does not override the
    # NixOS module configuration.
    install -Dm755 tools/job_resource_manager_systemd_nixos.pl \
      "$out/lib/oar/job_resource_manager_systemd_nixos.pl"
    # The manager may be started by oar-node as the oar user through oardodo;
    # make the setuid oardodo wrapper visible to the manager and its helpers.
    sed -i '/^use strict;$/a $ENV{PATH} = "/run/wrappers/bin:" . ($ENV{PATH} // "");' \
      "$out/lib/oar/job_resource_manager_systemd_nixos.pl"
    sed \
      -e "s|%%OARHOMEDIR%%|/var/lib/oar|g" \
      -e "s|%%XAUTHCMDPATH%%|${xauth}/bin/xauth|g" \
      tools/oarsh/oarsh.in > "$out/lib/oar/oarsh"
    chmod 755 "$out/lib/oar/oarsh"
    sed \
      -e "s|%%OARDIR%%|$out/lib/oar|g" \
      -e "s|%%OARCONFDIR%%|/etc/oar|g" \
      -e "s|%%XAUTHCMDPATH%%|${xauth}/bin/xauth|g" \
      tools/oarsh/oarsh_shell.in > "$out/lib/oar/oarsh_shell"
    chmod 755 "$out/lib/oar/oarsh_shell"
    sed -i "1s|^#!/bin/bash$|#!${bash}/bin/bash|" "$out/lib/oar/oarsh" "$out/lib/oar/oarsh_shell"
    sed -i "s|^DEFAULT_SHELL=/bin/bash$|DEFAULT_SHELL=${bash}/bin/bash|" "$out/lib/oar/oarsh_shell"
    # oardodo must be the setuid wrapper on NixOS; oarsh_shell runs as the oar
    # user but needs root for cgroup/terminal management.
    sed -i 's|export PATH=[$]OARDIR/oardodo:[$]PATH|export PATH=/run/current-system/sw/bin:/run/wrappers/bin:[$]OARDIR/oardodo:[$]PATH|' "$out/lib/oar/oarsh_shell"
    sed -i 's|[$]OARDIR/oardodo/oardodo|/run/wrappers/bin/oardodo|g' "$out/lib/oar/oarsh_shell"
    sed -i "s|sed -ne|${gnused}/bin/sed -ne|g; s|grep -q|${gnugrep}/bin/grep -q|g; s|id -u|${coreutils}/bin/id -u|g" "$out/lib/oar/oarsh_shell"
    patchShebangs "$out/lib/oar"

    mkdir -p "$out/share/oar/admission_rules.d"
    for rule in admission_rules/oar3/*.py; do
      install -Dm644 "$rule" "$out/share/oar/admission_rules.d/$(basename "$rule")"
    done

    ${lib.optionalString debug ''
      # Debug information records the build-time sources under /build/source.
      # Ship them so that gdb can display source with
      # `set substitute-path /build/source $out/share/oar/src`.
      mkdir -p "$out/share/oar/src"
      cp -a crates "$out/share/oar/src/crates"
    ''}

    runHook postInstall
  '';

  meta = {
    description =
      "OAR4 batch scheduler (server, command-line tools"
      + (if withApi then " and REST API" else " without the REST API")
      + (if debug then ", debug build with sources for gdb" else "")
      + ")";
    homepage = "https://oar.imag.fr/";
    license = lib.licenses.gpl3Only;
    mainProgram = "oarsub";
    platforms = lib.platforms.linux;
  };
}
