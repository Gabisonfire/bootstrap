-- Pull in the wezterm API
local wezterm = require 'wezterm'

-- This will hold the configuration.
local config = wezterm.config_builder()

config.keys = {
    -- Turn off the default CMD-m Hide action, allowing CMD-m to
    -- be potentially recognized and handled by the tab
    {
      key = 'e',
      mods = 'CTRL|SHIFT',
      action = wezterm.action.SplitHorizontal,
    },
    {
        key = 'o',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.SplitVertical,
    },
    {
        key = 'LeftArrow', 
        mods = 'CTRL|ALT',
        action = wezterm.action.ActivatePaneDirection 'Left'
    },
    {
        key = 'RightArrow', 
        mods = 'CTRL|ALT',
        action = wezterm.action.ActivatePaneDirection 'Right'
    },
    {
        key = 'UpArrow', 
        mods = 'CTRL|ALT',
        action = wezterm.action.ActivatePaneDirection 'Up'
    },
    {
        key = 'DownArrow', 
        mods = 'CTRL|ALT',
        action = wezterm.action.ActivatePaneDirection 'Down'
    },
    {
        key = 'r',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.ReloadConfiguration,
      },
  }
  
-- and finally, return the configuration to wezterm
return config