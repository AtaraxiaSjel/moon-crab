# Resolve explicit user or auto-detect the single normal user.
{ config, lib }:
let
  normalUsers = lib.attrNames (lib.filterAttrs (_: u: u.isNormalUser or false) config.users.users);
  detected = if lib.length normalUsers == 1 then lib.head normalUsers else null;
  user = if config.programs.moon-crab.user != null then config.programs.moon-crab.user else detected;
  home =
    if user != null && config.users.users ? ${user} then config.users.users.${user}.home else null;
in
{
  inherit user home;
}
