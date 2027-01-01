# Hyprland Keybindings

This document lists all keybindings configured in `hyprland.nix`.

## Applications

| Keybind | Action |
|---------|--------|
| `SUPER + Return` | Open terminal (ghostty) |
| `SUPER + Space` | Application launcher (fuzzel), on release |
| `SUPER + /` | Keybindings menu (searchable) |
| `SUPER + W` | Open Firefox |
| `SUPER + H` | Toggle Tasks (linear.app) (special workspace) |
| `SUPER + J` | Toggle LLM (claude-desktop) (special workspace) |
| `SUPER + M` | Toggle Slack (special workspace) |
| `SUPER + N` | Toggle Discord (special workspace) |
| `SUPER + V` | Toggle Email (Proton) (special workspace) |
| `SUPER + K` | Toggle Signal (special workspace) |
| `SUPER + O` | Toggle Obsidian (special workspace) |
| `SUPER + P` | Toggle Vault (vault.reinthal.me) (special workspace) |
| `SUPER + L` | Toggle Toggl (special workspace) |
| `SUPER + E` | Toggle Calendar (Proton) (special workspace) |

## Window Management

| Keybind | Action |
|---------|--------|
| `SUPER + Q` | Kill active window |
| `SUPER + F` | Toggle floating mode |
| `SUPER + G` | Toggle fullscreen |
| `SUPER + T` | Toggle split layout |
| `ALT + Tab` | Focus current or last window |
| `SUPER + Tab` | Window switcher (hyprshell): hold SUPER, Tab to move down the list (most recent first), release SUPER to focus |
| `SUPER SHIFT + Tab` or `SUPER + grave` | Window switcher, moving up the list |

## Focus Navigation

| Keybind | Action |
|---------|--------|
| `SUPER ALT + k` | Move focus up |
| `SUPER ALT + j` | Move focus down |
| `SUPER ALT + l` | Move focus right |
| `SUPER ALT + h` | Move focus left |

## Workspace Management

| Keybind | Action |
|---------|--------|
| `SUPER + 1-5` | Main monitor workspace 1-5 |
| `SUPER + Space + 1-5` | Secondary monitor workspace 6-10 (hold Space) |
| `SUPER + Left` | Previous workspace |
| `SUPER + Right` | Next workspace |
| `SUPER SHIFT + 1-5` | Move window to workspace 1-5 |
| `SUPER SHIFT + Space + 1-5` | Move window to workspace 6-10 |
| `SUPER SHIFT + Left` | Move window to previous workspace |
| `SUPER SHIFT + Right` | Move window to next workspace |

## Scratchpad

| Keybind | Action |
|---------|--------|
| `SUPER + S` | Open scratchpad |
| `SUPER + r` | Scratchpad `-g -l` |
| `CTRL SHIFT + s` | Toggle scratchpad |

## Notifications

| Keybind | Action |
|---------|--------|
| `SUPER + D` | Dismiss notification |
| `SUPER SHIFT + D` | Dismiss all notifications |

## Screenshots

| Keybind | Action |
|---------|--------|
| `SUPER SHIFT + S` | Screenshot region to clipboard |

## System

| Keybind | Action |
|---------|--------|
| `XF86MonBrightnessUp` / `XF86MonBrightnessDown` | Laptop panel brightness |
| `SHIFT + XF86MonBrightnessUp` / `SHIFT + XF86MonBrightnessDown` | External monitor brightness (framebook only; DDC/CI must be on in the monitor's menu) |
| `ALT + Space` | Switch keyboard layout between US and Swedish (left Alt; shown in the bar) |
| `SUPER + B` | Change wallpaper |
| `CTRL SUPER + Q` | Lock screen (swaylock) |
| `CTRL SUPER + G` | Toggle gamemode |
| `CTRL ALT + D` | Exit Hyprland |

## Audio

| Keybind | Action |
|---------|--------|
| `XF86AudioRaiseVolume` | Increase volume 5% |
| `XF86AudioLowerVolume` | Decrease volume 5% |
| `XF86AudioPlay` / `XF86AudioPause` | Play/pause (MPRIS via wayle) |
| `XF86AudioNext` | Next track |
| `XF86AudioPrev` | Previous track |

## Mouse Bindings

| Keybind | Action |
|---------|--------|
| `SUPER + Left Click` | Move window |
| `SUPER + Right Click` | Resize window |
