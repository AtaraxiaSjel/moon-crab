# Active SLSsteam package for the selected flavor.
{ pkgs, flavor }:
if flavor == "moon" then pkgs.moon-crab.slsteam-moon else pkgs.moon-crab.slssteam
