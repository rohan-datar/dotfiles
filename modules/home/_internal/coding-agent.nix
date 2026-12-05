{ self, lib, ... }:
let
  skills = ./coding-agent/skills;
  names = builtins.filter (name: builtins.pathExists (skills + "/${name}/SKILL.md")) (
    builtins.attrNames (builtins.readDir skills)
  );
in
{
  # Shared by Albedo, Oh My Pi, and Prime Agent without harness-specific copies.
  flake.modules.homeManager.coding-agent-skills = {
    home.file = lib.listToAttrs (
      map (
        name:
        lib.nameValuePair ".agents/skills/${name}" {
          source = builtins.path {
            inherit name;
            path = skills + "/${name}";
          };
        }
      ) names
    );
  };

  flake.modules.homeManager.coding-agent =
    { pkgs, ... }:
    let
      roles = import ./coding-agent/models.nix;

      yaml = pkgs.formats.yaml { };

      ompConfig = yaml.generate "omp-managed.yml" {
        # Custom semantic roles.
        modelRoles = roles // {
          task = "@worker";
          smol = "@scout";

          # Keep architecture as primary
          # Only choose pricier models manually
          plan = "@primary";
          slow = "@primary";

          advisor = "@reviewer";

          # Cheap utility work.
          tiny = "@utility";
          memory = "@utility";
          commit = "@utility";
        };

        cacheRetention = "long";

        eval = {
          py = true;
          js = true;
          tools.enabled = true;
          autoProvision = true;
        };

        python.kernelMode = "session";

        providers.openai-codex = {
          # When supported by the active Codex model, make eval the main
          # orchestration surface rather than exposing a wide direct tool menu.
          codeMode = "on";
          codeModeDirectTools = [ ];
        };

        task = {
          # Strong persistent routing for bundled workers.
          agentModelOverrides = {
            scout = "@scout";
            sonic = "@scout";
            task = "@worker";
            reviewer = "@reviewer";
            security-reviewer = "@reviewer";
          };

          maxRecursionDepth = 2;
          maxConcurrency = 3;
          enableEffort = false;
          softRequestBudget = 40;
          softRequestBudgetNotice = true;
          maxRuntimeMs = 900000;
          speculativeLaunch = false;
        };

        tools = {
          artifactSpillThreshold = 16;
          artifactHeadBytes = 4;
          artifactTailBytes = 4;
          artifactTailLines = 100;
        };

        compaction = {
          enabled = true;

          # Don't allow ordinary coding sessions to drag 150-200k of
          # tool archaeology through every model call.
          thresholdTokens = 80000;

          # First try the local/non-LLM operation that elides old bulky
          # tool results. Only then spend a model call summarizing.
          methodOrder = [
            "shake"
            "remote"
            "soft"
          ];

          keepRecentTokens = 20000;
        };

        magicKeywords = {
          enabled = true;
          workflow = true;
        };
      };

    in
    {
      imports = [ self.modules.homeManager.coding-agent-skills ];

      home.sessionVariables.PI_CONFIG_FILES = toString ompConfig;
      home.file.".omp/agent/RULES.md".source = ./coding-agent/RULES.md;
      home.file.".prime/agent/extensions/neuralwatt/index.ts".source = ./coding-agent/neuralwatt.ts;
    };
}
