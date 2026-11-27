//@ pragma UseQApplication
import QtQuick
import Quickshell

// A minimal top bar and screen frame: spooky's colours, runeterm's shapes. Run: qs -c rune
ShellRoot {
    Media {}
    Launcher {}
    Files {}
    Variants {
        model: Quickshell.screens
        delegate: Wallpaper {}
    }
    Variants {
        model: Quickshell.screens
        delegate: Frame {}
    }
    // Reserve the bar and the frame's edges so windows sit inside the cut-out.
    Variants { model: Quickshell.screens; delegate: Reserve { edge: "top";    size: Look.barHeight } }
    Variants { model: Quickshell.screens; delegate: Reserve { edge: "left";   size: Look.frame } }
    Variants { model: Quickshell.screens; delegate: Reserve { edge: "right";  size: Look.frame } }
    Variants { model: Quickshell.screens; delegate: Reserve { edge: "bottom"; size: Look.frame } }
}
