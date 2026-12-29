# The flake's checks: the bats suite against the package (test/), with the declared herdr-core, and both modules
# evaluated on sample machines.
{
  pkgs,
  nixpkgs,
  home-manager,
  claude-code,
  packages,
  nixosModule,
  homeModule,
  src,
}:
let
  inherit (pkgs) lib;

  # A home with karakuri on: its home-path holds the command and the aliases chosen, every one by default.
  homeWith = karakuri: (homeConfigWith karakuri).activationPackage;
  homeConfigWith =
    karakuri:
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        homeModule
        {
          home = {
            username = "alice";
            homeDirectory = "/home/alice";
            stateVersion = "26.05";
          };
          programs.karakuri = {
            enable = true;
          }
          // karakuri;
        }
      ];
    };
  hm = homeWith { };
  hmOneAlias = homeWith { aliases = [ "agent-slot" ]; };
  # The role templates and the agents' section, rendered with the person's name; the name alone writes nothing.
  roles = homeConfigWith {
    userName = "Alice";
    roles.enable = true;
  };
  hmRoles = roles.activationPackage;
  hmNameOnly = homeWith { userName = "Alice"; };
  noName = homeConfigWith { roles.enable = true; };

  # The declared core and its user unit, alone or beside the command; with core unset, a home has neither.
  homeConfig =
    modules:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        {
          home = {
            username = "alice";
            homeDirectory = "/home/alice";
            stateVersion = "26.05";
          };
        }
      ]
      ++ modules;
    }).config;
  # The unit's settings, without the empty ones home-manager fills in, and the names of the home's packages.
  coreWritten = config: {
    unit = lib.mapAttrs (_: lib.filterAttrs (_: v: v != [ ] && v != null)) (
      config.systemd.user.services.herdr-core or { }
    );
    packages = map lib.getName config.home.packages;
  };
  inherit (packages) herdr-core;
  hc = "${herdr-core}/bin/herdr-core";
  inZsh = cmd: "${lib.getExe pkgs.zsh} -c ${lib.escapeShellArg "exec ${cmd}"}";
  coreOn = coreWritten (homeConfig [
    homeModule
    { programs.karakuri.core.enable = true; }
  ]);
  bareHome = coreWritten (homeConfig [ ]);
  coreExpected = {
    unit = {
      Unit = {
        Description = "Start herdr-core at boot and keep it on the declared build";
        X-Restart-Triggers = [ "${herdr-core}" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = [
          (inZsh "${hc} server start")
          (inZsh "${hc} update --version ${herdr-core.version}")
        ];
      };
      Install.WantedBy = [ "default.target" ];
    };
    packages = [ "herdr-core" ] ++ bareHome.packages;
  };
  coreOff = coreWritten (homeConfig [ homeModule ]);
  hmCore = homeWith { core.enable = true; };

  # resume.enable: the unit karakuri-resume, exactly, running the package named for the person; unset, none; without
  # core.enable, a failed assertion.
  resumeWritten =
    config:
    lib.mapAttrs (_: lib.filterAttrs (_: v: v != [ ] && v != null)) (
      config.systemd.user.services.karakuri-resume or { }
    );
  named = packages.karakuri.override { userName = "Alice"; };
  resumeOn = resumeWritten (homeConfig [
    homeModule
    {
      programs.karakuri = {
        enable = true;
        core.enable = true;
        resume.enable = true;
        userName = "Alice";
      };
    }
  ]);
  resumeExpected = {
    Unit = {
      Description = "Bring back the agents of karakuri's role tabs after a restart";
      After = [ "herdr-core.service" ];
      Requires = [ "herdr-core.service" ];
    };
    Service = {
      Type = "exec";
      ExecStart = [ (inZsh "${named}/bin/karakuri resume") ];
    };
    Install.WantedBy = [ "default.target" ];
  };
  resumeOff = resumeWritten (homeConfig [
    homeModule
    { programs.karakuri.core.enable = true; }
  ]);
  # finalPackage: the package as installed, named for the person; an alias built from it wraps it.
  finalNamed =
    (homeConfig [
      homeModule
      {
        programs.karakuri = {
          enable = true;
          userName = "Alice";
        };
      }
    ]).programs.karakuri.finalPackage;
  aliasNamed = packages.herdr-fanout.override { karakuri = finalNamed; };
  hmResume = homeWith {
    core.enable = true;
    resume.enable = true;
  };
  noCore = homeConfigWith { resume.enable = true; };
  # A name that needs quoting reaches the resume line as it is.
  quoted = packages.karakuri.override { userName = "O'Brien $HOME `x`"; };

  # The command and every alias in one bin/, as the tests run them.
  bin = pkgs.symlinkJoin {
    name = "karakuri-with-aliases";
    paths = [
      packages.karakuri
      packages.herdr-fanout
      packages.agent-slot
    ];
  };

  # A machine with the module, and the settings each option writes.
  nixosWith =
    karakuri:
    (nixpkgs.lib.nixosSystem {
      inherit (pkgs.stdenv.hostPlatform) system;
      modules = [
        nixosModule
        {
          system.stateVersion = "26.05";
          inherit karakuri;
        }
      ];
    }).config;
  written = config: {
    appSlice = config.systemd.user.slices.app.sliceConfig or { };
    maxJobs = config.nix.settings.max-jobs;
    cores = config.nix.settings.cores;
    cpu = config.nix.daemonCPUSchedPolicy;
    ioClass = config.nix.daemonIOSchedClass;
    ioPriority = config.nix.daemonIOSchedPriority;
    unit = lib.filterAttrs (
      name: _:
      lib.elem name [
        "CPUWeight"
        "IOWeight"
        "MemoryHigh"
        "MemoryMax"
      ]
    ) config.systemd.services.nix-daemon.serviceConfig;
    # The Claude Code drop-in, as Claude Code reads it. The store path it names is compared as text: the check's script
    # runs that package itself.
    claudeCode = lib.mapNullable (text: builtins.fromJSON (builtins.unsafeDiscardStringContext text)) (
      config.environment.etc."claude-code/managed-settings.d/karakuri.json".text or null
    );
  };
  bare = nixosWith { };
  set = nixosWith {
    claudeCode.sessionLabels.enable = true;
    resources = {
      appSlice = {
        MemoryHigh = "3G";
        MemoryMax = "4G";
        CPUWeight = 40;
        IOWeight = 30;
      };
      nixDaemon = {
        maxJobs = 2;
        cores = 3;
        cpuSchedPolicy = "batch";
        ioSchedClass = "best-effort";
        ioSchedPriority = 6;
        unit = {
          CPUWeight = 20;
          MemoryHigh = "1G";
        };
      };
    };
  };
  expected = {
    appSlice = {
      MemoryHigh = "3G";
      MemoryMax = "4G";
      CPUWeight = 40;
      IOWeight = 30;
    };
    maxJobs = 2;
    cores = 3;
    cpu = "batch";
    ioClass = "best-effort";
    ioPriority = 6;
    unit = {
      CPUWeight = 20;
      MemoryHigh = "1G";
    };
    # `karakuri session-label` on each of its five events, a list of one hook each.
    claudeCode.hooks =
      lib.genAttrs
        [
          "SessionEnd"
          "SessionStart"
          "Stop"
          "StopFailure"
          "UserPromptSubmit"
        ]
        (_: [
          {
            hooks = [
              {
                type = "command";
                command = "${packages.karakuri}/bin/karakuri session-label";
              }
            ];
          }
        ]);
  };
  # Without settings, the module writes nothing: the machine is what it would be without it.
  without =
    written
      (nixpkgs.lib.nixosSystem {
        inherit (pkgs.stdenv.hostPlatform) system;
        modules = [ { system.stateVersion = "26.05"; } ];
      }).config;
in
{
  tests =
    pkgs.runCommand "karakuri-tests"
      {
        nativeBuildInputs = with pkgs; [
          bash
          bats
          coreutils
          curl
          findutils
          git
          jq
          shellcheck
          util-linux
          zsh
          herdr-core
          claude-code
        ];
        KARAKURI_BIN = "${bin}/bin";
      }
      ''
        cp -r ${src} src
        chmod -R u+w src
        cd src
        shellcheck karakuri.sh libexec/*.sh nix/herdr-core/update.sh test/*.sh test/*.bats test/helpers.bash
        patchShebangs karakuri.sh libexec nix/herdr-core/update.sh test
        bats test
        touch $out
      '';

  modules =
    pkgs.runCommand "karakuri-modules"
      {
        written = builtins.toJSON (written set);
        expected = builtins.toJSON expected;
        bare = builtins.toJSON (written bare);
        without = builtins.toJSON without;
        coreOn = builtins.toJSON coreOn;
        coreExpected = builtins.toJSON coreExpected;
        coreOff = builtins.toJSON coreOff;
        bareHome = builtins.toJSON bareHome;
        manifestVersion = herdr-core.manifest.version;
        agentsDoc = roles.config.programs.karakuri.agentsDoc;
        # home-manager throws a failed assertion's message as soon as the configuration is read.
        noNameFails = builtins.toJSON (builtins.tryEval noName.activationPackage.drvPath).success;
        noNameDoc = builtins.toJSON (builtins.tryEval noName.config.programs.karakuri.agentsDoc).success;
        resumeOn = builtins.toJSON resumeOn;
        resumeExpected = builtins.toJSON resumeExpected;
        resumeOff = builtins.toJSON resumeOff;
        noCoreFails = builtins.toJSON (builtins.tryEval noCore.activationPackage.drvPath).success;
        passAsFile = [ "agentsDoc" ];
      }
      ''
        [ "$written" = "$expected" ]
        [ "$bare" = "$without" ]
        # The hook the drop-in names: outside a herdr terminal it does nothing, and exits 0.
        ${packages.karakuri}/bin/karakuri session-label </dev/null >hook.txt 2>&1
        [ ! -s hook.txt ]
        bin=${hm}/home-path/bin
        for name in karakuri herdr-fanout agent-slot; do
          [ -x "$bin/$name" ]
        done
        $bin/karakuri --help >karakuri.txt
        grep -q '^Usage: karakuri <command>' karakuri.txt
        $bin/herdr-fanout --help >herdr-fanout.txt
        grep -q '^Usage: herdr-fanout ' herdr-fanout.txt
        one=${hmOneAlias}/home-path/bin
        [ -x "$one/karakuri" ]
        [ -x "$one/agent-slot" ]
        [ ! -e "$one/herdr-fanout" ]
        # The flake's alias packages hold their command alone.
        [ "$(ls ${packages.herdr-fanout}/bin)" = herdr-fanout ]
        [ "$(ls ${packages.agent-slot}/bin)" = agent-slot ]
        # core.enable: the declared core and its unit, exactly; unset, neither.
        [ "$coreOn" = "$coreExpected" ]
        [ "$coreOff" = "$bareHome" ]
        core=${hmCore}/home-path/bin
        [ -x "$core/karakuri" ]
        [ -x "$core/hc" ]
        [ -x "$core/herdr-core" ]
        unit=${hmCore}/home-files/.config/systemd/user/herdr-core.service
        grep -qx 'Type=oneshot' "$unit"
        grep -qx 'WantedBy=default.target' ${hmCore}/home-files/.config/systemd/user/default.target.wants/herdr-core.service
        # Not `! grep`: set -e ignores a negated command, so it could never fail the check.
        if grep -q '^ExecStop' "$unit"; then
          echo "herdr-core.service has an ExecStop line" >&2
          exit 1
        fi
        # The declared core is the release its manifest names, and the command runs it.
        [ "$(${hc} --version)" = "hc $manifestVersion" ]
        grep -qF '${herdr-core}/bin' ${packages.karakuri.fanout}/bin/fanout.sh
        grep -qF '${herdr-core}/bin' ${packages.karakuri.trust-clone}/bin/trust-clone.sh
        grep -qF '${herdr-core}/bin' ${packages.karakuri.sessionLabel}/bin/session-label.sh
        grep -qF '${herdr-core}/bin' ${packages.karakuri.msg}/bin/msg.sh
        grep -qF '${herdr-core}/bin' ${packages.karakuri.done}/bin/done.sh
        grep -qF '${herdr-core}/bin' ${packages.karakuri.handoff}/bin/handoff.sh

        # Roles: every template in share/templates/, rendered for Alice; the critic bodies are equal and each body
        # opens with Role: (hc trims the blank line after the frontmatter).
        # `! grep` would not stop the build: set -e ignores a negated command.
        absent() {
          if grep -Rq -- "$1" "$2"; then
            echo "unexpected $1 in $2" >&2
            exit 1
          fi
        }
        templates=${hmRoles}/home-files/.config/herdr-core/templates
        [ "$(ls $templates)" = "$(ls ${src}/share/templates)" ]
        for t in $templates/*.md; do
          absent @user@ $t
          [ "$(sed '1,/^---$/d' $t | grep -m1 -v '^$' | cut -c1-5)" = Role: ]
        done
        grep -q 'and Alice belong to the' $templates/critic-codex.md
        # The roles karakuri fanout starts, by the names it starts them, each on Claude Code through trust-clone.
        for role in hitl researcher implementer; do
          grep -qx 'command: karakuri trust-clone claude --dangerously-skip-permissions --model opus' $templates/$role.md
          grep -qx "Role: \`$role\`.*" $templates/$role.md
        done
        # The roles outside the caps: the orchestrator on Opus, the resources agent on Sonnet.
        grep -qx 'command: karakuri trust-clone claude --dangerously-skip-permissions --model opus' $templates/orchestrator.md
        grep -qx 'command: karakuri trust-clone claude --dangerously-skip-permissions --model sonnet' $templates/resources.md
        grep -qx 'Role: `orchestrator`.*' $templates/orchestrator.md
        grep -qx 'Role: `resources`.*' $templates/resources.md
        # The working roles tell their orchestrator; their last act, and the orchestrator's, is karakuri done, which
        # tells it and refills the effort with none live.
        for role in hitl researcher implementer; do
          grep -qF 'karakuri msg orchestrator "<ticket URL>: <what>"' $templates/$role.md
          grep -qF 'run `karakuri done "<one line>"` from ' $templates/$role.md
        done
        grep -qF 'then run `karakuri done` as your last act' $templates/orchestrator.md
        absent 'karakuri done' $templates/resources.md
        # The resources agent starts its own periodic check, so it outlives a session and a reboot.
        grep -qF 'start a self-paced `/loop` with no interval' $templates/resources.md
        grep -qF 'Resources role check: measure the machine' $templates/resources.md
        grep -qF 'after `karakuri resume` the one your transcript shows is gone' $templates/resources.md
        grep -qF '`karakuri done ["<one line>"]`' $agentsDocPath
        grep -qF '`karakuri handoff <summary file> [--name <tab name>]`' $agentsDocPath
        grep -qF '`hc kill <name>`, then `hc rm <name>`' $agentsDocPath
        [ "$(sed '1,/^---$/d' $templates/critic-codex.md)" = "$(sed '1,/^---$/d' $templates/critic-claude.md)" ]
        # The section: rendered, and written nowhere by the module.
        [ "$(head -1 $agentsDocPath)" = '## karakuri' ]
        grep -q 'when Alice asks for one' $agentsDocPath
        grep -qx '### Spreading prepared work' $agentsDocPath
        grep -qx '### Orchestrators and the resources agent' $agentsDocPath
        grep -qF '`karakuri msg <orchestrator|resources|<terminal>> "<text>"`' $agentsDocPath
        grep -qF 'hc ls --label karakuri.effort=<effort URL>' $agentsDocPath
        grep -qF 'where its agent was** (a reboot, or a killed agent): run `karakuri resume`.' $agentsDocPath
        grep -qxFe '- **A tab with a bare shell where its agent was** (a reboot, or a killed agent): run `karakuri resume`.' $agentsDocPath
        grep -qxF "  It brings back role tabs and the Claude sessions of Alice's own tabs that were at work, leaves on an idle one's" $agentsDocPath
        absent @user@ $agentsDocPath
        absent '## karakuri' ${hmRoles}/home-files/
        # Off, or with only the name, nothing is written; roles without the name fail evaluation.
        [ ! -e ${hm}/home-files/.config/herdr-core ]
        [ "$(readlink -f ${hmNameOnly}/home-files)" = "$(readlink -f ${hm}/home-files)" ]
        [ "$noNameFails" = false ]
        [ "$noNameDoc" = false ]

        # resume.enable: the unit, exactly, wanted by default.target; unset, none; without core.enable, no home.
        [ "$resumeOn" = "$resumeExpected" ]
        [ "$resumeOff" = '{}' ]
        [ "${finalNamed}" = "${named}" ]
        [ "${aliasNamed.karakuri.userName}" = Alice ]
        grep -qF '${named}/bin/karakuri' ${aliasNamed}/bin/herdr-fanout
        grep -qx 'Type=exec' ${hmResume}/home-files/.config/systemd/user/karakuri-resume.service
        [ -e ${hmResume}/home-files/.config/systemd/user/default.target.wants/karakuri-resume.service ]
        [ ! -e ${hmCore}/home-files/.config/systemd/user/karakuri-resume.service ]
        [ "$noCoreFails" = false ]
        # The person's name in the resume line: the package's default, the name given, and one that needs quoting.
        name() { bash -c "$(grep -m1 '^user_name=' "$1"); printf %s \"\$user_name\""; }
        [ "$(name ${packages.karakuri.fanout}/bin/fanout.sh)" = 'the person you work for' ]
        [ "$(name ${named.fanout}/bin/fanout.sh)" = Alice ]
        [ "$(name ${quoted.fanout}/bin/fanout.sh)" = "O'Brien \$HOME \`x\`" ]
        ${named}/bin/karakuri resume --help >resume.txt
        grep -q '^Usage: karakuri resume' resume.txt
        touch $out
      '';
}
