-- Session Autostart (UWSM + Standalone Compatible)

local T = _G.YoRHa

hl.on("hyprland.start", function()
    -- If running standalone (outside UWSM), ensure D-Bus env and core daemons are up
    hl.exec_cmd(
        "if ! (command -v uwsm >/dev/null 2>&1 && uwsm check is-active hyprland.desktop >/dev/null 2>&1); then "
        .. "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE; "
        .. "systemctl --user start hyprpolkitagent.service mako.service hypridle.service hyprpaper.service 2>/dev/null || true; "
        .. "pgrep -x waybar >/dev/null || (waybar >/dev/null 2>&1 &); "
        .. "pgrep -x mako >/dev/null || (mako >/dev/null 2>&1 &); "
        .. "pgrep -x hypridle >/dev/null || (hypridle >/dev/null 2>&1 &); "
        .. "pgrep -x hyprpaper >/dev/null || (hyprpaper >/dev/null 2>&1 &); "
        .. "fi"
    )

    -- Ensure XDG theme state/symlinks exist and sync runtime mode without redundant reloads
    hl.exec_cmd(
        T.uwsm_cmd("~/.config/hypr/scripts/theme.sh init", "b")
    )

    -- Sync external display profile, HDMI audio and Waybar indicator
    hl.exec_cmd(
        T.uwsm_cmd("~/.config/hypr/scripts/yorha-display.sh init", "b")
    )

    -- Sync USB MIDI piano state and launch passive sound hotplug watcher
    hl.exec_cmd(
        T.uwsm_cmd("~/.config/hypr/scripts/piano-ctl.sh init", "b")
    )
    hl.exec_cmd(
        T.uwsm_cmd("~/.config/hypr/scripts/piano-watch.sh", "b")
    )

    -- Start Wayland Overlay Bar (wob) listener for volume & brightness OSD
    hl.exec_cmd(
        T.uwsm_cmd("~/.config/hypr/scripts/yorha-osd.sh ensure", "b")
    )

    -- Pre-warm background Kitty server so all --single-instance launches open instantly
    hl.exec_cmd(
        T.uwsm_cmd("sh -c 'pgrep -x kitty >/dev/null || exec kitty --single-instance --start-as=hidden'", "a")
    )

    -- Show compact floating fastfetch greeting on login (closes on any key)
    hl.exec_cmd(
        "sleep 0.4 && kitty --single-instance --class floating_fastfetch -e bash -c 'tput civis; echo; fastfetch; read -rsn1'"
    )

    -- Clipboard history watchers (cliphist)
    hl.exec_cmd(
        T.uwsm_cmd(
            "sh -c 'command -v cliphist >/dev/null 2>&1 && exec wl-paste --type text --watch cliphist store'",
            "b"
        )
    )
    hl.exec_cmd(
        T.uwsm_cmd(
            "sh -c 'command -v cliphist >/dev/null 2>&1 && exec wl-paste --type image --watch cliphist store'",
            "b"
        )
    )
end)
