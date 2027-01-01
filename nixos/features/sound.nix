{pkgs, ...}: {
  # disable default sound module. see https://nixos.wiki/wiki/PipeWire
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;

    # The Steinberg UR22 is for output only: never make it the default input.
    # A priority.session rule is not enough, because WirePlumber ranks an input
    # that was once picked by hand above any priority. So this hook drops it from
    # the candidates before the default is chosen. The input still exists, and
    # apps that pick it themselves (Reaper) can record from it.
    wireplumber.extraScripts."steinberg-not-default-input.lua" = ''
      SimpleEventHook {
        name = "default-nodes/steinberg-not-default-input",
        before = {
          "default-nodes/find-selected-default-node",
          "default-nodes/find-stored-default-node",
          "default-nodes/find-best-default-node",
        },
        interests = {
          EventInterest {
            Constraint { "event.type", "=", "select-default-node" },
            Constraint { "default-node.type", "=", "audio.source" },
          },
        },
        execute = function (event)
          local available = event:get_data ("available-nodes")
          available = available and available:parse ()
          if not available then
            return
          end

          local kept = {}
          for _, props in ipairs (available) do
            local name = props ["node.name"] or ""
            if not name:find ("^alsa_input%..*Steinberg") then
              table.insert (kept, Json.Object (props))
            end
          end
          event:set_data ("available-nodes", Json.Array (kept))
        end
      }:register ()
    '';
    # Loading it as a dependency of WirePlumber's own rescan hook puts it in place
    # before the first default is chosen, and `wants` keeps sound working if an
    # update ever breaks the script. Loaded through a profile it does neither.
    # Not extraConfig: WirePlumber misreads the quoted names it writes in `wants`.
    wireplumber.configPackages = [
      (pkgs.writeTextDir "share/wireplumber/wireplumber.conf.d/51-steinberg-not-default-input.conf" ''
        wireplumber.components = [
          {
            name = steinberg-not-default-input.lua, type = script/lua
            provides = custom.steinberg-not-default-input
          }
        ]
        wireplumber.components.rules = [
          {
            matches = [ { provides = hooks.default-nodes.rescan } ]
            actions = {
              merge = { wants = [ custom.steinberg-not-default-input ] }
            }
          }
        ]
      '')
    ];
  };

  environment.systemPackages = builtins.attrValues {inherit (pkgs) pavucontrol alsa-utils;};
}
