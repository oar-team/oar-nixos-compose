{
  pkgs,
  lib,
  modulesPath,
  #helpers,
  flavour,
  ...
}:
{
  roles =
    let
      oar4 = pkgs.callPackage ./oar4/package.nix {
        grpcNode = true;
        withApi = false;
        #debug = true;
      };
      commonConfig = import ./common.nix {
        inherit
          pkgs
          lib
          modulesPath
          oar4
          flavour
          ;
      };
    in
    {
      frontend = { ... }: {
        imports = [ commonConfig ];

        services.oar4 = {
          enable = true;
          database = {
            type = "postgresql";
            host = "server";
            port = 5432;
            name = "oar";
            user = "oar";
            password = "oar";
          };

          client = {
            enable = true;
            socket = "/run/oar/oar-client.sock";
            workers = 2;
          };
        };

        # RUST_LOG=trace is env_logger's most verbose setting.  Logs go to a regular
        # file instead of the journal so assertions can inspect them.
        systemd.services.oar-clientd.environment.RUST_LOG = "debug";
        systemd.services.oar-clientd.serviceConfig = {
          StandardOutput = "append:/tmp/oar.log";
          StandardError = "append:/tmp/oar.log";
        };
      };
      server = { ... }: {
        imports = [ commonConfig ];
        services.postgresql = {
          enable = true;
          enableTCPIP = true;
          authentication = ''
            local all all trust
            host all all 0.0.0.0/0 trust
            host all all ::/0 trust
          '';
          settings.listen_addresses = pkgs.lib.mkForce "0.0.0.0";
          ensureDatabases = [ "oar" ];
          ensureUsers = [
            {
              name = "oar";
              ensureDBOwnership = true;
            }
          ];
        };

        systemd.services.oar-postgres-schema = {
          description = "Initialise the OAR PostgreSQL schema";
          wantedBy = [ "multi-user.target" ];
          after = [
            "postgresql.service"
            "postgresql-setup.service"
          ];
          requires = [
            "postgresql.service"
            "postgresql-setup.service"
          ];
          before = [
            "oar-automaton.service"
            "oar-job-runner.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
            ExecStart = pkgs.writeShellScript "oar-postgres-schema" ''
              set -eu
              ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar -f ${oar4}/share/oar/sql/up-postgres.sql
              ${pkgs.postgresql}/bin/psql -h /run/postgresql -U postgres -d oar \
                -c "GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO oar;" \
                -c "GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO oar;" \
                -c "GRANT USAGE, CREATE ON SCHEMA public TO oar;"
            '';
          };
        };

        services.oar4 = {
          enable = true;

          database = {
            type = "postgresql";
            host = "127.0.0.1";
            port = 5432;
            name = "oar";
            user = "oar";
            password = "oar";
          };

          server = {
            enable = true;
            automaton.enable = true;
            jobRunner.enable = true;
            # checker.enable = false;
            # nodeStateChecker.enable = false;
            # nodeChangeState.enable = false;
            # energySaver.enable = false;
          };

          settings = {
            # The test containers do not necessarily allow ICMP; the generic
            # checker succeeds for all hosts and lets the gRPC launch proceed.
            PINGCHECKER_GENERIC_COMMAND = "${pkgs.coreutils}/bin/true";

          };
        };

        systemd.services.oar-automaton.environment.RUST_LOG = "debug";
        systemd.services.oar-automaton.serviceConfig = {
          StandardOutput = "append:/tmp/oar.log";
          StandardError = "append:/tmp/oar.log";
        };

        systemd.services.oar-job-runner.environment.RUST_LOG = "debug";
        systemd.services.oar-job-runner.serviceConfig = {
          StandardOutput = "append:/tmp/shared/oar-job-runner.log";
          StandardError = "append:/tmp/shared/oar-job-runner.log";
        };

        environment.systemPackages = [
          pkgs.postgresql
          pkgs.iproute2
        ];

      };
      node = { ... }: {
        imports = [ commonConfig ];

        services.oar4 = {
          enable = true;
          node = {
            enable = true;
            host = "0.0.0.0";
            port = 6673;
            name = "node";
          };
        };
        systemd.services.oar-node.environment.RUST_LOG = "debug";
        systemd.services.oar-node.serviceConfig = {
          StandardOutput = "append:/tmp/shared/oar-node.log";
          StandardError = "append:/tmp/shared/oar-node.log";
        };
      };
    };

  ##############################
  # Default number for each role
  # rolesDistribution = {
  #   node = 2;
  # }; # n1 ... n8

  testScript = ''
    frontend.succeed("true")
    # Prepare a simple script which execute cg.C.mpi
    frontend.succeed('echo "mpirun --hostfile \$OAR_NODEFILE -mca pls_rsh_agent oarsh -mca btl tcp,self cg.C.mpi" > /users/user1/test.sh')
    # Set rigth and owner of script
    frontend.succeed("chmod 755 /users/user1/test.sh && chown user1 /users/user1/test.sh")
    # Submit job with script under user1
    frontend.succeed('su - user1 -c "cd && oarsub -l nodes=2 ./test.sh"')
    # Wait output job file
    frontend.wait_for_file('/users/user1/OAR.1.stdout')
    # Check job's final state
    frontend.succeed("oarstat -j 1 -s | grep Terminated")
  '';
}
