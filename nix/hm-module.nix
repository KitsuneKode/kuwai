{ config, lib, pkgs, ... }:
let
  cfg = config.programs.kuwai;
  root = "${cfg.package}/share/kuwai";
  json = pkgs.formats.json { };
in {
  options.programs.kuwai = {
    enable = lib.mkEnableOption "kuwai desktop";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      description = "The kuwai package to run.";
    };
    systemd.enable = lib.mkEnableOption "the kuwai shell and sleep guard user services";
    settings = lib.mkOption {
      type = lib.types.nullOr (lib.types.attrsOf json.type);
      default = null;
      description = "Read-only settings. Leave null for settings managed by the shell.";
    };
    hyprland.enable = lib.mkEnableOption "kuwai's Hyprland Lua entry point";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ] ++ lib.optionals cfg.hyprland.enable [
      pkgs.hyprland pkgs.quickshell pkgs.jq
    ];
    home.sessionVariables.KUWAI_ROOT = root;
    xdg.configFile."kuwai/settings.json" = lib.mkIf (cfg.settings != null) {
      source = json.generate "kuwai-settings.json" cfg.settings;
    };
    xdg.configFile."hypr/hyprland.lua" = lib.mkIf cfg.hyprland.enable {
      text = ''
        KUWAI_ROOT = "${root}"
        package.path = KUWAI_ROOT .. "/hypr/?.lua;" .. package.path
        dofile(KUWAI_ROOT .. "/hypr/init.lua")
      '';
    };
    systemd.user.services.kuwai-sleepguard = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "kuwai sleep guard";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        StartLimitIntervalSec = 0;
      };
      Service = {
        ExecStart = "${cfg.package}/bin/kuwai-sleepguard ${cfg.package}/bin/kuwai";
        Restart = "always";
        RestartSec = 1;
        Slice = "session.slice";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
    systemd.user.services.kuwai-shell = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "kuwai shell";
        Wants = [ "kuwai-sleepguard.service" ];
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        ConditionEnvironment = "WAYLAND_DISPLAY";
      };
      Service = {
        ExecStart = "${cfg.package}/bin/kuwai-shell --run";
        ExecStartPost = "-${cfg.package}/bin/kuwai-shell --settle";
        Environment = [ "QS_DISABLE_CRASH_HANDLER=1" "KUWAI_SHELL_UNIT=1" ];
        Restart = "on-failure";
        RestartSec = 1;
        KillMode = "control-group";
      };
      Install.WantedBy = lib.optional (!cfg.hyprland.enable) "graphical-session.target";
    };
  };
}
