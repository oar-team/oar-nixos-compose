{
  pkgs,
  lib,
  modulesPath,
  oar4,
  ...
}:
let
  inherit (import "${toString modulesPath}/tests/ssh-keys.nix" pkgs)
    snakeOilPrivateKey
    snakeOilPublicKey
    ;

  # add_resources =
  #   pkgs.writers.writePython3Bin "add_resources"
  #     {
  #       libraries = [ pkgs.oar ];
  #     }
  #     ''
  #       from oar.lib.tools import get_date
  #       from oar.lib.resource_handling import resources_creation
  #       from oar.lib.globals import init_and_get_session
  #       import sys
  #       import time
  #       r = True
  #       n_try = 1000

  #       session = None
  #       while n_try > 0 and r:
  #           n_try = n_try - 1
  #           try:
  #               session = init_and_get_session()
  #               print(get_date(session))  # date took from db (test connection)
  #               r = False
  #           except Exception:
  #               print("DB is not ready")
  #               time.sleep(0.25)

  #       if session:
  #           # node_name: str, nb_nodes: int, nb_core: int = 1, vfactor: int = 1
  #           resources_creation(session, "node", int(sys.argv[1]), int(sys.argv[2]),
  #                              1)
  #           print("resource created")
  #       else:
  #           print("resource creation failed")
  #     '';

  # openmpiNoOPA = pkgs.openmpi.override { fabricSupport = false; };
  # npbNoOPA = pkgs.npb.override (oldAttrs: rec { openmpi = openmpiNoOPA; });

  fill-oar-db = pkgs.writers.writeBashBin "fill-oar-db" ''
    ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
    -c "INSERT INTO queues (queue_name, priority, scheduler_policy, state) \
    VALUES ('default', 0, 'default', 'Active');"

    ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
    -c "INSERT INTO resources (resource_id, type, network_address, state, cpuset) \
       VALUES (1, 'default', 'node', 'Alive', '0-1');"
  '';

  #   ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
  #   -c "INSERT INTO resources (resource_id, type, network_address, state, cpuset) \
  #   VALUES (1, 'default', 'node1', 'Alive', '0');"

  #   ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
  #   -c "INSERT INTO resources (resource_id, type, network_address, state, cpuset) \
  #   VALUES (2, 'default', 'node1', 'Alive', '1');"

  #   ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
  #   -c "INSERT INTO resources (resource_id, type, network_address, state, cpuset) \
  #   VALUES (3, 'default', 'node2', 'Alive', '0');"

  #   ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
  #   -c "INSERT INTO resources (resource_id, type, network_address, state, cpuset) \
  #   VALUES (4, 'default', 'node2', 'Alive', '1');"
  # '';

