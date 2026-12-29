/* Preloaded into quickshell or Firefox (see build.sh), next to a FreeType whose
   default LCD geometry is the QD-OLED triangle. Asks this process's fontconfig for
   subpixel text; fontconfig/conf.d/56-sichos-oled.conf keeps everything else
   grayscale. */
#define _GNU_SOURCE
#include <errno.h>
#include <fontconfig/fontconfig.h>
#include <stdlib.h>
#include <string.h>

__attribute__((constructor)) static void init(void) {
    const char *me = program_invocation_short_name;
    /* The shell starts every other app: none of them should inherit this. */
    if (!strcmp(me, "quickshell")) unsetenv("LD_PRELOAD");
    /* Firefox keeps it: its child processes, and a restart after an update, need it
       too. An app opened from Firefox inherits it, but does nothing below and so
       stays grayscale. Neither does a wrapper such as sh or timeout. */
    else if (strcmp(me, "firefox") && strcmp(me, "firefox-bin")) return;
    static const FcChar8 rules[] = "<?xml version=\"1.0\"?><fontconfig>"
        "<match target=\"pattern\"><edit name=\"rgba\" mode=\"assign\"><const>rgb</const></edit></match>"
        "<match target=\"font\"><edit name=\"rgba\" mode=\"assign\"><const>rgb</const></edit></match></fontconfig>";
    FcConfigParseAndLoadFromMemory(FcConfigGetCurrent(), rules, FcTrue);
}
