{
  lib,
  rustPlatform,
  pkg-config,
  protobuf,
  sqlite,
  xauth,
}:

let
  pname = "oar4";
  version = "0.1.0";

  # Only build the crates that provide the packaged binaries.  oar-scheduler-bench
  # and oar-scheduler-redox are development-only crates and pull in Python.
  cargoPackages = [
    "oar-cli"
    "oar-server"
    "oar-api"
    "oar-node"
    "oar-tools"
    "oar-scheduler-meta"
  ];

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
    "oar-api"
    "oar-node"
    "oar-scheduler-meta"
  ];
in
rustPlatform.buildRustPackage {
  inherit pname version;

  # Keep the source hash stable when only the NixOS module, test or
  # documentation changes.  The Rust build never needs those directories.
  src = lib.cleanSourceWith {
    src = ./..;
    filter =
      path: type:
      let
        name = baseNameOf path;
      in
      !(builtins.elem name [
        "nix"
        "docs"
        "oar3"
        "target"
        ".git"
        "flake.nix"
        "flake.lock"
        "result"
      ])
      && lib.cleanSourceFilter path type;
  };

  cargoLock.lockFile = ../Cargo.lock;

  nativeBuildInputs = [
    pkg-config
    protobuf
  ];
  buildInputs = [
    sqlite
    xauth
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
  };

  cargoBuildFlags = lib.concatMap (package: [
    "--package"
    package
  ]) cargoPackages;

  doCheck = false;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin" "$out/lib/oar/oardodo" "$out/share/oar/sql"

    # rustPlatform builds with an explicit --target, so the artifacts live in
    # target/<triple>/release.  Keep a fallback for builders without a target.
    binaryDir=""
    for candidate in target/*/release target/release; do
      if [ -x "$candidate/oarsub" ]; then
        binaryDir="$candidate"
        break
      fi
    done
    if [ -z "$binaryDir" ]; then
      echo "OAR4 release binaries not found under target/" >&2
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

    runHook postInstall
  '';

  meta = {
    description = "OAR4 batch scheduler (server, command-line tools and REST API)";
    homepage = "https://oar.imag.fr/";
    license = lib.licenses.gpl3Only;
    mainProgram = "oarsub";
    platforms = lib.platforms.linux;
  };
}
