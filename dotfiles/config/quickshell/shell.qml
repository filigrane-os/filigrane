// fili-shell (Quickshell): a single process for the fili-bar (bar/FiliBar.qml), its fili-tooltip and fili-calendar,
// the fili-notification and the fili-notification-center (FiliNotification.qml), the fili-launcher (FiliLauncher.qml),
// in place of Waybar, mako and fuzzel. Software rendering (QT_QUICK_BACKEND=software, set by niri): no OpenGL context, about
// half the memory; no animation except the blinking of the backup (brand.md, resource budget).
// External commands: client ~/.local/bin/fili-shell (FiliShell.qml). Reload: menu › Style › Reload shell.
//@ pragma Env QT_QUICK_BACKEND=software
//@ pragma Env QSG_RENDER_LOOP=basic
import QtQuick
import Quickshell
import qs.bar
import qs.bar.modules.appmenu

ShellRoot {
    Variants {
        model: BarLayout.barScreens
        FiliBar {}
    }
    // Ornaments of the theme in use, on every screen (bar/FiliDecor.qml, [decor] of the theme)
    Variants {
        model: Quickshell.screens
        FiliDecor {}
    }
    // Taskbar (Quai): one per screen, every window by workspace (bar/FiliTaskbar.qml, settings [taskbar] of fili-bar.toml)
    Variants {
        model: TaskbarLayout.screens
        FiliTaskbar {}
    }

    // Instantiated at start (singletons are otherwise loaded on first use)
    Component.onCompleted: {
        FiliNotification.dnd;
        FiliSound.notify;
        FiliLauncher.open;
        AiState.open;
        FiliPlacement.columns;
        FiliAudioSwitch.open;
        FiliPolkit.open;
        FiliSwitcher.open;
        FiliArrange.open;
        FiliOsd.open;
        FiliShell.fifo;
        FiliGuide.startup();
    }

    Connections {
        target: FiliShell
        function onCommand(target, action, args) {
            if (target === "panel")
                FiliPanel.summon(action);
            else if (target === "appmenu")
                AppMenu.summon(action);
            else if (target === "hotkeys")
                FiliHotkeys.toggle();
            else if (target === "welcome" || target === "tips")
                FiliGuide.show(target);
            else if (target === "about")
                FiliAbout.toggle();
            else if (target === "settings")
                FiliSettings.toggle(action);
            else if (target === "taskbar") {
                if (action === "hint")
                    TaskbarHint.begin();
                else
                    TaskbarHint.type(action);
            }
            else if (target === "arrange")
                FiliArrange.toggle();
            else if (target === "identify")
                FiliIdentify.identify();
            else if (target === "switcher")
                FiliSwitcher.step(action, args[0] === "app");
            else if (target === "osd")
                FiliOsd.step(action, args[0] ?? "", args[1] === "fine");
            else if (target === "reload")
                Quickshell.reload(false);
        }
    }
}