in
{
  imports = [ ./oar4/module.nix ];

  programs.bash = {
    shellAliases = {
      j = "${pkgs.just}/bin/just --justfile /etc/justfile";
      t = "tail -f /tmp/oar.log";
      u = "cd /home/user1 && su user1";
    };

    interactiveShellInit = ''
      source <(just --completions bash)
      complete -o bashdefault -o default -o nosort -F _just j'';
  };

  environment.etc."justfile".text = lib.fileContents ./justfile;

  environment.variables.OAR4 = "${oar4}";
  #environment.variables.OAR3 = "${pkgs.oar3}";

  #environment.variables.RUST_BACKTRACE = "1";
  #environment.variables.OAR_SCHEDULER_NOTIFY_TO_RUN_JOB_CMD = "${notify_to_run_job}/bin/oar-notify-to-run-job";
  # TODO move perl dependency into oar module definition in kapack
  environment.systemPackages = with pkgs; [
    # (python3.withPackages (
    #   python-pkgs: with python-pkgs; [
    #     oar
    #   ]
    # ))
    # oar
    vim
    #oar-scheduler-meta-redox
    jq
    hwloc
    just
    #notify_to_run_job
    rustc
    gdb
    fill-oar-db
    coreutils
  ];

  networking.firewall.enable = false;

  users.users.user1 = {
    isNormalUser = true;
  };
  users.users.user2 = {
    isNormalUser = true;
  };

  services.openssh.extraConfig = ''
    AuthorizedKeysCommand /usr/bin/sss_ssh_authorizedkeys
    AuthorizedKeysCommandUser nobody
  '';

  # security.pam.loginLimits = [
  #   { domain = "*"; item = "memlock"; type = "-"; value = "unlimited"; }
  # ];

  environment.etc."privkey.snakeoil" = {
    mode = "0600";
    source = snakeOilPrivateKey;
  };
  environment.etc."pubkey.snakeoil" = {
    mode = "0600";
    #source = snakeOilPublicKey;
    text = snakeOilPublicKey;
  };

  # environment.etc."oar-quotas.json" = {
  #   text = ''
  #       {
  #         "quotas": {
  #           "*,*,*,*": [-1,2,-1],
  #           "*,*,*,user1": [2,-1,-1]
  #         }
  #       }
  #     '';
  #   mode = "0777";
  # };

  services.oar4 = {
    # It's important otherwise the default version is used (without debug info)
    package = oar4;
    settings = {
      SERVER_HOSTNAME = "server";
      #   LOG_FILE = "/tmp/oar.log"; # upto it is useless RUST
    };
  };
  #     LOG_LEVEL = "3";
  #     # Need to add a check due to fixed tree based hierarchy in Mamedovm variant
  #     HIERARCHY_LABELS = "network_address,resource_id";
  #     METASCHEDULER_MODE = "internal";
  #     REDOX_SCHEDULER = "yes";

  #     NODE_FILE_DB_FIELD_DISTINCT_VALUES = "id";
  #     SCHEDULER_BESTEFFORT_KILL_DURATION_BEFORE_RESERVATION = 60;
  #     #QUOTAS="no";
  #     #QUOTAS_ALL_NB_RESOURCES_MODE="all";
  #     #JOB_PRIORITY="FIFO";
  #     #CACHE_ENABLED="yes"; # oar-scheduler-redox cache is enabled by default
  #     CACHE_ENABLED = "true";
  #     #OAREXEC_DEBUG_MODE="1";

  #     #METASCHEDULER_MODE = "external";
  #     #REDOX_SCHEDULER = "no";
  #     #QUOTAS = "yes";
  #     #QUOTAS_CONF_FILE="/etc/oar-quotas.json";
  #     #EXTRA_METASCHED = "dyn_rm";

  #     #META_SCHED_CMD = "${pkgs.oar-scheduler-meta-redox}/bin/oar-scheduler-meta";
  #     META_SCHED_CMD = "${oar4}/bin/oar-scheduler-meta";

  #     #QUOTAS = "false";
  #     #QUOTAS_ALL_NB_RESOURCES_MODE = "default_not_dead";
  #     #JOB_PRIORITY = "FIFO";

  #     # OAR4_TOOLS_PM = "${pkgs.oar}/tools/Tools.pm";
  #     # OAR4_OAREXEC = "${pkgs.oar}/tools/oarexec";
  #   };

  #   # oar db passwords
  #   database = {
  #     host = "server";
  #     passwordFile = "/etc/oar-dbpassword";
  #     initPath = [
  #       pkgs.util-linux
  #       pkgs.gawk
  #       pkgs.jq
  #       #add_resources
  #     ];
  #     postInitCommands = ''
  #       num_cores=$(( $(lscpu | awk '/^Socket\(s\)/{ print $2 }') * $(lscpu | awk '/^Core\(s\) per socket/{ print $4 }') ))
  #       echo $num_cores > /etc/num_cores

  #       num_nodes=$(jq '[.deployment[] | select(.role == "node")] | length'  /etc/nxc/deployment.json)
  #       echo $num_nodes > /etc/num_nodes

  #       add_resources $num_nodes $num_cores
  #     '';
  #   };
  #   server.host = "server";
  #   privateKeyFile = "/etc/privkey.snakeoil";
  #   publicKeyFile = "/etc/pubkey.snakeoil";
  # };

}
