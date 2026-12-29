//@ pragma UseQApplication
//@ pragma NativeTextRendering
// ^ Qt Quick's default (distance-field) text draws RGB subpixel antialiasing
// even with fontconfig's rgba=none (fontconfig/conf.d/56-sichos-oled.conf):
// coloured fringes on OLED. FreeType's own rendering honours it and hints too.
// Pragmas are only read at launch: changing one needs a full quickshell restart.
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
    // Screen Recording's bar: idle with the settings (SUPER+SHIFT+R), then the
    // status with Stop / Pause / mutes, never in the video.
    Variants {
        model: Quickshell.screens

        RecordingControls {}
    }
    // ...and its red frame around what's recorded.
    Variants {
        model: Quickshell.screens

        RecordingBorder {}
    }
    // ...and its webcam overlay, which is in the video.
    Variants {
        model: Quickshell.screens

        RecordingCamera {}
    }
    VolumeOSD {}
    BacklightOSD {}
    KbdBacklightOSD {}
    DisplayModeOSD {}
    DisplayModeMenu {}
    MicOSD {}
    DictationOSD {}
    Notifications {}
}
