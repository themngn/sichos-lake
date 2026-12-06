//@ pragma UseQApplication
import Quickshell
import "./modules"

ShellRoot {
    // Instantiate the singleton so its IPC target (`ipc call shazam toggle`) exists from startup.
    property string _shazam: Shazam.source

    Variants {
        model: Quickshell.screens

        Bar {}
    }

    Variants {
        model: Quickshell.screens

        IdleDimOverlay {}
    }

    Variants {
        model: Quickshell.screens

        PhoneMirrorPanel {}
    }

    Launcher {}
    ClipboardPicker {}
    EmojiPicker {}
    WallpaperPicker {}
    PowerMenu {}
    SettingsWindow {}
    Variants {
        model: Quickshell.screens

        IdentifyIsland {}
    }
    Variants {
        model: Quickshell.screens

        LocalSendDrop {}
    }
    VolumeOSD {}
    BacklightOSD {}
    KbdBacklightOSD {}
    DisplayModeOSD {}
    DisplayModeMenu {}
    MicOSD {}
    Notifications {}
}
