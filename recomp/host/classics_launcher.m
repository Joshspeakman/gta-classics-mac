/* GTA Classics launch window: one app for the natively recompiled Grand Theft Auto III, Vice City and San Andreas. The
 * look is the GTA III launch window's (gta3_launcher.m): Steam's library art under the chosen game's logo, the game's
 * menu amber, a row of tiles (Advanced Options, Saves, Game Files, Updates) and Quit / Play, with a card per game where
 * GTA III had its strip of Liberty City. Choosing a card changes the art; a game that isn't installed is dimmed.
 *
 * This is the app's own executable (Contents/MacOS/GTAClassics), a standalone program like the Homeworld port's
 * launcher: Play execv()s the chosen game's binary beside it (Contents/MacOS/GTA3, GTAVC, GTASA) in this same process,
 * so the app in the Dock is the game and macOS keeps Game Mode on. The game is told the choices in its environment:
 *   DS_NO_LAUNCHER=1                        the game's own launch window (gta3_launcher.m) is not shown again
 *   DS_DISPLAY=window|fullscreen, DS_NOTCH=around|below   main.m (the game's window)
 *   GTA_MODE=WxH                            runtime/win32/gta3_mode.c, d3d9.c (the video mode; "" = as set in the game)
 *   DSR_VSYNC=1|0                           main.m (the Metal layer)
 *   GTA_WIDESCREEN=1|0, GTA_WIDE_HUD=anchor|center   gta3_mode.c, d3d9.c (Hor+ 3D view, the HUD in its 4:3 shape; the
 *                                           games' own Widescreen setting follows and changes it)
 *   GTA_MODES=WxH,...                       d3d9.c (the display's shapes in the games' Resolution lists)
 *   GTA_DEPTH=32|16                         gta3_mode.c (the mode's colour depth; 16: the renderer's 16-bit look)
 *   GTA_MSAA=<samples>                      d3d8.inc (GTA III, Vice City), gta3_mode.c (San Andreas' Antialiasing)
 *   GTA_CONTROLS=classic|modern              gta3_mode.c (the controller's layout: the PS2's, or the Definitive Edition's)
 *   GTA_FPS=<n>                             gta3_mode.c (the frame limiter; above 30 the high-FPS fixes)
 *   GTA_LIGHTING=ps2|pc                     renderer.m, gta3_mode.c, d3d9.c (PS2 lighting and colour filter)
 *   DSR_ANISO=16|4|1                        renderer.m (anisotropic filtering of mipmapped textures; 1 off)
 *   DS_LOG_FILE=<data>/<BIN>.log            the game's log (stderr goes there too; over 5 MB it moves to <BIN>.old.log)
 * install.sh writes Contents/Resources/games.plist: each installed game's binary, executable, game and data folders
 * and the commit it was built from. The choices and the last game are kept in ~/Games/GTAClassics/launcher.plist.
 * Art: Contents/Resources/art/<gta3|vc|sa>/ (tools/gta_art.py, fetched at install time), else ~/Games/GTAClassics/art/
 * <id>/ or the game's data folder's art/; without it the titles are written.
 *
 * Dressed as the games are: the chosen game's Steam key art and full-size screenshots drifting and crossfading behind the
 * window (crossfading again when another card is chosen), the city's lights glowing and twinkling out of focus, the rain
 * of Liberty City, Vice City's neon, San Andreas' dust in the sun; its own logo; Steam's library capsule framed as the
 * box's panels are (white, a black rule) with the game's amber at its corners; Play's glow breathing. The menu's parts
 * (each line lit and not, the tabs, logo, the game's line, hints, the panel's rows) are each drawn once into a small
 * picture and placed every frame; hover, focus and the panel are eased amounts (in 70 ms, out 150), the highlight and
 * the city's underline are springs. Nothing is made on a frame that a frame can't afford: the first screen and pieces
 * before the window shows, the other cities' pieces in frames with time to spare, the screens and title cards off the
 * main thread. About 1 ms a frame: the display's rate (120 on ProMotion).
 * The home folder is $HOME's (tests point it elsewhere). A controller works the window too (the d-pad or left stick,
 * A, B, Start). Art also: scene-<n>.jpg (the store's screenshots at their original size; slide-<n>.jpg, the 1920x1080
 * copies of older folders, without them), portrait.jpg (the capsule).
 *
 * Development: GTAC_LAUNCHER_SHOT=<png> renders the window to an image and exits (GTAC_LAUNCHER_TIME=<s> the clock,
 * GTAC_LAUNCHER_TIMING=1 what a frame costs, or in the window frames a second) (GTAC_LAUNCHER_GAME=0/1/2 the chosen
 * card, also without a shot; GTAC_LAUNCHER_OPEN=1 the Advanced Options panel open (GTAC_LAUNCHER_ROW=<k> that row in focus), GTAC_LAUNCHER_HOVER=<code> an item lit);
 * GTAC_LAUNCHER_SETUP=<stage>|<pct>|<text> a setup state shown; GTAC_LAUNCHER_DROP=<path> as if dropped on the app; GTAC_LAUNCHER_PLAY=1 presses Play at once; GTAC_LAUNCHER_DRY=1 prints what Play would run instead of running it.
 * In the window with GTAC_LAUNCHER_TIMING=1: GTAC_LAUNCHER_HOVERDEMO=1 walks the pointer over it from inside (each line,
 * the tabs, changes of city, the panel; GTAC_LAUNCHER_HOVERSTEP=<s> between moves) and the log says each second's rate,
 * slow frames and stalls; GTAC_LAUNCHER_PIECES=1 logs each piece made. GTAC_LAUNCHER_FILM=<dir> writes the motion as
 * frames at 60 a second (no screen). */
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "crash_log.h"

static int g_theme;   /* the chosen game: its menus' colour (III's amber, Vice City's neon pink, San Andreas' blue) */
static NSColor *accent(void) { static const CGFloat c[3][3] = {{0.98, 0.70, 0.20}, {1.0, 0.38, 0.74}, {0.40, 0.64, 1.0}}; return [NSColor colorWithSRGBRed:c[g_theme][0] green:c[g_theme][1] blue:c[g_theme][2] alpha:1]; }
static NSColor *second(void) { static const CGFloat c[3][3] = {{0.96, 0.92, 0.82}, {0.30, 0.92, 1.0}, {0.62, 0.86, 0.42}}; return [NSColor colorWithSRGBRed:c[g_theme][0] green:c[g_theme][1] blue:c[g_theme][2] alpha:1]; }
static NSColor *text_c(void) { return [NSColor colorWithSRGBRed:0.97 green:0.95 blue:0.91 alpha:1]; }
static NSColor *dim(void) { return [NSColor colorWithSRGBRed:0.66 green:0.64 blue:0.60 alpha:1]; }
static NSColor *ink(void) { return [NSColor colorWithSRGBRed:0.03 green:0.04 blue:0.06 alpha:1]; }
static NSFont *heavy(CGFloat size) { return [NSFont fontWithName:@"Futura-CondensedExtraBold" size:size] ?: [NSFont systemFontOfSize:size weight:NSFontWeightHeavy]; }
static NSFont *body(CGFloat size, BOOL bold)
{ return [NSFont fontWithName:bold ? @"AvenirNext-DemiBold" : @"AvenirNext-Medium" size:size] ?: [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular]; }
static void on_main(dispatch_block_t b) { CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, b); CFRunLoopWakeUp(CFRunLoopGetMain()); }

// ---------------------------------------------------------------- the games
typedef struct {
    const char *id, *title, *city, *place, *bin, *exe, *dataDir, *folder, *userFiles;
    CGFloat heroX, heroY; CGFloat r, g, b;                    /* where the hero's crop sits; a colour when there is no art */
} GameDef;
static const GameDef GAMES[3] = {
    {"gta3", "Grand Theft Auto III", "LIBERTY CITY", "Liberty City", "GTA3", "gta3.exe", "GTA3Native", "GTAIII", "GTA3 User Files", 0.78, 0.3, 0.02, 0.21, 0.33},
    {"vc", "Grand Theft Auto: Vice City", "VICE CITY", "Vice City", "GTAVC", "gta-vc.exe", "GTAVCNative", "Grand Theft Auto Vice City", "GTA Vice City User Files", 0.62, 0.25, 0.45, 0.12, 0.10},
    {"sa", "Grand Theft Auto: San Andreas", "SAN ANDREAS", "San Andreas", "GTASA", "gta_sa.exe", "GTASANative", "GTA San Andreas", "GTA San Andreas User Files", 0.62, 0.2, 0.50, 0.44, 0.28},
};
enum { NGAMES = 3 };
static const char *YEAR[NGAMES] = {"2001", "2002", "2004"};
static const char *BLURB[NGAMES] = {   /* each game in a sentence */
    "Shot and left for dead after a bank job, a silent getaway driver works his way up through Liberty City's mobs.",
    "1986: fresh out of prison and robbed on his first deal, Tommy Vercetti sets out to take Vice City for himself.",
    "Carl Johnson comes home to Los Santos for his mother's funeral and is pulled back into a fight across a whole state."};
static const int GAMEBANANA[NGAMES] = {1445, 1431, 935};   /* GameBanana's game ids: the Mods window's browser */
/* classics_mods.m: the Mods window */
NSString *gcm_env(NSString *data);
void gcm_counts(NSString *data, NSUInteger *installed, NSUInteger *on);
void gcm_show(NSWindow *parent, NSString *title, NSString *gameTag, int gamebanana, NSString *data, NSString *userFiles, NSString *gameDir, void (^changed)(void));
void gcm_restore(NSString *disc);
/* classics_radio.m: the radio (each game's stations, from the player's copy) */
NSArray<NSDictionary *> *gcr_stations(int game, NSString *root);
void gcr_tune(int game, NSString *root, int station);
BOOL gcr_live(void);
void gcr_levels(float out[4]);
void gcr_fade_out(void);
int gcr_test(int game, NSString *root, double seconds);

@class GFont;
@interface GCGame : NSObject
@property const GameDef *def; @property BOOL installed;
@property BOOL dropin;                                        /* the downloaded app (setup/<bin>.json): Play sets an unset game up */
@property NSString *libDir;                                   /* the downloaded app: where setup put the game's library */
@property NSString *game, *data, *built, *binPath, *exePath;   /* the game's folder, its data folder, the commit it was built from */
@property NSImage *hero, *logo, *card, *portrait; @property NSArray<NSImage *> *scenes;   /* scenes: the backdrop's slides */
@property NSArray<NSImage *> *loads, *glows;                 /* the game's own loading screens (from the player's copy) and their blurred glows */
@property GFont *titleFont, *menuFont;                        /* the game's own fonts (font1, font2), from the player's copy */
@property NSArray<NSNumber *> *focus; @property NSImage *titleCard;   /* each screen's subject across it; loadsc0, the title card */
@property NSArray<NSDictionary *> *stations; @property NSInteger radioSel;   /* its radio stations (name, logo from its front end); the one tuned */
/* the downloaded app's setup, run here (the game's binary headless: setup/setup_ui.m) and shown in the window: nil (not set
 * up), searching, found, running, failed; its line, how far, the copy found; hasCopy: set up before, this version rebuilds it */
@property NSString *setupStage, *setupText, *setupFound, *setupVersion; @property double setupPct; @property NSTask *setupTask;
@property NSDate *setupBegan; @property BOOL hasCopy, setupCancelled; @property int setupMinutes;
@end
@implementation GCGame @end

// ---------------------------------------------------------------- settings tiles
@interface GCTile : NSObject
@property NSString *title; @property NSArray<NSDictionary *> *choices; @property NSInteger index;
@property (copy) void (^activate)(void);            /* a tile that runs something instead of cycling */
@property (copy) NSString *(^summary)(void);        /* a tile showing others' values (Advanced Options) */
@property (copy) NSDictionary *(^current)(void);    /* a tile whose label and note follow the chosen game */
@property BOOL wide;
@end
@implementation GCTile @end

// ---------------------------------------------------------------- the view
enum { HIT_NONE = -1, HIT_PLAY = 100, HIT_QUIT = 101, HIT_BACK = 102, HIT_CARD = 200, HIT_TILE = 300, HIT_ROW = 400, HIT_RADIO = 600 };   /* tiles, rows: + 10*k + 0 left / 1 value / 2 right */
enum { W = 960, H = 660 };

// ---------------------------------------------------------------- the games' own loading screens
/* Read from the player's own copy (nothing from the games is in the project): a RenderWare texture dictionary's
 * first texture, decoded to RGBA. The PC natives of III and Vice City (Direct3D 8) and San Andreas (Direct3D 9):
 * DXT1/3/5, 8- and 4-bit palettes, 8888/888/565/1555/4444. As tools/gta_txd.py, which lists and dumps them. */
static void rgb565(uint16_t v, uint8_t *o) { o[0] = (uint8_t)(((v >> 11) & 31) * 255 / 31); o[1] = (uint8_t)(((v >> 5) & 63) * 255 / 63); o[2] = (uint8_t)((v & 31) * 255 / 31); }
static BOOL dxt_decode(const uint8_t *d, size_t n, int w, int h, int kind, uint8_t *out)
{
    size_t need = (size_t)((w + 3) / 4) * ((h + 3) / 4) * (kind == 1 ? 8 : 16); if (n < need) return NO;
    for (int by = 0; by < h; by += 4) for (int bx = 0; bx < w; bx += 4) {
        uint8_t alpha[16]; BOOL has_a = NO;
        if (kind == 3) { uint64_t a = 0; memcpy(&a, d, 8); for (int i = 0; i < 16; i++) alpha[i] = (uint8_t)(((a >> (4 * i)) & 15) * 17); d += 8; has_a = YES; }
        else if (kind == 5) { uint8_t a0 = d[0], a1 = d[1], pal[8] = {a0, a1}; uint64_t bits = 0; memcpy(&bits, d + 2, 6);
            if (a0 > a1) for (int i = 0; i < 6; i++) pal[2 + i] = (uint8_t)(((6 - i) * a0 + (i + 1) * a1) / 7); else { for (int i = 0; i < 4; i++) pal[2 + i] = (uint8_t)(((4 - i) * a0 + (i + 1) * a1) / 5); pal[6] = 0; pal[7] = 255; }
            for (int i = 0; i < 16; i++) alpha[i] = pal[(bits >> (3 * i)) & 7]; d += 8; has_a = YES; }
        uint16_t c0 = (uint16_t)(d[0] | d[1] << 8), c1 = (uint16_t)(d[2] | d[3] << 8); uint32_t idx = (uint32_t)(d[4] | d[5] << 8 | d[6] << 16 | (uint32_t)d[7] << 24); d += 8;
        uint8_t c[4][4]; rgb565(c0, c[0]); rgb565(c1, c[1]); c[0][3] = c[1][3] = 255;
        BOOL four = c0 > c1 || kind != 1;
        for (int k = 0; k < 3; k++) { c[2][k] = (uint8_t)(four ? (2 * c[0][k] + c[1][k]) / 3 : (c[0][k] + c[1][k]) / 2); c[3][k] = (uint8_t)(four ? (c[0][k] + 2 * c[1][k]) / 3 : 0); }
        c[2][3] = 255; c[3][3] = four ? 255 : 0;
        for (int i = 0; i < 16; i++) { int x = bx + (i & 3), y = by + (i >> 2); if (x >= w || y >= h) continue;
            const uint8_t *px = c[(idx >> (2 * i)) & 3]; uint8_t *o = out + ((size_t)y * w + x) * 4; o[0] = px[0]; o[1] = px[1]; o[2] = px[2]; o[3] = has_a ? alpha[i] : px[3]; }
    }
    return YES;
}
static NSImage *txd_texture(NSString *path, NSString *want)   /* the texture named want (any case), or the first */
{
    NSData *file = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil]; const uint8_t *b = file.bytes; size_t n = file.length;
    if (n < 24) return nil;
    #define U32(o) ((uint32_t)b[(o)] | (uint32_t)b[(o) + 1] << 8 | (uint32_t)b[(o) + 2] << 16 | (uint32_t)b[(o) + 3] << 24)
    #define U16(o) ((uint16_t)(b[(o)] | b[(o) + 1] << 8))
    if (U32(0) != 0x16) return nil;
    size_t off = 12, end = MIN(n, 12 + (size_t)U32(4));
    while (off + 12 <= end) {                                             /* the dictionary's children: its struct, then each texture native */
        uint32_t kind = U32(off), size = U32(off + 4); size_t a = off + 12, e = MIN(end, a + size); off = e;
        if (kind != 0x15 || a + 12 > e || U32(a) != 0x01) continue;
        size_t st = a + 12; if (st + 88 > e) return nil;
        if (want) { char nm[33] = {0}; memcpy(nm, b + st + 8, 32); if ([@(nm) caseInsensitiveCompare:want] != NSOrderedSame) continue; }
        uint32_t plat = U32(st), rf = U32(st + 72); int w = U16(st + 80), h = U16(st + 82), kind4 = 0;
        if (plat == 8) kind4 = b[st + 87];
        else if (plat == 9) { uint32_t four = U32(st + 76); kind4 = four == 0x31545844 ? 1 : four == 0x33545844 ? 3 : four == 0x35545844 ? 5 : 0; }
        else return nil;
        if (w <= 0 || h <= 0 || w > 4096 || h > 4096) return nil;
        size_t p = st + 88; const uint8_t *pal = NULL; int npal = 0;
        if (rf & 0x2000) npal = 256; else if (rf & 0x4000) npal = 16;
        if (npal) { if (p + 4 * (size_t)npal > e) return nil; pal = b + p; p += 4 * (size_t)npal; }
        if (p + 4 > e) return nil; size_t lsize = U32(p); p += 4; if (p + lsize > e) lsize = e - p;
        NSMutableData *rgba = [NSMutableData dataWithLength:(size_t)w * h * 4]; uint8_t *o = rgba.mutableBytes; int fmt = rf & 0xF00;
        if (kind4) { if (!dxt_decode(b + p, lsize, w, h, kind4, o)) return nil; }
        else for (size_t i = 0; i < (size_t)w * h; i++) {
            uint8_t *q = o + 4 * i;
            if (pal) { size_t k = npal == 256 ? (i < lsize ? b[p + i] : 0) : (i / 2 < lsize ? (b[p + i / 2] >> (4 * (i & 1))) & 15 : 0); memcpy(q, pal + 4 * k, 4); }
            else if (fmt == 0x500 || fmt == 0x600) { if (4 * i + 3 >= lsize) break; q[0] = b[p + 4 * i + 2]; q[1] = b[p + 4 * i + 1]; q[2] = b[p + 4 * i]; q[3] = fmt == 0x500 ? b[p + 4 * i + 3] : 255; }
            else if (fmt == 0x400) { if (i >= lsize) break; q[0] = q[1] = q[2] = b[p + i]; q[3] = 255; }
            else { if (2 * i + 1 >= lsize) break; uint16_t v = U16(p + 2 * i);
                if (fmt == 0x200) { rgb565(v, q); q[3] = 255; }
                else if (fmt == 0x300) { q[3] = (uint8_t)(((v >> 12) & 15) * 17); q[0] = (uint8_t)(((v >> 8) & 15) * 17); q[1] = (uint8_t)(((v >> 4) & 15) * 17); q[2] = (uint8_t)((v & 15) * 17); }
                else { q[0] = (uint8_t)(((v >> 10) & 31) * 255 / 31); q[1] = (uint8_t)(((v >> 5) & 31) * 255 / 31); q[2] = (uint8_t)((v & 31) * 255 / 31); q[3] = (fmt == 0xA00 || (v >> 15)) ? 255 : 0; } }
        }
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGDataProviderRef dp = CGDataProviderCreateWithCFData((__bridge CFDataRef)rgba);
        CGImageRef im = CGImageCreate((size_t)w, (size_t)h, 8, 32, (size_t)w * 4, cs, (CGBitmapInfo)kCGImageAlphaLast, dp, NULL, false, kCGRenderingIntentDefault);
        CGDataProviderRelease(dp); CGColorSpaceRelease(cs); if (!im) return nil;
        NSImage *img = [[NSImage alloc] initWithCGImage:im size:NSMakeSize(w, h)]; CGImageRelease(im); return img;
    }
    #undef U32
    #undef U16
    return nil;
}
static NSImage *txd_first(NSString *path) { return txd_texture(path, nil); }
static NSString *find_ci_in(NSString *dir, NSString *name)
{
    for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) if ([f caseInsensitiveCompare:name] == NSOrderedSame) return [dir stringByAppendingPathComponent:f];
    return nil;
}
/* a loading screen in the shape the game shows it: the texture is drawn over a 4:3 screen, so its rows are
 * 480/height of a point tall; the black band some leave at the foot (where the game draws its loading bar) cut */
static NSImage *screen_shape(NSImage *img)
{
    CGImageRef cg = [img CGImageForProposedRect:NULL context:nil hints:nil]; if (!cg) return img;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    NSMutableData *buf = [NSMutableData dataWithLength:w * h * 4]; CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big); CGColorSpaceRelease(cs);
    if (!c) return img; CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg); CGContextRelease(c);
    const uint8_t *px = buf.bytes; size_t rows = h;
    while (rows > h / 2) {                                                /* (row 0 is the top) */
        const uint8_t *r = px + (rows - 1) * w * 4; size_t lit = 0;
        for (size_t x = 0; x < w; x++) if (MAX(r[4 * x], MAX(r[4 * x + 1], r[4 * x + 2])) > 24) lit++;
        if (lit > w / 50) break; rows--;
    }
    CGImageRef cut = rows < h ? CGImageCreateWithImageInRect(cg, CGRectMake(0, 0, w, rows)) : CGImageRetain(cg);
    NSImage *o = [[NSImage alloc] initWithCGImage:cut size:NSMakeSize(640, 480.0 * rows / h)]; CGImageRelease(cut); return o;
}
static NSArray<NSImage *> *loading_screens(NSString *game)   /* loadsc1.. (loadsc0 is the legal page), as the game has them */
{
    NSMutableArray *dirs = [NSMutableArray array];
    for (NSString *root in @[game ?: @""]) {
        NSString *t = find_ci_in(root, @"txd"), *m = find_ci_in(root, @"models"), *mt = m ? find_ci_in(m, @"txd") : nil;
        if (t) [dirs addObject:t]; if (mt) [dirs addObject:mt];
        if (!dirs.count) for (NSString *sub in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil]) {   /* (a folder holding the game's folder) */
            NSString *r2 = [root stringByAppendingPathComponent:sub]; NSString *t2 = find_ci_in(r2, @"txd"), *m2 = find_ci_in(r2, @"models"), *mt2 = m2 ? find_ci_in(m2, @"txd") : nil;
            if (t2) [dirs addObject:t2]; if (mt2) [dirs addObject:mt2]; if (dirs.count) break;
        }
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *d in dirs) {
        NSMutableSet *seen = [NSMutableSet set];
        for (int k = 1; k <= 30; k++) {
            NSString *f = find_ci_in(d, [NSString stringWithFormat:@"loadsc%d.txd", k]); NSImage *i = f ? txd_first(f) : nil; if (!i) continue;
            CGImageRef cg = [i CGImageForProposedRect:NULL context:nil hints:nil]; CFDataRef px = CGDataProviderCopyData(CGImageGetDataProvider(cg));
            uint64_t h = 1469598103934665603ull; const uint8_t *q = CFDataGetBytePtr(px); for (CFIndex j = 0; j < CFDataGetLength(px); j += 97) { h ^= q[j]; h *= 1099511628211ull; }   /* (the same picture under two names: once) */
            NSString *key = [NSString stringWithFormat:@"%llx", h]; CFRelease(px);
            if ([seen containsObject:key]) continue; [seen addObject:key]; [out addObject:screen_shape(i)];
        }
        if (out.count) break;
    }
    return out;
}
/* a game's own bitmap font (models/fonts.txd: font1 its titles, font2 its menus): 16 glyphs a row from ' ', each
 * glyph's width measured from its ink; drawn scaled evenly, tinted, with the games' black drop shadow */
@interface GFont : NSObject
@property NSImage *atlas; @property CGFloat cellW, cellH, atlasW, atlasH, kern; @property BOOL stems; @property NSMutableDictionary *tints, *cells;   /* stems: advance by the stems (a script's t and i) */   /* kern: how much a bad capital pair closes, of a cell */
@end
@implementation GFont { @public CGFloat lft[224], wid[224], adv[224]; }
@end
static GFont *game_font(NSString *game, NSString *which)
{
    NSString *m = find_ci_in(game ?: @"", @"models"); if (!m) for (NSString *sub in [NSFileManager.defaultManager contentsOfDirectoryAtPath:game error:nil]) { m = find_ci_in([game stringByAppendingPathComponent:sub], @"models"); if (m) break; }
    NSString *f = m ? find_ci_in(m, @"fonts.txd") : nil; NSImage *img = f ? txd_texture(f, which) : nil; if (!img) return nil;
    CGImageRef cg = [img CGImageForProposedRect:NULL context:nil hints:nil]; size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    NSMutableData *buf = [NSMutableData dataWithLength:w * h * 4]; CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big); CGColorSpaceRelease(cs);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg); CGContextRelease(c); const uint8_t *px = buf.bytes;
    GFont *gf = [GFont new]; gf.atlas = img; gf.atlasW = w; gf.atlasH = h; gf.cellW = w / 16.0;
    gf.cellH = (w == h && w == 1024) || ([game.lowercaseString containsString:@"gtaiii"] || [game.lowercaseString containsString:@"gta3"]) ? w / 12.8 : h / 13.0;   /* III: 32x40 cells; Vice City, San Andreas: 13 rows */
    for (int i = 0; i < 224; i++) {
        int col = i % 16, row = i / 16; size_t x0 = (size_t)(col * gf.cellW), x1 = (size_t)((col + 1) * gf.cellW), y0 = (size_t)(row * gf.cellH), y1 = MIN(h, (size_t)((row + 1) * gf.cellH));
        long lo = -1, hi = -1, hiLow = -1; size_t ymid = y0 + (y1 - y0) * 45 / 100;
        for (size_t x = x0; x < x1 && y0 < h; x++) for (size_t y = y0; y < y1; y++) if (px[(y * w + x) * 4 + 3] > 60) { if (lo < 0) lo = (long)x; hi = (long)x; if (y >= ymid) hiLow = (long)x; break; }
        for (size_t x = x0; x < x1 && y0 < h; x++) for (size_t y = ymid; y < y1; y++) if (px[(y * w + x) * 4 + 3] > 60) { if ((long)x > hiLow) hiLow = (long)x; break; }
        if (lo < 0) { gf->lft[i] = x0; gf->wid[i] = i == 0 ? gf.cellW * 0.38 : 0; gf->adv[i] = gf->wid[i]; }
        else { gf->lft[i] = lo; gf->wid[i] = hi - lo + 1; gf->adv[i] = hiLow >= lo ? hiLow - lo + 1 : gf->wid[i]; }   /* adv: to the stem's right (the lower half's ink), not a crossbar's overhang */
    }
    gf.tints = [NSMutableDictionary dictionary]; gf.cells = [NSMutableDictionary dictionary]; return gf;
}
static CGFloat kern_pair(uint8_t a, uint8_t b);
static NSData *font_bytes(NSString *str);
static BOOL font_gaps_ok(GFont *f, NSString *str, CGFloat track, NSString **why)   /* no two neighbours closer than 0.4 of the median gap */
{
    NSData *d = font_bytes(str); const uint8_t *b = d.bytes; NSMutableArray<NSNumber *> *gaps = [NSMutableArray array];
    for (NSUInteger i = 0; i + 1 < d.length; i++) { int a = b[i] - 32, c = b[i + 1] - 32; if (a <= 0 || c <= 0 || a >= 224 || c >= 224) continue;
        [gaps addObject:@(f.cellW * 0.06 - kern_pair(b[i], b[i + 1]) * f.kern * f.cellW + track * f.cellH / 20)]; }
    if (gaps.count < 2) return YES;
    NSArray *sorted = [gaps sortedArrayUsingSelector:@selector(compare:)]; double med = [sorted[sorted.count / 2] doubleValue], lo = [sorted.firstObject doubleValue];
    if (lo < 0.4 * med) { if (why) *why = [NSString stringWithFormat:@"%@: smallest gap %.2f, median %.2f", str, lo, med]; return NO; }
    return YES;
}
static CGFloat font_width(GFont *f, NSString *str, CGFloat size, CGFloat track);
static CGFloat font_draw(GFont *f, NSString *str, NSPoint p, CGFloat size, NSColor *c, CGFloat track, CGFloat shadow);
static BOOL font_word_gaps_ok(GFont *f, NSString *str, CGFloat size, CGFloat track, NSString **why)   /* rendered: each word's widest gap between inked columns */
{
    for (NSString *word in [str componentsSeparatedByString:@" "]) {
        if (word.length < 2) continue;
        int w = (int)ceil(font_width(f, word, size, track)) * 2 + 16, h = (int)ceil(size) * 2 + 8;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:w * 4 bitsPerPixel:32];
        rep.size = NSMakeSize(w / 2.0, h / 2.0);
        [NSGraphicsContext saveGraphicsState]; NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        CGContextRef cg = gc.CGContext; CGContextTranslateCTM(cg, 0, h); CGContextScaleCTM(cg, 2, -2);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
        font_draw(f, word, NSMakePoint(4, 2), size, NSColor.whiteColor, track, 0); [NSGraphicsContext restoreGraphicsState];
        const uint8_t *px = rep.bitmapData; int first = -1, run = 0; NSMutableArray<NSNumber *> *gaps = [NSMutableArray array];
        for (int x = 0; x < w; x++) { BOOL ink = NO; for (int y = 0; y < h && !ink; y++) ink = px[(y * w + x) * 4 + 3] > 80;
            if (ink) { if (first < 0) first = x; else if (run > 0) [gaps addObject:@(run / 2.0)]; run = 0; } else if (first >= 0) run++; }   /* (each run of empty columns between inked ones; joined letters leave none) */
        if (!gaps.count) continue;
        if (gaps.count == 1) { if ([gaps[0] doubleValue] > 0.20 * size) { if (why) *why = [NSString stringWithFormat:@"%@: one gap of %.1f pt inside the word", word, [gaps[0] doubleValue]]; return NO; } continue; }
        NSArray *so = [gaps sortedArrayUsingSelector:@selector(compare:)]; double med = [so[so.count / 2] doubleValue], widest = [so.lastObject doubleValue];
        if (widest > 1.8 * med + 0.05 * size) { if (why) *why = [NSString stringWithFormat:@"%@: a gap of %.1f pt inside the word, its median %.1f", word, widest, med]; return NO; }
    }
    return YES;
}
static NSImage *font_tint(GFont *f, NSColor *c)
{
    NSColor *s = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace]; NSString *key = [NSString stringWithFormat:@"%.3f,%.3f,%.3f,%.3f", s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent];
    NSImage *t = f.tints[key]; if (t) return t;
    /* drawn once into pixels (an image with a drawing handler runs it again at each draw: every glyph, every frame) */
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)f.atlasW pixelsHigh:(NSInteger)f.atlasH bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep; rep.size = NSMakeSize(f.atlasW, f.atlasH);
    [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    NSRect r = NSMakeRect(0, 0, f.atlasW, f.atlasH); [f.atlas drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1]; [s setFill]; NSRectFillUsingOperation(r, NSCompositingOperationSourceIn);
    [NSGraphicsContext restoreGraphicsState];
    t = [[NSImage alloc] initWithSize:r.size]; [t addRepresentation:rep];
    f.tints[key] = t; return t;
}
static CGFloat kern_pair(uint8_t a, uint8_t b)   /* the bitmap faces have no kerning: the worst capital pairs closed up (a fraction of a cell) */
{
    static const char *pairs[] = {"TA", "AT", "TO", "OT", "VA", "AV", "YA", "AY", "LT", "PA", "TY", "WA", "AW", "LY", "TC", "FA"};
    if (a < 'A' || a > 'Z' || b < 'A' || b > 'Z') return 0;          /* (capitals only: lower case is spaced by its own ink) */
    for (size_t i = 0; i < sizeof pairs / sizeof *pairs; i++) if (pairs[i][0] == a && pairs[i][1] == b) return 1;
    return 0;
}
/* the bytes the games' faces hold: printable ASCII and their own accented letters. Code page 1252's dashes, quotes and
 * ellipsis land on slots where the faces keep other glyphs (an em dash drew as an accented letter), so those become
 * the ASCII the faces have. */
static NSData *font_bytes(NSString *str)
{
    static NSDictionary<NSString *, NSString *> *plain; static dispatch_once_t once;
    dispatch_once(&once, ^{ plain = @{@"\u2014": @"-", @"\u2013": @"-", @"\u2018": @"'", @"\u2019": @"'", @"\u201C": @"\"", @"\u201D": @"\"", @"\u2026": @"...", @"\u00B7": @"-", @"\u2022": @"-"}; });
    NSMutableString *m = [str mutableCopy]; for (NSString *k in plain) [m replaceOccurrencesOfString:k withString:plain[k] options:0 range:NSMakeRange(0, m.length)];
    NSMutableData *d = [[m dataUsingEncoding:NSWindowsCP1252StringEncoding allowLossyConversion:YES] mutableCopy]; uint8_t *b = d.mutableBytes;
    for (NSUInteger i = 0; i < d.length; i++) if (b[i] >= 0x80 && b[i] < 0xA0) b[i] = '?';   /* (what's left of 1252's extras: never a stray glyph) */
    return d;
}
static CGFloat font_width(GFont *f, NSString *str, CGFloat size, CGFloat track)
{
    CGFloat k = size / f.cellH, x = 0; NSData *d = font_bytes(str);
    const uint8_t *b = d.bytes;
    for (NSUInteger i = 0; i < d.length; i++) { int idx = b[i] - 32; if (idx < 0 || idx >= 224) continue;
        x += (idx == 0 ? f.cellW * 0.38 : (f.stems ? f->adv[idx] : f->wid[idx]) + f.cellW * 0.06 - (i + 1 < d.length ? kern_pair(b[i], b[i + 1]) * f.kern * f.cellW : 0)) * k + track; }   /* (a space: only room; some fonts keep a glyph in its cell) */
    return x - track;
}
/* str at p (its top-left), size points tall; a black drop shadow first, as the games draw their text */
static CGFloat font_draw(GFont *f, NSString *str, NSPoint p, CGFloat size, NSColor *c, CGFloat track, CGFloat shadow)
{
    CGFloat k = size / f.cellH; NSData *d = font_bytes(str); const uint8_t *b = d.bytes;
    CGFloat al = c.alphaComponent; NSImage *ink = font_tint(f, [c colorWithAlphaComponent:1]), *dark = shadow > 0 ? font_tint(f, NSColor.blackColor) : nil;   /* (a tint per colour, made once; the fade is the draw's) */
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext; BOOL flipped = NSGraphicsContext.currentContext.isFlipped;
    for (int pass = shadow > 0 ? 0 : 1; pass < 2; pass++) {
        CGImageRef im = [(pass ? ink : dark) CGImageForProposedRect:NULL context:nil hints:nil]; if (!im) continue;
        CGFloat x = p.x + (pass ? 0 : shadow), y = p.y + (pass ? 0 : shadow);
        CGContextSaveGState(cg); CGContextSetInterpolationQuality(cg, kCGInterpolationHigh); CGContextSetAlpha(cg, pass ? al : 0.85 * al);
        for (NSUInteger i = 0; i < d.length; i++) {
            int idx = b[i] - 32; if (idx < 0 || idx >= 224) continue;
            if (idx == 0) { x += f.cellW * 0.38 * k + track; continue; }
            CGFloat gw = f->wid[idx];
            if (gw > 0) {   /* the glyph's cell (inset: no bleed from the cells around it) drawn straight from the tint's pixels: the whole sheet placed so the cell lands on the glyph's box, clipped to it */
                int row = idx / 16; CGRect S = CGRectMake(f->lft[idx] + 0.5, row * f.cellH + 1, gw - 1, f.cellH - 2), D = CGRectMake(x, y, gw * k, f.cellH * k);
                CGFloat x0 = floor(S.origin.x), y0 = floor(S.origin.y), x1 = MIN(f.atlasW, ceil(CGRectGetMaxX(S))), y1 = MIN(f.atlasH, ceil(CGRectGetMaxY(S)));   /* (the cell's own pixels: a high-quality draw filters only them) */
                NSString *ck = [NSString stringWithFormat:@"%p|%d", (void *)im, idx]; CGImageRef cell = (__bridge CGImageRef)f.cells[ck];
                if (!cell) { CGImageRef sub = CGImageCreateWithImageInRect(im, CGRectMake(x0, y0, x1 - x0, y1 - y0)); if (!sub) { x += gw * k; continue; } f.cells[ck] = (__bridge_transfer id)sub; cell = sub; }
                CGFloat sx = D.size.width / S.size.width, sy = D.size.height / S.size.height, rw = (x1 - x0) * sx, rh = (y1 - y0) * sy, rx = D.origin.x - (S.origin.x - x0) * sx, ry = D.origin.y - (S.origin.y - y0) * sy;
                CGContextSaveGState(cg); CGContextClipToRect(cg, D);
                if (flipped) { CGContextTranslateCTM(cg, rx, ry + rh); CGContextScaleCTM(cg, 1, -1); CGContextDrawImage(cg, CGRectMake(0, 0, rw, rh), cell); }
                else CGContextDrawImage(cg, CGRectMake(rx, D.origin.y - (y1 - CGRectGetMaxY(S)) * sy, rw, rh), cell);   /* (unflipped: y runs up) */
                CGContextRestoreGState(cg);
            }
            x += ((f.stems ? f->adv[idx] : gw) + f.cellW * 0.06 - (i + 1 < d.length ? kern_pair(b[i], b[i + 1]) * f.kern * f.cellW : 0)) * k + track;
        }
        CGContextRestoreGState(cg);
    }
    return font_width(f, str, size, track);
}
/* text as one picture (so a glow is drawn round the words, not round each glyph's box) */
static NSImage *offscreen(NSSize size, CGFloat scale, void (^draw)(void));
static NSImage *font_image(GFont *f, NSString *str, CGFloat size, NSColor *c, CGFloat track, CGFloat scale)   /* the words drawn once, at the window's scale */
{
    CGFloat w = ceil(font_width(f, str, size, track)) + 8, h = ceil(size) + 8;
    return offscreen(NSMakeSize(w, h), scale, ^{ font_draw(f, str, NSMakePoint(4, 4), size, c, track, 0); });
}
/* a picture with its glow (and a dark halo under it, if asked) drawn into it once: a blurred shadow is costly every
 * frame. Padded by pad on each side: draw it at the picture's place less pad. */
static NSImage *glow_baked(NSImage *src, NSColor *glow, CGFloat blur, CGFloat haloAlpha, CGFloat haloBlur, CGFloat pad, CGFloat scale)
{
    NSSize sz = NSMakeSize(src.size.width + 2 * pad, src.size.height + 2 * pad); NSRect at = NSMakeRect(pad, pad, src.size.width, src.size.height);
    return offscreen(sz, scale, ^{
        if (haloAlpha > 0) { NSShadow *dk = [NSShadow new]; dk.shadowColor = [NSColor colorWithWhite:0 alpha:haloAlpha]; dk.shadowBlurRadius = haloBlur; dk.shadowOffset = NSZeroSize;
            [NSGraphicsContext saveGraphicsState]; [dk set]; [src drawInRect:at fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:0.5 respectFlipped:YES hints:nil]; [NSGraphicsContext restoreGraphicsState]; }
        NSShadow *ng = [NSShadow new]; ng.shadowColor = glow; ng.shadowBlurRadius = blur; ng.shadowOffset = NSZeroSize;
        [NSGraphicsContext saveGraphicsState]; [ng set]; [src drawInRect:at fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil]; [NSGraphicsContext restoreGraphicsState];
    });
}
/* where the picture's subject sits across it (0..1): its columns weighted by their edges, on a small copy */
static double subject_x(NSImage *img)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:64 pixelsHigh:48 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:256 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [img drawInRect:NSMakeRect(0, 0, 64, 48) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1]; [NSGraphicsContext restoreGraphicsState];
    const uint8_t *p = rep.bitmapData; double sum = 0, wx = 0;
    for (int y = 0; y < 47; y++) for (int x = 0; x < 63; x++) {
        const uint8_t *a = p + y * 256 + x * 4, *r = a + 4, *d = a + 256;
        double la = a[0] + a[1] + a[2], e = fabs(la - (r[0] + r[1] + r[2])) + fabs(la - (d[0] + d[1] + d[2]));
        sum += e; wx += e * x;
    }
    return sum > 0 ? wx / sum / 63.0 : 0.5;
}
static NSImage *glow_of(NSImage *img)   /* a small, heavily blurred copy: the window's colour behind the loading screen */
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:192 pixelsHigh:144 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [img drawInRect:NSMakeRect(0, 0, 192, 144) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1]; [NSGraphicsContext restoreGraphicsState];
    CIImage *in = [[CIImage alloc] initWithBitmapImageRep:rep]; CGRect ext = in.extent;
    CIImage *bl = [[[in imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:14] imageByCroppingToRect:ext];
    static CIContext *cx; if (!cx) cx = [CIContext contextWithOptions:nil];
    CGImageRef out = [cx createCGImage:bl fromRect:ext]; if (!out) return nil;
    NSImage *o = [[NSImage alloc] initWithCGImage:out size:NSMakeSize(192, 144)]; CGImageRelease(out); return o;
}

static int frames_drawn;
@interface GCBackView : NSView @end                                  /* behind the launch view: its glow and art, as layers */
@implementation GCBackView
- (BOOL)isFlipped { return YES; }
@end
@interface GCLaunchView : NSView
@property NSArray<GCGame *> *games; @property NSInteger game;
@property NSArray<GCTile *> *tiles; @property NSInteger hover, pressed, focus;   /* focus: -1 the cards, else a tile */
@property NSArray<GCTile *> *rows; @property BOOL open; @property NSInteger rowFocus, rowTop;   /* the Advanced Options panel; its first row shown */
@property NSString *panelTitle, *panelCaption;   /* another panel (Crash Log): its title, a paragraph under its rows */
@property NSString *hint;
@property double t, switchT; @property NSInteger prevGame; @property NSMutableDictionary *cache;   /* the animation's clock; pictures drawn once */
@property NSPoint mouse; @property double barY, lastT, leaveT; @property BOOL leaving;     /* the pointer (parallax); the highlight's spring; Start's hand-off */
@property CALayer *glowL, *dimL, *artL;                                                    /* in the window: the glow and the art on the GPU, under this view */
- (void)pointerAt:(NSPoint)p; - (NSRect)tileRect:(NSInteger)k; - (NSRect)cardRect:(NSInteger)i; - (void)openPanel; - (void)closePanel; - (void)choose:(NSInteger)g;
@property (copy) void (^onPlay)(void); @property (copy) void (^onQuit)(void); @property (copy) void (^onChange)(void);
@property BOOL radioOn; @property double radioT, tuneT, radioScroll; @property (copy) void (^onRadio)(void);   /* the radio: on, when it went on or off, when tuned */
@property double frameDt, hintT, stepT; @property NSString *hintNow, *hintPrev; @property NSInteger stepK, stepDir;   /* this frame's step; the hint's change; a setting's step (its value slides in) */
@property NSPoint parS; @property (weak) id artShown, glowShown; @property NSMutableArray<dispatch_block_t> *warmQueue;   /* the parallax, smoothed; what the art layers hold now (set again only when it changes) */
@end

enum { C_ROWHOT = 1000, C_ROWFOC = 1100, C_PANEL = 1200, C_CARDSEL = 1210, C_MAX = 1220 };   /* eased amounts beyond the hit codes: a panel row under the pointer, in focus; the panel */
static BOOL shot_mode(void) { static int s = -1; if (s < 0) s = getenv("GTAC_LAUNCHER_SHOT") != NULL; return s; }
/* a critically damped spring (no overshoot, smooth from rest), stepped implicitly: steady at any frame time */
static void spring_step(double *x, double *v, double target, double dt, double w)
{
    double f = 1 + 2 * dt * w, oo = w * w, hoo = dt * oo, hhoo = dt * hoo, inv = 1 / (f + hhoo);
    double nx = (f * *x + dt * *v + hhoo * target) * inv, nv = (*v + hoo * (target - *x)) * inv; *x = nx; *v = nv;
}
@implementation GCLaunchView { double litV[C_MAX]; int litStamp[C_MAX]; double barH, barYv, barHv, ulX, ulXv, ulW, ulWv; NSInteger realGame; }   /* realGame: the city chosen (while the old one's lines go, self.game is that one's) */
/* a game's folder or the original disc dropped on the window: as if dropped on the app */
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)i { return NSDragOperationCopy; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)i
{
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *u in [i.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}]) [paths addObject:u.path];
    if (!paths.count) return NO;
    dispatch_async(dispatch_get_main_queue(), ^{ [(id<NSApplicationDelegate>)NSApp.delegate application:NSApp openFiles:paths]; });   /* (after the drop: it may show an alert) */
    return YES;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (GCGame *)chosen { return self.games[self.game]; }
/* the games' own front end: the logo, the three cities as tabs, a menu down the left over the game's screens */
/* the window: the game's loading screens bleeding off the top right, a menu down the left in the game's own type */
- (NSRect)cardRect:(NSInteger)i { return NSMakeRect(40 + i * 122, 166, 118, 34); }
- (NSRect)tileRect:(NSInteger)k { return NSMakeRect(28, 268 + k * 40, 380, 38); }
- (NSRect)playRect { return NSMakeRect(28, 216, 380, 48); }
- (NSRect)quitRect { return NSMakeRect(28, 268 + (CGFloat)self.tiles.count * 40 + 6, 380, 38); }
- (NSRect)infoRect { return NSMakeRect(W - 30 - 440, H - 148, 440, 120); }
/* rows of 60 points with their notes under them; more than seven: rows of 40, the note of the row in focus at the foot */
- (BOOL)compact { return self.rows.count > 7; }
- (BOOL)tight { return self.rows.count > 12; }   /* (the controls' rows too: smaller rows, so the panel stays above the buttons) */
- (CGFloat)pitch { return self.tight ? 31 : self.rows.count > 10 ? 37 : self.compact ? 40 : 60; }
- (NSInteger)visRows { return MIN((NSInteger)self.rows.count, 14); }   /* rows shown at once: more scroll (the wheel, or the focus moving) */
- (NSRect)panelRect { CGFloat h = 86 + self.pitch * (CGFloat)self.visRows + (self.compact ? 34 : 0) + (self.panelCaption.length ? 96 : 0); return NSMakeRect(130, MAX(30, 486 - h), 700, h); }
- (NSRect)rowRect:(NSInteger)k { NSRect p = self.panelRect; return NSMakeRect(p.origin.x + 30, p.origin.y + 70 + self.pitch * (k - self.rowTop), p.size.width - 60, self.pitch - 8); }
- (BOOL)rowShown:(NSInteger)k { return k >= self.rowTop && k < self.rowTop + self.visRows; }
- (void)scrollRowsTo:(NSInteger)top { self.rowTop = MAX(0, MIN(top, (NSInteger)self.rows.count - self.visRows)); self.needsDisplay = YES; }
- (void)showRow:(NSInteger)k { if (k < self.rowTop) [self scrollRowsTo:k]; else if (k >= self.rowTop + self.visRows) [self scrollRowsTo:k - self.visRows + 1]; }
- (NSRect)rowArrow:(NSInteger)k right:(BOOL)right { NSRect r = [self rowRect:k]; CGFloat a = self.tight ? 24 : 30; return NSMakeRect(right ? NSMaxX(r) - 34 : NSMaxX(r) - 330, r.origin.y + (self.tight ? 0 : 3), a, a); }
- (NSRect)rowValue:(NSInteger)k { NSRect r = [self rowRect:k]; return NSMakeRect(NSMaxX(r) - 300, r.origin.y + (self.tight ? 1 : 4), 262, self.tight ? 24 : 28); }
/* the tuner: where the game's line sits, while the radio is on: the stations' logos in a row, the one tuned large */
- (NSRect)tunerRect { return NSMakeRect(W - 470, H - 150, 440, 128); }
- (NSInteger)radioTile { for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) if ([self.tiles[k].title isEqual:@"Radio"]) return k; return -1; }
- (BOOL)radioShown { return self.radioOn && self.chosen.stations.count > 0 && !self.open; }
static double wrapd(double x, double n) { return n > 0 ? x - n * floor((x + n / 2) / n) : x; }   /* a dial: the row goes round */
- (double)logoOffset:(NSInteger)i { return wrapd((double)i - self.radioScroll, (double)self.chosen.stations.count); }
- (NSRect)logoRect:(NSInteger)i
{
    NSRect R = self.tunerRect; double d = [self logoOffset:i], ad = fabs(d);
    CGFloat sz = (CGFloat)(64 - 24 * MIN(1.0, ad)), cx = (CGFloat)(NSMidX(R) + d * 50 + (d < 0 ? -1 : 1) * 14 * MIN(1.0, ad));
    return NSMakeRect(cx - sz / 2, [self quitRect].origin.y + 19 - sz / 2, sz, sz);   /* (on the Quit line's centre) */
}
- (double)logoAlpha:(NSInteger)i { return MAX(0.0, 1 - pow(fabs([self logoOffset:i]) / 3.5, 1.6)); }   /* (gone by three and a half stations out) */
- (double)tunerIn   /* the tuner's share of the corner: 0 the game's line, 1 the tuner (eased, both ways) */
{
    double ra = MIN(1.0, (self.t - self.radioT) / 0.3), e = 1 - pow(1 - ra, 3);
    return self.radioShown ? e : (!self.radioOn && self.radioT > 0 ? 1 - e : 0);
}
- (void)retune
{
    GCGame *g = self.chosen; NSInteger gi = self.game;
    if (getenv("GTAC_LAUNCHER_SHOT")) return;   /* (a shot: no sound) */
    if (self.radioOn && g.stations.count) gcr_tune((int)gi, g.game, [g.stations[MIN((NSUInteger)g.radioSel, g.stations.count - 1)][@"index"] intValue]);
    else gcr_tune(-1, nil, -1);
}
- (void)tune:(NSInteger)dir
{
    GCGame *g = self.chosen; NSInteger n = (NSInteger)g.stations.count; if (!n) { NSBeep(); return; }
    if (!self.radioOn) { [self setRadio:YES]; return; }
    g.radioSel = (g.radioSel + dir + n) % n; self.tuneT = self.t; [self retune]; self.needsDisplay = YES; if (self.onRadio) self.onRadio();
}
- (void)setRadio:(BOOL)on
{
    if (on && !self.chosen.stations.count) { NSBeep(); return; }
    self.radioOn = on; self.radioT = self.tuneT = self.t; self.radioScroll = self.chosen.radioSel; [self retune]; self.needsDisplay = YES; if (self.onRadio) self.onRadio();
}
- (void)openPanel { self.open = YES; self.rowFocus = 0; self.rowTop = 0; self.hover = HIT_NONE; self.needsDisplay = YES; }
- (void)closePanel { self.open = NO; self.hover = HIT_NONE; self.needsDisplay = YES; }
- (void)choose:(NSInteger)g
{
    if (g == self.game) return; self.prevGame = self.game; self.switchT = self.t; self.game = g; self.needsDisplay = YES;
    if (self.radioOn) { self.radioScroll = self.chosen.radioSel; self.tuneT = self.t + 0.3; [self retune]; }   /* the radio follows the city: its station (the name after the change's peak) */
    if (self.onChange) self.onChange();
    [self warmGame:g panel:YES];                                          /* (its settings are loaded now: its panel's rows and values) */
}
- (NSInteger)hit:(NSPoint)p
{
    if (NSPointInRect(p, self.playRect)) return HIT_PLAY;
    if (NSPointInRect(p, self.quitRect)) return self.open ? HIT_BACK : HIT_QUIT;
    if (self.open) {
        for (NSInteger k = self.rowTop; k < self.rowTop + self.visRows; k++) {
            if (NSPointInRect(p, [self rowArrow:k right:NO])) return HIT_ROW + 10 * k;
            if (NSPointInRect(p, [self rowArrow:k right:YES])) return HIT_ROW + 10 * k + 2;
            if (NSPointInRect(p, [self rowRect:k])) return HIT_ROW + 10 * k + 1;
        }
        return NSPointInRect(p, self.panelRect) ? HIT_NONE : HIT_BACK;    /* a click outside the panel closes it */
    }
    for (NSInteger i = 0; i < NGAMES; i++) if (NSPointInRect(p, [self cardRect:i])) return HIT_CARD + i;
    if (self.radioShown) for (NSInteger i = 0; i < (NSInteger)self.chosen.stations.count; i++) if ([self logoAlpha:i] > 0.2 && NSPointInRect(p, NSInsetRect([self logoRect:i], -4, -4))) return HIT_RADIO + i;
    for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) if (NSPointInRect(p, [self tileRect:k])) return HIT_TILE + 10 * k + 1;
    return HIT_NONE;
}
- (void)updateTrackingAreas
{
    for (NSTrackingArea *t in self.trackingAreas) [self removeTrackingArea:t];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
}
- (void)mouseMoved:(NSEvent *)e { [self pointerAt:[self convertPoint:e.locationInWindow fromView:nil]]; }
- (void)scrollWheel:(NSEvent *)e   /* the panel's rows, when they don't all fit */
{
    if (!self.open || (NSInteger)self.rows.count <= self.visRows) { [super scrollWheel:e]; return; }
    static CGFloat acc; acc += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / self.pitch : e.scrollingDeltaY;
    NSInteger n = (NSInteger)acc; if (!n) return; acc -= n;
    [self scrollRowsTo:self.rowTop - n];
    [self pointerAt:[self convertPoint:e.locationInWindow fromView:nil]];
}
- (void)pointerAt:(NSPoint)p   /* the pointer selects the line it is on, as the games' menus do: the line stays lit when it moves off (no jump back across a gap) */
{
    self.mouse = p; NSInteger h = [self hit:p]; if (h == self.hover) return;
    self.hover = h; self.needsDisplay = YES;
    if (!self.open && h == HIT_PLAY) self.focus = -1;
    else if (!self.open && h >= HIT_TILE && h < HIT_ROW) self.focus = (h - HIT_TILE) / 10;
}
- (void)startPlay   /* Start: the menu slides away and the art pushes in, then the game (the hand-off: 0.45 s) */
{
    if (self.leaving || !self.onPlay) return;
    GCGame *g = self.chosen; if (!g.installed || getenv("GTAC_LAUNCHER_SHOT")) { self.onPlay(); return; }   /* (Set Up: at once) */
    if (self.radioOn) gcr_fade_out();   /* (the radio goes down with the hand-off) */
    self.leaving = YES; self.leaveT = self.t; __weak GCLaunchView *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ GCLaunchView *v = ws; if (v.onPlay) v.onPlay(); v.leaving = NO; v.needsDisplay = YES; });
}
- (void)mouseExited:(NSEvent *)e { self.hover = HIT_NONE; self.needsDisplay = YES; }
- (void)mouseDown:(NSEvent *)e
{
    NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]];
    if (h >= HIT_CARD && h < HIT_CARD + NGAMES && e.clickCount == 2) { [self choose:h - HIT_CARD]; self.pressed = HIT_NONE; [self startPlay]; return; }   /* double-click: play it */
    self.pressed = h; self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)e
{
    NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]], p = self.pressed; self.pressed = HIT_NONE; self.needsDisplay = YES;
    if (h != p || h == HIT_NONE) return;
    if (h == HIT_PLAY) { [self startPlay]; return; }
    if (h == HIT_QUIT) { if (self.onQuit) self.onQuit(); return; }
    if (h == HIT_BACK) { [self closePanel]; return; }
    if (h >= HIT_RADIO) { GCGame *g = self.chosen; NSInteger i = h - HIT_RADIO; if (i != g.radioSel && i < (NSInteger)g.stations.count) [self tune:i - g.radioSel]; return; }
    if (h >= HIT_ROW) { NSInteger k = (h - HIT_ROW) / 10; self.rowFocus = k; [self stepRow:k by:(h - HIT_ROW) % 10 == 0 ? -1 : 1]; return; }
    if (h >= HIT_TILE) { NSInteger k = (h - HIT_TILE) / 10; self.focus = k; [self activate:k]; return; }
    if (h >= HIT_CARD) { self.focus = -1; [self choose:h - HIT_CARD]; }
}
- (void)activate:(NSInteger)k
{
    if (k < 0 || k >= (NSInteger)self.tiles.count) return;
    GCTile *t = self.tiles[k]; if (t.activate) t.activate(); self.needsDisplay = YES;
}
- (void)stepRow:(NSInteger)k by:(NSInteger)dir
{
    GCTile *t = self.rows[k]; NSInteger n = (NSInteger)t.choices.count; t.index = (t.index + dir + n) % n;
    self.stepK = k; self.stepDir = dir; self.stepT = self.t;
    self.needsDisplay = YES; if (self.onChange) self.onChange();
}
- (void)keyDown:(NSEvent *)e
{
    if (self.open) {
        NSInteger rn = (NSInteger)self.rows.count;
        switch (e.keyCode) {
        case 0x24: case 0x4c: case 0x35: [self closePanel]; return;                          /* Return, Escape: back */
        case 0x7b: [self stepRow:self.rowFocus by:-1]; return;
        case 0x7c: [self stepRow:self.rowFocus by:1]; return;
        case 0x7e: self.hover = HIT_NONE; self.rowFocus = (self.rowFocus + rn - 1) % rn; [self showRow:self.rowFocus]; self.needsDisplay = YES; return;
        case 0x7d: case 0x30: self.hover = HIT_NONE; self.rowFocus = (self.rowFocus + 1) % rn; [self showRow:self.rowFocus]; self.needsDisplay = YES; return;
        }
        [super keyDown:e]; return;
    }
    NSInteger n = (NSInteger)self.tiles.count;
    switch (e.keyCode) {
    case 0x24: case 0x4c: if (self.focus >= 0) { [self activate:self.focus]; return; }        /* Return: the tile, else Play */
                          [self startPlay]; return;
    case 0x35: if (self.onQuit) self.onQuit(); return;                                       /* Escape */
    case 0x7b: if (self.focus >= 0 && self.focus == self.radioTile) { [self tune:-1]; return; }   /* left / right: the games (on the Radio line: the stations) */
               [self choose:(self.game + NGAMES - 1) % NGAMES]; return;
    case 0x7c: if (self.focus >= 0 && self.focus == self.radioTile) { [self tune:1]; return; }
               [self choose:(self.game + 1) % NGAMES]; return;
    case 0x7e: self.hover = HIT_NONE; self.focus = self.focus < 0 ? n - 1 : self.focus - 1; self.needsDisplay = YES; return;   /* up / down: the cards, then each tile (the keys take over from the pointer) */
    case 0x7d: case 0x30: self.hover = HIT_NONE; self.focus = self.focus + 1 >= n ? -1 : self.focus + 1; self.needsDisplay = YES; return;   /* also Tab */
    }
    [super keyDown:e];
}

static void draw_text(NSString *s, NSFont *f, NSColor *c, NSRect r, NSTextAlignment al, NSShadow *sh, CGFloat kern)
{
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = al; ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSMutableDictionary *a = [@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps, NSKernAttributeName: @(kern)} mutableCopy];
    if (sh) a[NSShadowAttributeName] = sh;
    [s drawInRect:r withAttributes:a];
}
static void fill_over(NSRect r) { NSRectFillUsingOperation(r, NSCompositingOperationSourceOver); }
/* an image filling a rectangle, aspect kept (cropped), focusX/focusY: where the crop sits (0 left/top .. 1 right/bottom) */
static void draw_fit(NSImage *img, NSRect r, CGFloat fraction)           /* aspect kept, inside r, left-aligned */
{
    CGFloat sc = MIN(r.size.width / img.size.width, r.size.height / img.size.height), w = img.size.width * sc, h = img.size.height * sc;
    [img drawInRect:NSMakeRect(r.origin.x, NSMidY(r) - h / 2, w, h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:fraction respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
}
/* the entrance: rows slide in one after another when the window opens or the city changes, and out on Start */
- (double)rowIn:(NSInteger)i
{
    if (self.leaving) return MAX(0.0, 1 - (self.t - self.leaveT - i * 0.03) / 0.22);
    double age = self.t - MAX(0.0, self.switchT); BOOL change = self.switchT > 0 && self.prevGame != realGame; double lead = change ? 0.30 : 0.10;   /* (a change of city: after its peak) */
    if (change && age < lead) return MAX(0.0, 1 - age / 0.12);          /* the old city's lines going (drawn in its own face: see drawFrame) */
    return MAX(0.0, MIN(1.0, (age - lead - i * 0.035) / 0.24));
}
- (double)enterIn:(NSInteger)i   /* the window's own entrance only (the cities' tabs stay while the city changes) */
{
    if (self.leaving) return MAX(0.0, 1 - (self.t - self.leaveT - i * 0.03) / 0.22);
    return MAX(0.0, MIN(1.0, (self.t - 0.10 - i * 0.035) / 0.24));
}
/* ---- hover, focus and the panel as eased amounts (0..1), stepped once a frame: nothing snaps ---- */
- (NSInteger)litLine   /* the menu line lit: the pointer's, else the one it (or the keys) chose last */
{
    if (self.open) return HIT_NONE; NSInteger h = self.hover;
    if (h == HIT_PLAY || h == HIT_QUIT || (h >= HIT_TILE && h < HIT_ROW)) return h;
    if (self.focus >= 0 && self.focus < (NSInteger)self.tiles.count) return HIT_TILE + 10 * self.focus + 1;
    return HIT_PLAY;
}
- (NSRect)lineRect:(NSInteger)c { return c == HIT_PLAY ? self.playRect : c == HIT_QUIT ? self.quitRect : c >= HIT_TILE && c < HIT_ROW ? [self tileRect:(c - HIT_TILE) / 10] : NSZeroRect; }
- (BOOL)litNow:(NSInteger)c
{
    NSInteger h = self.hover;
    if (c >= C_CARDSEL) return realGame == c - C_CARDSEL;
    if (c == C_PANEL) return self.open;
    if (c >= C_ROWFOC) return self.open && self.rowFocus == c - C_ROWFOC;
    if (c >= C_ROWHOT) { NSInteger k = c - C_ROWHOT; return self.open && h >= HIT_ROW + 10 * k && h <= HIT_ROW + 10 * k + 2; }
    if (c >= HIT_RADIO) return h == c && c - HIT_RADIO != self.chosen.radioSel;
    if (c >= HIT_ROW) return self.open && h == c;
    if (c >= HIT_CARD && c < HIT_CARD + NGAMES) return !self.open && h == c && c - HIT_CARD != realGame;
    return c == self.litLine;
}
- (CGFloat)amt:(NSInteger)c   /* in about 70 ms, out in 150 (smoothstepped) */
{
    if (c < 0 || c >= C_MAX) return 0; BOOL on = [self litNow:c]; if (shot_mode()) return on;
    if (litStamp[c] != frames_drawn) {
        if (litStamp[c] < frames_drawn - 1) litV[c] = c == C_PANEL ? litV[c] : 0;   /* (not drawn last frame: starts afresh) */
        litStamp[c] = frames_drawn; double dt = self.frameDt;
        litV[c] = on ? MIN(1.0, litV[c] + dt / 0.07) : MAX(0.0, litV[c] - dt / 0.15);
    }
    double v = litV[c]; return (CGFloat)(v * v * (3 - 2 * v));
}
/* ---- the still parts, each drawn once into a small picture at the window's scale and placed every frame: an entrance,
 * a hover or a change of setting costs a few small draws, never a redraw of the whole menu ---- */
- (NSImage *)piece:(NSString *)key size:(NSSize)sz draw:(void (^)(void))draw
{
    NSMutableDictionary *pc = self.cache[@"pieces"] ?: (self.cache[@"pieces"] = [NSMutableDictionary dictionary]);
    NSImage *i = pc[key]; if (i) return i;
    if (pc.count > 800) [pc removeAllObjects];
    double t0 = CACurrentMediaTime(); i = offscreen(sz, self.scale, draw); pc[key] = i; pieces_made++;
    if (getenv("GTAC_LAUNCHER_PIECES")) fprintf(stderr, "    piece %.1f ms %s\n", (CACurrentMediaTime() - t0) * 1000, key.UTF8String);
    return i;
}
static void place(NSImage *img, NSPoint at, CGFloat alpha)   /* a piece at its top-left, its own size */
{
    if (!img || alpha <= 0.002) return;
    [img drawInRect:NSMakeRect(at.x, at.y, img.size.width, img.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:MIN(1, alpha) respectFlipped:YES hints:nil];
}
static NSShadow *text_shadow(void) { NSShadow *sh = [NSShadow new]; sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.85]; sh.shadowOffset = NSMakeSize(0, -1); sh.shadowBlurRadius = 3; return sh; }
enum { LP = 28 };   /* room round a menu line's piece (Vice City's neon glow) */
/* a menu line as the games draw theirs: the words in the game's own menu face (else a heavy sans), lit in the game's
 * colour (Vice City's in neon), the value small on the right */
- (NSImage *)linePiece:(NSSize)rs title:(NSString *)title value:(NSString *)value lit:(BOOL)lit enabled:(BOOL)enabled size:(CGFloat)sz
{
    NSString *key = [NSString stringWithFormat:@"line|%d|%@|%@|%d%d|%.1f|%.0fx%.0f", g_theme, title, value, lit, enabled, sz, rs.width, rs.height];
    GFont *mf = self.chosen.menuFont; CGFloat sc = self.scale;
    return [self piece:key size:NSMakeSize(rs.width + 2 * LP, rs.height + 2 * LP) draw:^{
        NSRect r = NSMakeRect(LP, LP, rs.width, rs.height);
        NSColor *tc = !enabled ? dim() : lit ? (g_theme == 1 ? [NSColor colorWithSRGBRed:1 green:0.86 blue:0.95 alpha:1] : accent()) : text_c();
        if (mf && lit && g_theme == 1) {                                    /* Vice City: the lit line in neon (glowing round the words as one) */
            NSImage *ti = glow_baked(font_image(mf, title.uppercaseString, sz, tc, sz * 0.04, sc), [accent() colorWithAlphaComponent:0.9], 12, 0, 0, 24, sc);
            [ti drawInRect:NSMakeRect(r.origin.x + 14 - 24, NSMidY(r) - sz / 2 - 4 - 24, ti.size.width, ti.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        }
        else if (mf) font_draw(mf, title.uppercaseString, NSMakePoint(r.origin.x + 18, NSMidY(r) - sz / 2), sz, tc, sz * 0.04, MAX(1.5, sz * 0.07));
        else { NSShadow *sh = [NSShadow new]; sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.9]; sh.shadowBlurRadius = 2; sh.shadowOffset = NSMakeSize(0, -1.5);
               draw_text(title, heavy(sz), tc, NSMakeRect(r.origin.x + 18, NSMidY(r) - sz * 0.66, r.size.width - 150, sz * 1.35), NSTextAlignmentLeft, sh, 2.2); }
        CGFloat tw = mf ? font_width(mf, title.uppercaseString, sz, sz * 0.04) : 0;
        if (value.length) {   /* the value right-aligned in what the words leave, smaller if it must be */
            if (mf) { CGFloat room = MIN(160.0, r.size.width - 18 - tw - 20), vs = 15, vw = font_width(mf, value.uppercaseString, vs, 0.4); if (vw > room) { vs *= room / vw; vw = room; }
                      font_draw(mf, value.uppercaseString, NSMakePoint(NSMaxX(r) - 10 - vw, NSMidY(r) - vs / 2), vs, [text_c() colorWithAlphaComponent:lit ? 0.85 : 0.55], 0.4, 1); }
            else draw_text(value, body(12.5, lit), lit ? text_c() : dim(), NSMakeRect(NSMaxX(r) - 170, NSMidY(r) - 9, 160, 18), NSTextAlignmentRight, nil, 0.2);
        }
    }];
}
- (void)menuLine:(NSRect)r title:(NSString *)title value:(NSString *)value lit:(CGFloat)lit enabled:(BOOL)enabled size:(CGFloat)sz row:(NSInteger)row
{
    double in = [self rowIn:row]; if (in <= 0) return; double e = 1 - pow(1 - in, 3);
    CGFloat dx = (CGFloat)(-28 * (1 - e)), al = (CGFloat)e; NSPoint at = NSMakePoint(r.origin.x + dx - LP, r.origin.y - LP);
    place([self linePiece:r.size title:title value:value lit:NO enabled:enabled size:sz], at, al);   /* the line, then its lit look over it as far as it is lit (the same glyphs: a crossfade) */
    if (enabled && lit > 0.002) place([self linePiece:r.size title:title value:value lit:YES enabled:enabled size:sz], at, al * lit);
}
- (void)drawButton:(NSRect)r title:(NSString *)title code:(NSInteger)code primary:(BOOL)primary enabled:(BOOL)enabled
{
    CGFloat lit = enabled ? [self amt:code] : 0;
    if (primary) [self menuLine:r title:title value:@"" lit:lit enabled:enabled size:32 row:0];
    else [self menuLine:r title:title value:@"" lit:lit enabled:enabled size:22 row:(NSInteger)self.tiles.count + 1];
}
static void draw_arrow(NSRect r, BOOL right, NSColor *c)
{
    NSBezierPath *p = [NSBezierPath bezierPath]; CGFloat x0 = NSMidX(r) - 4, x1 = NSMidX(r) + 4, y0 = NSMidY(r) - 7, y1 = NSMidY(r) + 7, ym = NSMidY(r);
    if (right) { [p moveToPoint:NSMakePoint(x0, y0)]; [p lineToPoint:NSMakePoint(x1, ym)]; [p lineToPoint:NSMakePoint(x0, y1)]; }
    else { [p moveToPoint:NSMakePoint(x1, y0)]; [p lineToPoint:NSMakePoint(x0, ym)]; [p lineToPoint:NSMakePoint(x1, y1)]; }
    p.lineWidth = 2.5; p.lineCapStyle = NSLineCapStyleSquare; p.lineJoinStyle = NSLineJoinStyleMiter;
    [c setStroke]; [p stroke];
}
- (CGFloat)cardNameWidth:(NSInteger)i   /* (the name's width on its tab: the underline's) */
{
    GCGame *g = self.games[i]; NSRect r = [self cardRect:i]; NSString *name = i == 1 ? @"Vice City" : i == 2 ? @"San Andreas" : @"Liberty City";
    if (!g.titleFont) return r.size.width - 28;
    CGFloat tr = i == 1 ? -0.06 * 21 : 0.5; return MIN(font_width(g.titleFont, name, 21, tr), r.size.width - 6);
}
- (void)drawCard:(NSInteger)i shadow:(NSShadow *)sh   /* a city's tab, in that city's own title face; lifted and brightened as the pointer comes on */
{
    GCGame *g = self.games[i]; NSRect r = [self cardRect:i];
    CGFloat al = (CGFloat)(1 - pow(1 - [self enterIn:0], 3)); if (al <= 0) return;
    CGFloat hot = [self amt:HIT_CARD + i], sel = [self amt:C_CARDSEL + i]; r = NSOffsetRect(r, 0, -2 * hot);
    NSString *name = i == 1 ? @"Vice City" : i == 2 ? @"San Andreas" : @"Liberty City";
    NSImage *(^nameIn)(NSColor *, NSString *) = ^NSImage *(NSColor *c, NSString *tag) {
        return [self piece:[NSString stringWithFormat:@"card|%ld|%@", (long)i, tag] size:NSMakeSize(r.size.width + 16, r.size.height + 16) draw:^{
            NSRect q = NSMakeRect(8, 8, r.size.width, r.size.height);
            if (g.titleFont) { CGFloat tr = i == 1 ? -0.06 * 21 : 0.5, sz = 21, w = font_width(g.titleFont, name, sz, tr); if (w > q.size.width - 6) { sz *= (q.size.width - 6) / w; w = q.size.width - 6; }
                               font_draw(g.titleFont, name, NSMakePoint(NSMidX(q) - w / 2, q.origin.y + 6), sz, c, tr, 1.5); }
            else draw_text(@(g.def->city), heavy(15), c, NSMakeRect(q.origin.x, q.origin.y + 6, q.size.width, 20), NSTextAlignmentCenter, text_shadow(), 2.2);
        }];
    };
    NSPoint at = NSMakePoint(r.origin.x - 8, r.origin.y - 8); CGFloat lit = MAX(sel, 0.9f * hot);
    place(nameIn(g.installed ? text_c() : dim(), g.installed ? @"t" : @"d"), at, 0.45f * al * (1 - lit));   /* resting, then lit over it */
    place(nameIn(text_c(), @"t"), at, al * lit);
}
- (NSString *)tileValue:(NSInteger)k
{
    GCTile *t = self.tiles[k]; NSDictionary *c = t.current ? t.current() : t.choices[t.index];
    NSString *all = t.summary ? t.summary() : c[@"label"]; NSRange dot = [all rangeOfString:@" · "];
    return dot.location == NSNotFound ? all : [all substringToIndex:dot.location];
}
- (CGFloat)tileSize { return self.game == 0 ? 19 : 22; }   /* (III's face is wide: a size down, so each row keeps its value) */
- (void)drawTile:(NSInteger)k shadow:(NSShadow *)sh
{
    GCTile *t = self.tiles[k]; BOOL on = !(t.current && [t.current()[@"off"] boolValue]);   /* (what can't work yet, the game not set up: dimmed) */
    [self menuLine:[self tileRect:k] title:t.title value:[self tileValue:k] lit:[self amt:HIT_TILE + 10 * k + 1] enabled:on size:self.tileSize row:k + 1];
}
- (void)drawPanelRow:(NSInteger)k alpha:(CGFloat)pa lift:(CGFloat)lift   /* a row of the panel: its band, title, arrows, value and note */
{
    GFont *mf = self.chosen.menuFont; BOOL tight = self.tight, compact = self.compact; NSInteger nr = (NSInteger)self.rows.count; const CGFloat RP = 12;
    GCTile *t = self.rows[k]; NSRect r0 = [self rowRect:k], r = NSOffsetRect(r0, 0, lift); NSDictionary *c = t.choices[t.index]; NSString *note = compact ? @"" : c[@"note"] ?: @"";
    CGFloat hot = [self amt:C_ROWHOT + k], foc = [self amt:C_ROWFOC + k];
    if (hot > 0.002 || foc > 0.002) { [[accent() colorWithAlphaComponent:MAX(0.08 * hot, 0.16 * foc) * pa] setFill]; fill_over(NSInsetRect(r, -10, -2));   /* the game's highlight band */
                                      [[accent() colorWithAlphaComponent:foc * pa] setFill]; fill_over(NSMakeRect(r.origin.x - 10, r.origin.y - 2, 4, r.size.height + 4)); }
    NSPoint at = NSMakePoint(r.origin.x - RP, r.origin.y - RP); BOOL last = k + 1 >= MIN(nr, self.rowTop + self.visRows);
    place([self piece:[NSString stringWithFormat:@"prow|%d|%@|%d%d%d|%.0fx%.0f", g_theme, note, tight, compact, last, r0.size.width, r0.size.height] size:NSMakeSize(r0.size.width + 2 * RP, r0.size.height + 2 * RP) draw:^{
        NSPoint o = NSMakePoint(RP - r0.origin.x, RP - r0.origin.y);   /* (the row's own rectangles, moved into the piece) */
        draw_arrow(NSOffsetRect([self rowArrow:k right:NO], o.x, o.y), NO, accent()); draw_arrow(NSOffsetRect([self rowArrow:k right:YES], o.x, o.y), YES, accent());
        if (!compact) draw_text(note, body(12, NO), dim(), NSMakeRect(RP + 6, RP + 32, r0.size.width - 12, 18), NSTextAlignmentRight, nil, 0);
        if (!last) { [[text_c() colorWithAlphaComponent:0.1] setFill]; fill_over(NSMakeRect(RP, RP + r0.size.height + 4, r0.size.width, 1)); }
    }], at, pa);
    NSImage *(^title)(BOOL) = ^NSImage *(BOOL lit) {
        return [self piece:[NSString stringWithFormat:@"ptitle|%d|%@|%d%d", g_theme, t.title, tight, lit] size:NSMakeSize(320 + 2 * RP, r0.size.height + 2 * RP) draw:^{
            NSColor *tc = lit ? accent() : text_c();
            if (mf) font_draw(mf, t.title.uppercaseString, NSMakePoint(RP + 6, RP + (tight ? 3 : 5)), tight ? 17 : 20, tc, 0.6, 1.2);
            else draw_text(t.title.uppercaseString, heavy(tight ? 17 : 21), tc, NSMakeRect(RP + 6, RP + (tight ? 2 : 4), 260, tight ? 24 : 28), NSTextAlignmentLeft, text_shadow(), 2.5);
        }];
    };
    place(title(NO), at, pa); place(title(YES), at, pa * MAX(hot, foc));
    for (int side = 0; side < 2; side++) { CGFloat la = [self amt:HIT_ROW + 10 * k + 2 * side];
        if (la > 0.002) draw_arrow(NSOffsetRect([self rowArrow:k right:side], 0, lift), side, [NSColor colorWithWhite:1 alpha:la * pa]); }
    NSRect rv = NSOffsetRect([self rowValue:k], 0, lift);
    NSImage *(^value)(BOOL) = ^NSImage *(BOOL white) {
        return [self piece:[NSString stringWithFormat:@"pval|%@|%d%d", c[@"label"], tight, white] size:NSMakeSize(rv.size.width + 12, rv.size.height + 12) draw:^{
            draw_text(c[@"label"], body(tight ? 16 : 18, YES), white ? NSColor.whiteColor : text_c(), NSMakeRect(6, 6, rv.size.width, rv.size.height), NSTextAlignmentCenter, text_shadow(), 0.3); }];
    };
    double sp = k == self.stepK && self.stepT > 0 ? MIN(1.0, (self.t - self.stepT) / 0.16) : 1, se = 1 - pow(1 - sp, 3);   /* a step: the new value slides in from its side */
    NSPoint vat = NSMakePoint(rv.origin.x - 6 + (CGFloat)(self.stepDir * 14 * (1 - se)), rv.origin.y - 6);
    CGFloat va = pa * (CGFloat)(0.25 + 0.75 * se), vw = [self amt:HIT_ROW + 10 * k + 1];
    place(value(NO), vat, va); place(value(YES), vat, va * vw);
}
- (void)drawPanel:(CGFloat)pa                                         /* Advanced Options: a panel over the window, a row per setting (rising as it fades in) */
{
    [[NSColor colorWithWhite:0 alpha:0.66 * pa] setFill]; fill_over(NSMakeRect(0, 0, W, H - 90));   /* the scrim: the whole window, its foot fading under the buttons */
    [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0 alpha:0.66 * pa] endingColor:[NSColor colorWithWhite:0 alpha:0.2 * pa]] drawInRect:NSMakeRect(0, H - 90, W, 90) angle:90];
    NSRect p = self.panelRect; GFont *mf = self.chosen.menuFont; BOOL compact = self.compact; NSInteger nr = (NSInteger)self.rows.count;
    CGFloat lift = (CGFloat)(14 * pow(1 - pa, 2)); const CGFloat PP = 50;
    NSString *forPlace = [NSString stringWithFormat:@"FOR %s", self.games[self.game].def->place].uppercaseString;
    NSRect pp = NSOffsetRect(p, 0, lift);
    {   /* its shadow (drawn once, at half scale: soft anyway), the panel, the game's menu title bar */
        NSString *sk = [NSString stringWithFormat:@"panelShadow|%.0fx%.0f", p.size.width, p.size.height];
        NSImage *shd = self.cache[sk] ?: (self.cache[sk] = offscreen(NSMakeSize(p.size.width + 2 * PP, p.size.height + 2 * PP), 0.5, ^{
            NSShadow *glow = [NSShadow new]; glow.shadowColor = [NSColor colorWithWhite:0 alpha:0.9]; glow.shadowBlurRadius = 15; glow.shadowOffset = NSMakeSize(0, -4);   /* (in the half-scale bitmap's own pixels: 30 and 8 points) */
            [NSGraphicsContext saveGraphicsState]; [glow set]; [NSColor.blackColor setFill]; NSRectFill(NSMakeRect(PP, PP, p.size.width, p.size.height)); [NSGraphicsContext restoreGraphicsState]; }));
        [shd drawInRect:NSInsetRect(pp, -PP, -PP) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:pa respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
        [[NSColor colorWithSRGBRed:0.05 green:0.05 blue:0.06 alpha:0.98 * pa] setFill]; fill_over(pp);
        [[accent() colorWithAlphaComponent:pa] setFill]; fill_over(NSMakeRect(pp.origin.x, pp.origin.y, pp.size.width, 50));
    }
    NSString *ttl = self.panelTitle ?: @"ADVANCED OPTIONS";
    place([self piece:[NSString stringWithFormat:@"panelTitle|%d|%@|%.0f|%@", g_theme, forPlace, p.size.width, ttl] size:NSMakeSize(p.size.width + 2 * PP, 50 + 2 * PP) draw:^{
        NSRect q = NSMakeRect(PP, PP, p.size.width, 50);
        if (mf) { font_draw(mf, forPlace, NSMakePoint(q.origin.x + 30, q.origin.y + 18), 15, [ink() colorWithAlphaComponent:0.7], 0.6, 0);
                  CGFloat hw = font_width(mf, ttl, 30, 1); font_draw(mf, ttl, NSMakePoint(NSMaxX(q) - 30 - hw, q.origin.y + 10), 30, ink(), 1, 0); }
        else { draw_text(forPlace, heavy(14), [ink() colorWithAlphaComponent:0.7], NSMakeRect(q.origin.x + 30, q.origin.y + 18, 300, 20), NSTextAlignmentLeft, nil, 2.5);
               draw_text(ttl, heavy(30), ink(), NSMakeRect(q.origin.x + 30, q.origin.y + 6, q.size.width - 60, 40), NSTextAlignmentRight, nil, 3); }
    }], NSMakePoint(p.origin.x - PP, p.origin.y - PP + lift), pa);
    for (NSInteger k = self.rowTop; k < self.rowTop + self.visRows; k++) [self drawPanelRow:k alpha:pa lift:lift];
    if (self.panelCaption.length && nr) { NSRect last = [self rowRect:nr - 1];   /* a paragraph under the rows (Crash Log) */
        [self.panelCaption drawWithRect:NSMakeRect(last.origin.x + 6, NSMaxY(last) + 14 + lift, last.size.width - 12, 84) options:NSStringDrawingUsesLineFragmentOrigin
                             attributes:@{NSFontAttributeName: body(14, NO), NSForegroundColorAttributeName: [NSColor colorWithWhite:0.92 alpha:pa]}]; }
    for (int end = 0; end < 2; end++) {   /* more rows above or below: a small arrow at that end */
        if (end ? self.rowTop + self.visRows >= nr : self.rowTop <= 0) continue;
        CGFloat cx = NSMidX(p), y = end ? NSMaxY([self rowRect:self.rowTop + self.visRows - 1]) + 5 + lift : [self rowRect:self.rowTop].origin.y - 9 + lift;
        NSBezierPath *tri = [NSBezierPath bezierPath];
        [tri moveToPoint:NSMakePoint(cx - 9, end ? y : y + 6)]; [tri lineToPoint:NSMakePoint(cx + 9, end ? y : y + 6)]; [tri lineToPoint:NSMakePoint(cx, end ? y + 6 : y)]; [tri closePath];
        [[accent() colorWithAlphaComponent:0.85 * pa] setFill]; [tri fill];
    }
    if (compact) {   /* the note of the row the pointer is on, else the one in focus */
        NSInteger k = self.hover >= HIT_ROW && self.hover < HIT_ROW + 10 * nr ? (self.hover - HIT_ROW) / 10 : self.rowFocus;
        if (k >= 0 && k < nr) {
            GCTile *t = self.rows[k]; NSString *note = t.choices[t.index][@"note"] ?: @"";
            place([self piece:[@"pnote|" stringByAppendingString:note] size:NSMakeSize(p.size.width - 60, 22) draw:^{
                draw_text(note, body(13, NO), dim(), NSMakeRect(0, 1, p.size.width - 60, 20), NSTextAlignmentCenter, nil, 0); }], NSMakePoint(p.origin.x + 30, NSMaxY(p) - 41 + lift), pa);
        }
    }
}
static NSString *state_label(GCGame *g)
{
    if (g.installed) return @"READY  ·  NATIVE FOR APPLE SILICON  ·  METAL";
    if (!g.dropin) return @"NOT INSTALLED";
    if ([g.setupStage isEqual:@"searching"]) return @"SEARCHING FOR YOUR COPY";
    if ([g.setupStage isEqual:@"found"]) return [@"FOUND  ·  " stringByAppendingString:(g.setupVersion.length ? g.setupVersion : @"YOUR COPY").uppercaseString];
    if ([g.setupStage isEqual:@"running"]) return @"SETTING UP";
    if ([g.setupStage isEqual:@"failed"]) return @"SETUP DIDN'T FINISH";
    return g.hasCopy ? @"NEEDS A REBUILD" : @"NOT SET UP";
}
static NSString *play_title(GCGame *g)
{
    if (g.installed || !g.dropin) return @"Start Game";
    if ([g.setupStage isEqual:@"running"]) return @"Setting Up";
    if ([g.setupStage isEqual:@"searching"]) return @"Searching";
    return g.hasCopy && !g.setupStage ? @"Rebuild" : @"Set Up";
}
static NSString *setup_line(GCGame *g)   /* the game's line while it isn't set up */
{
    NSString *s = g.setupStage, *name = @(g.def->title);
    if ([s isEqual:@"searching"]) return @"Looking in Steam, CrossOver and GOG folders, your home folder and other disks…";
    if ([s isEqual:@"found"]) {
        NSString *f = g.setupFound.lowercaseString ?: @"", *where = [f containsString:@"/steamapps/"] ? @"your Steam library" : [f containsString:@".app/"] ? @"Steam's copy of the game"
            : [f containsString:@"/crossover/"] ? @"CrossOver" : [@"“" stringByAppendingFormat:@"%@”", g.setupFound.lastPathComponent ?: @"your folder"];
        return [NSString stringWithFormat:@"Found in %@. Set Up builds it for this Mac: about %d minutes. Your files aren't changed.", where, g.setupMinutes ?: 8];
    }
    if ([s isEqual:@"running"]) return g.setupText.length ? g.setupText : @"Getting ready…";
    if ([s isEqual:@"failed"]) return g.setupText.length ? g.setupText : @"Setup stopped. Set Up tries again, picking up where it stopped.";
    if (g.hasCopy) return [NSString stringWithFormat:@"This version of the app builds your copy of %@ again (about %d minutes). Your saves are kept.", name, g.setupMinutes ?: 8];
    return [NSString stringWithFormat:@"Not set up yet. Set Up finds your Steam copy (or drop its folder here) and builds it for this Mac."];
}
- (NSString *)cardHint:(NSInteger)i
{
    GCGame *g = self.games[i];
    if (!g.installed && g.dropin) return [NSString stringWithFormat:@"%s isn't set up yet: Set Up builds it from your own copy", g.def->place];
    if (!g.installed) return [NSString stringWithFormat:@"%s isn't installed: ./install.sh --games %s", g.def->place, g.def->id];
    return [NSString stringWithFormat:@"%s · double-click or Return to play", g.def->title];
}
- (NSString *)currentHint
{
    if (self.open) return @"←/→ change  ·  ↑/↓ move  ·  Return or Esc goes back";
    if (self.hover >= HIT_CARD && self.hover < HIT_CARD + NGAMES) return [self cardHint:self.hover - HIT_CARD];
    NSInteger k = -1;
    if (self.hover >= HIT_TILE && self.hover < HIT_ROW) k = (self.hover - HIT_TILE) / 10; else if (self.hover == HIT_NONE && self.focus >= 0) k = self.focus;
    if (k >= 0 && k < (NSInteger)self.tiles.count) { GCTile *t = self.tiles[k]; return (t.current ? t.current() : t.choices[t.index])[@"note"]; }
    if (self.hover == HIT_PLAY && !self.chosen.installed) return [self cardHint:self.game];
    return self.hint;
}
/* ---- the moving part (see the top of the file) ---- */
static double hash01(double x) { double s = sin(x * 12.9898) * 43758.5453; return s - floor(s); }
static NSImage *offscreen(NSSize size, CGFloat scale, void (^draw)(void))
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)ceil(size.width * scale) pixelsHigh:(NSInteger)ceil(size.height * scale)
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep;
    rep.size = size;
    CGContextRef cg = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep].CGContext;
    [NSGraphicsContext saveGraphicsState];
    CGContextTranslateCTM(cg, 0, size.height); CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    NSImage *img = [[NSImage alloc] initWithSize:size]; [img addRepresentation:rep];
    return img;
}
static NSImage *ready(NSImage *img, CGFloat maxw)   /* decoded once, at most maxw pixels wide (its pixels, not its points) */
{
    if (!img || img.size.width < 16) return nil;
    NSSize s = img.size; NSInteger pw = 0, ph = 0;
    for (NSImageRep *r in img.representations) if (r.pixelsWide > pw) { pw = r.pixelsWide; ph = r.pixelsHigh; }
    if (pw > 0 && ph > 0) s = NSMakeSize(pw, ph);
    CGFloat k = MIN(1.0, maxw / s.width); NSSize o = NSMakeSize(round(s.width * k), round(s.height * k));
    return offscreen(o, 1, ^{ [img drawInRect:NSMakeRect(0, 0, o.width, o.height) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}]; });
}
static void draw_fill_z(NSImage *img, NSRect r, CGFloat alpha, CGFloat z, CGFloat fx, CGFloat fy, NSImageInterpolation q)
{
    if (!img) return; NSSize s = img.size; if (s.width <= 0 || s.height <= 0) return;
    CGFloat k = MAX(r.size.width / s.width, r.size.height / s.height) * z, w = r.size.width / k, h = r.size.height / k;
    [img drawInRect:r fromRect:NSMakeRect((s.width - w) * fx, (s.height - h) * (1 - fy), w, h) operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:@{NSImageHintInterpolation: @(q)}];
}
- (CGFloat)scale { return self.window ? self.window.backingScaleFactor : 2; }
- (NSImage *)sprite:(NSString *)key colors:(NSArray<NSColor *> *)cols
{
    NSImage *c = self.cache[key]; if (c) return c;
    c = offscreen(NSMakeSize(128, 128), 1, ^{ [[[NSGradient alloc] initWithColors:cols] drawFromCenter:NSMakePoint(64, 64) radius:0 toCenter:NSMakePoint(64, 64) radius:64 options:0]; });
    self.cache[key] = c; return c;
}
static void draw_sprite_op(NSImage *img, NSPoint c, CGFloat rx, CGFloat ry, CGFloat alpha, NSCompositingOperation op)
{
    if (alpha <= 0.002) return;
    [img drawInRect:NSMakeRect(c.x - rx, c.y - ry, 2 * rx, 2 * ry) fromRect:NSZeroRect operation:op fraction:MIN(1, alpha) respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
}
static void draw_sprite(NSImage *img, NSPoint c, CGFloat rx, CGFloat ry, CGFloat alpha)
{
    if (alpha <= 0.002) return;
    [img drawInRect:NSMakeRect(c.x - rx, c.y - ry, 2 * rx, 2 * ry) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:MIN(1, alpha) respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
}
- (void)backdrop:(GCGame *)g alpha:(CGFloat)alpha clock:(double)tt
{
    NSArray<NSImage *> *sc = g.scenes; NSUInteger n = sc.count; NSRect b = self.bounds; if (!n) return; if (tt < 0) tt = 0;
    double per = 8.0, fadeT = 1.6;
    void (^slide)(NSUInteger, double, CGFloat) = ^(NSUInteger j, double local, CGFloat a) {
        double p = local / (per + fadeT); CGFloat dir = (j % 2) ? 1 : -1, fx = j % n == 0 && g.hero ? g.def->heroX : 0.5;
        draw_fill_z(sc[j % n], b, a * alpha, (CGFloat)(1.04 + 0.07 * p), (CGFloat)(fx + dir * 0.08 * (p - 0.5)), (CGFloat)(0.40 + 0.05 * (p - 0.5)), NSImageInterpolationMedium);
    };
    if (n == 1) { draw_fill_z(sc[0], b, alpha, (CGFloat)(1.08 + 0.035 * sin(tt * 0.11)), (CGFloat)(0.5 + 0.06 * sin(tt * 0.07)), 0.4, NSImageInterpolationMedium); return; }
    NSUInteger k = (NSUInteger)(tt / per); double local = tt - (double)k * per;
    if (local < fadeT && k > 0) { slide(k - 1, local + per, 1); slide(k, local, (CGFloat)(local / fadeT)); }
    else slide(k, local, 1);
}
- (NSImage *)gradeImage   /* drawn once: dark on the left for the logo, dark below for the cards and tiles */
{
    NSImage *c = self.cache[@"grade"]; if (c) return c;
    NSRect b = self.bounds;
    c = offscreen(b.size, 1, ^{
        NSGradient *left = [[NSGradient alloc] initWithColorsAndLocations:[ink() colorWithAlphaComponent:0.86], 0.0, [ink() colorWithAlphaComponent:0.50], 0.42, [ink() colorWithAlphaComponent:0.08], 0.72, [ink() colorWithAlphaComponent:0.02], 1.0, nil];
        [left drawInRect:b angle:0];
        NSGradient *foot = [[NSGradient alloc] initWithColorsAndLocations:[ink() colorWithAlphaComponent:0.10], 0.0, [ink() colorWithAlphaComponent:0], 0.28, [ink() colorWithAlphaComponent:0.60], 0.48, [ink() colorWithAlphaComponent:0.90], 0.68, [ink() colorWithAlphaComponent:0.97], 1.0, nil];
        [foot drawInRect:b angle:-90];
        /* under the cards: a band dark enough for the games' lines, the tiles and the buttons over any slide */
        [[[NSGradient alloc] initWithStartingColor:[ink() colorWithAlphaComponent:0] endingColor:[ink() colorWithAlphaComponent:0.78]] drawInRect:NSMakeRect(0, 440, W, 34) angle:-90];
        [[ink() colorWithAlphaComponent:0.78] setFill]; NSRectFillUsingOperation(NSMakeRect(0, 474, W, H - 474), NSCompositingOperationSourceOver);
    });
    self.cache[@"grade"] = c; return c;
}
static double draw_ms_max, draw_ms_sum; static int draw_slow, pieces_made, plates_made, warming;   /* development: GTAC_LAUNCHER_TIMING in the window */
/* the plate: a screen the window's full height in its own shape, scaled up once with Lanczos and a light sharpen
 * (flat inked art holds that well), its left edge feathered into the glow, the logo printed in its corner taken out
 * (the window has its own). Kept for the last few screens shown. */
- (NSRect)plateFor:(NSImage *)img focus:(double)fx
{
    CGFloat w = H * img.size.width / MAX(1, img.size.height), shift = (CGFloat)MIN(200.0, MAX(0.0, (0.62 - fx) * w));   /* a subject on the left: the plate moves right, clear of the menu */
    return NSMakeRect(W - w + shift, 0, w, H);
}
static NSImage *plate_make(NSImage *src, BOOL vice, CGFloat sc)   /* (on any thread: bitmap contexts and Core Image only) */
{
    NSImage *c; CGFloat w = H * src.size.width / MAX(1, src.size.height);
    CGImageRef cg = [src CGImageForProposedRect:NULL context:nil hints:nil]; CIImage *in = [CIImage imageWithCGImage:cg];
    CIImage *up = [in imageByApplyingFilter:@"CILanczosScaleTransform" withInputParameters:@{kCIInputScaleKey: @(H * sc / in.extent.size.height), kCIInputAspectRatioKey: @((w / H) / (in.extent.size.width / in.extent.size.height))}];   /* (to the plate's shape: the shape the game shows it in) */
    up = [up imageByApplyingFilter:@"CISharpenLuminance" withInputParameters:@{kCIInputSharpnessKey: @0.45}];
    static CIContext *cx; static dispatch_once_t once; dispatch_once(&once, ^{ cx = [CIContext contextWithOptions:nil]; });
    CGImageRef big = [cx createCGImage:up fromRect:CGRectMake(0, 0, round(w * sc), round(H * sc))];
    NSImage *bi = [[NSImage alloc] initWithCGImage:big size:NSMakeSize(w, H)]; CGImageRelease(big);
    NSRect lr = NSMakeRect(0, 0, w, H);
    c = offscreen(lr.size, sc, ^{
        [bi drawInRect:lr fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationNone)}];
        CGContextRef g = NSGraphicsContext.currentContext.CGContext; CGContextSetBlendMode(g, kCGBlendModeDestinationOut);
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat fc[] = {0, 0, 0, 1, 0, 0, 0, 0}, fl[] = {0, 1}; CGGradientRef fg = CGGradientCreateWithColorComponents(cs, fc, fl, 2);
        CGContextDrawLinearGradient(g, fg, CGPointMake(0, 0), CGPointMake(170, 0), kCGGradientDrawsBeforeStartLocation);
        CGPoint lc = vice ? CGPointMake(w + 10, H + 10) : CGPointMake(-10, H + 10);
        CGFloat cc[] = {0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0}, cl[] = {0, 0.62, 1}; CGGradientRef cgr = CGGradientCreateWithColorComponents(cs, cc, cl, 3);
        CGContextDrawRadialGradient(g, cgr, lc, 0, lc, w * (vice ? 0.50 : 0.56), kCGGradientDrawsBeforeStartLocation);
        if (!vice) {   /* III and San Andreas print theirs higher on the left too: an ellipse over that band */
            CGContextSaveGState(g); CGContextTranslateCTM(g, w * 0.15, H * 0.70); CGContextScaleCTM(g, 1.0, 0.95);
            CGContextDrawRadialGradient(g, cgr, CGPointZero, 0, CGPointZero, w * 0.30, kCGGradientDrawsBeforeStartLocation); CGContextRestoreGState(g);
        }
        CGGradientRelease(cgr); CGGradientRelease(fg); CGColorSpaceRelease(cs);
    });
    return c;
}
- (void)keepPlate:(NSImage *)c forKey:(NSString *)key
{
    NSMutableArray *order = self.cache[@"plOrder"] ?: (self.cache[@"plOrder"] = [NSMutableArray array]);
    while (order.count >= 10) { [self.cache removeObjectForKey:order.firstObject]; [order removeObjectAtIndex:0]; }   /* (each city's screen now and next, made ahead) */
    self.cache[key] = c; [order addObject:key];
}
- (NSImage *)plate:(NSImage *)src vice:(BOOL)vice
{
    NSString *key = [NSString stringWithFormat:@"pl%p", src]; NSImage *c = self.cache[key]; if (c) return c;
    c = plate_make(src, vice, self.scale); [self keepPlate:c forKey:key]; plates_made++; return c;
}
- (void)prefetchPlate:(NSImage *)src vice:(BOOL)vice   /* the next screen's plate made off the main thread before its cut (a hitch at each cut else) */
{
    NSString *key = [NSString stringWithFormat:@"pl%p", src]; if (!src || self.cache[key]) return;
    NSMutableSet *pending = self.cache[@"plPending"] ?: (self.cache[@"plPending"] = [NSMutableSet set]); if ([pending containsObject:key]) return; [pending addObject:key];
    static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("plates", DISPATCH_QUEUE_SERIAL); });
    CGFloat sc = self.scale; __weak GCLaunchView *ws = self;
    dispatch_async(q, ^{ NSImage *c = plate_make(src, vice, sc);
        dispatch_async(dispatch_get_main_queue(), ^{ GCLaunchView *v = ws; [(NSMutableSet *)v.cache[@"plPending"] removeObject:key]; if (v && !v.cache[key] && v.scale == sc) [v keepPlate:c forKey:key]; }); });
}
- (void)attachLayersTo:(NSView *)bg   /* the window's glow and art as Core Animation layers (scaled on the GPU, not here) */
{
    bg.wantsLayer = YES; bg.layer.backgroundColor = NSColor.blackColor.CGColor; CGFloat sc = self.window.backingScaleFactor ?: 2;
    self.glowL = [CALayer layer]; self.glowL.contentsGravity = kCAGravityResizeAspectFill; self.glowL.magnificationFilter = kCAFilterLinear;
    self.dimL = [CALayer layer]; self.dimL.backgroundColor = [ink() colorWithAlphaComponent:0.5].CGColor;
    self.artL = [CALayer layer]; self.artL.contentsGravity = kCAGravityResize; self.artL.contentsScale = sc;
    for (CALayer *l in @[self.glowL, self.dimL, self.artL]) { l.actions = @{@"contents": NSNull.null, @"position": NSNull.null, @"bounds": NSNull.null, @"opacity": NSNull.null}; [bg.layer addSublayer:l]; }
    self.dimL.frame = bg.bounds;
}
static NSImage *title_card_make(NSImage *src, CGFloat sc)   /* the game's title card fitted on black, scaled up once with Lanczos (any thread) */
{
    NSSize ts = src.size; CGFloat k = MIN(W / ts.width, H / ts.height); CGImageRef cg0 = [src CGImageForProposedRect:NULL context:nil hints:nil];
    CIImage *in = [CIImage imageWithCGImage:cg0]; CGFloat tw = ts.width * k, th = ts.height * k;
    CIImage *up = [[in imageByApplyingFilter:@"CILanczosScaleTransform" withInputParameters:@{kCIInputScaleKey: @(th * sc / in.extent.size.height), kCIInputAspectRatioKey: @((tw / th) / (in.extent.size.width / in.extent.size.height))}]
                   imageByApplyingFilter:@"CISharpenLuminance" withInputParameters:@{kCIInputSharpnessKey: @0.4}];
    static CIContext *cx; static dispatch_once_t once; dispatch_once(&once, ^{ cx = [CIContext contextWithOptions:nil]; });
    CGImageRef big = [cx createCGImage:up fromRect:CGRectMake(0, 0, round(tw * sc), round(th * sc))];
    NSImage *card = [[NSImage alloc] initWithCGImage:big size:NSMakeSize(tw, th)]; CGImageRelease(big); return card;
}
- (NSImage *)titleCard:(NSInteger)gi   /* made ahead by prefetchCards; made here only if it isn't there yet */
{
    NSString *key = [NSString stringWithFormat:@"card%ld", (long)gi]; NSImage *c = self.cache[key]; GCGame *g = self.games[gi];
    if (!c && g.titleCard) self.cache[key] = c = title_card_make(g.titleCard, self.scale);
    return c;
}
- (void)prefetchCards
{
    CGFloat sc = self.scale; __weak GCLaunchView *ws = self;
    for (NSInteger gi = 0; gi < NGAMES; gi++) { NSImage *src = self.games[gi].titleCard; NSString *key = [NSString stringWithFormat:@"card%ld", (long)gi]; if (!src || self.cache[key]) continue;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ NSImage *c = title_card_make(src, sc);
            dispatch_async(dispatch_get_main_queue(), ^{ GCLaunchView *v = ws; if (v && !v.cache[key] && v.scale == sc) v.cache[key] = c; }); }); }
}
static NSColor *warm_colour(int i)   /* the colours the games' faces are drawn in (each a tint of the face, made once) */
{
    switch (i) { case 0: return text_c(); case 1: return dim(); case 2: return NSColor.blackColor; case 3: return accent(); case 4: return [NSColor colorWithSRGBRed:1 green:0.86 blue:0.95 alpha:1];
                 case 5: return [NSColor colorWithSRGBRed:1 green:0.55 blue:0.86 alpha:1]; case 6: return [NSColor colorWithSRGBRed:0.97 green:0.95 blue:0.90 alpha:1]; default: return ink(); }
}
- (void)warmGame:(NSInteger)gi panel:(BOOL)panel   /* queue what a city will want: its faces' tints, its menu lines (lit and not), logo, line, hints; the panel's rows */
{
    if (shot_mode()) return; if (!self.warmQueue) self.warmQueue = [NSMutableArray array];
    __weak GCLaunchView *ws = self; GCGame *g = self.games[gi];
    void (^as)(dispatch_block_t) = ^(dispatch_block_t b) {   /* (each run as that city: its faces and colours) */
        [ws.warmQueue addObject:^{ GCLaunchView *v = ws; if (!v || !v.cache) return; NSInteger keep = v.game; int th = g_theme; v.game = gi; g_theme = (int)gi; b(); v.game = keep; g_theme = th; }]; };
    for (GFont *f in @[g.menuFont ?: (id)NSNull.null, g.titleFont ?: (id)NSNull.null]) if ([f isKindOfClass:GFont.class]) for (int i = 0; i < 8; i++) as(^{ font_tint(f, warm_colour(i)); });
    as(^{ [ws logoPiece]; }); as(^{ [ws infoPiece]; });
    if (gi == 1 && g.logo) as(^{ (void)[ws piece:@"vclogo" size:NSMakeSize(310 + 80, 138 + 80) draw:^{ NSShadow *ng = [NSShadow new]; ng.shadowColor = accent(); ng.shadowBlurRadius = 18; ng.shadowOffset = NSZeroSize;
        [NSGraphicsContext saveGraphicsState]; [ng set]; draw_fit(g.logo, NSMakeRect(40, 40, 310, 138), 1); [NSGraphicsContext restoreGraphicsState]; }]; });
    for (int lit = 0; lit < 2; lit++) {
        as(^{ GCLaunchView *v = ws; GCGame *c = v.chosen; [v linePiece:v.playRect.size title:play_title(c) value:@"" lit:lit enabled:c.installed || c.dropin size:32]; });
        for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) as(^{ GCLaunchView *v = ws; [v linePiece:[v tileRect:k].size title:v.tiles[k].title value:[v tileValue:k] lit:lit enabled:YES size:v.tileSize]; });
        as(^{ GCLaunchView *v = ws; [v linePiece:v.quitRect.size title:@"Quit" value:@"" lit:lit enabled:YES size:22]; });
    }
    for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) as(^{ GCLaunchView *v = ws; GCTile *t = v.tiles[k]; [v hintPiece:(t.current ? t.current() : t.choices[t.index])[@"note"]]; });
    if (panel) for (NSInteger k = 0; k < (NSInteger)self.rows.count; k++) as(^{ GCLaunchView *v = ws; if (k < (NSInteger)v.rows.count) (void)offscreen(NSMakeSize(1, 1), 1, ^{ [v drawPanelRow:k alpha:1 lift:0]; }); });
}
- (void)warmUp   /* before the window shows: the first screen's plate, the menu's pieces and the faces' tints made now, the rest started; the clock starts after */
{
    if (!self.cache) self.cache = [NSMutableDictionary dictionary]; self.cache[@"scale"] = @(self.scale);
    warming = 1;   /* (its draws are before the window shows: not counted as the window's frames) */
    GCGame *g = self.chosen; if (g.loads.count) [self plate:g.loads[0] vice:g == self.games[1]];
    double t = self.t; self.t = 5; self.lastT = 5; self.switchT = -10; self.prevGame = self.game;
    NSBitmapImageRep *r = [self bitmapImageRepForCachingDisplayInRect:self.bounds]; [self cacheDisplayInRect:self.bounds toBitmapImageRep:r];
    g_theme = (int)self.game; (void)offscreen(NSMakeSize(1, 1), 1, ^{ [self drawPanel:1]; for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) (void)[self linePiece:[self tileRect:k].size title:self.tiles[k].title value:[self tileValue:k] lit:YES enabled:YES size:self.tileSize]; });
    [self warmGame:self.game panel:NO];   /* (what the first frames didn't: the hints, the lit lines) */
    for (NSInteger gi = 0; gi < NGAMES; gi++) if (gi != self.game) [self warmGame:gi panel:NO];
    self.t = t; self.lastT = t; self.barY = 0; memset(litV, 0, sizeof litV); memset(litStamp, 0, sizeof litStamp); frames_drawn = 0; self.hintNow = self.hintPrev = nil;
    for (CALayer *l in @[self.artL ?: [CALayer layer], self.glowL ?: [CALayer layer]]) l.contents = nil; self.artShown = self.glowShown = nil;
    [self prefetchCards];
    warming = 0; draw_ms_sum = draw_ms_max = 0; draw_slow = pieces_made = plates_made = 0;
}
- (void)drawRect:(NSRect)dirty
{
    double drawStart = CACurrentMediaTime(); [self drawFrame:dirty];
    double ms = (CACurrentMediaTime() - drawStart) * 1000; draw_ms_sum += ms; if (ms > draw_ms_max) draw_ms_max = ms; if (ms > 8) draw_slow++;
    if (self.warmQueue.count && !shot_mode()) {   /* the pieces a city will want, made in frames with time to spare (a few ms each, one a frame) */
        double spare = CACurrentMediaTime(); while (self.warmQueue.count && (CACurrentMediaTime() - spare) * 1000 + ms < 3.5) { dispatch_block_t b = self.warmQueue.firstObject; [self.warmQueue removeObjectAtIndex:0]; double b0 = CACurrentMediaTime(); b();
            if (getenv("GTAC_LAUNCHER_TIMING") && CACurrentMediaTime() - b0 > 0.006) fprintf(stderr, "  warm step %.1f ms (%lu left)\n", (CACurrentMediaTime() - b0) * 1000, (unsigned long)self.warmQueue.count); }
    }
    if (ms > 8 && !warming && getenv("GTAC_LAUNCHER_TIMING")) fprintf(stderr, "  slow frame at %.2f s: %.1f ms (%d pieces, %d plates made)\n", self.t, ms, pieces_made, plates_made);
    pieces_made = plates_made = 0;
}
- (void)drawFrame:(NSRect)dirty
{
    NSRect b = self.bounds; double T = self.t; frames_drawn++; NSInteger gi = realGame = self.game; GCGame *g = self.chosen; g_theme = (int)gi;
    if (!self.cache) self.cache = [NSMutableDictionary dictionary];
    if (![self.cache[@"scale"] isEqual:@(self.scale)]) { [self.cache removeAllObjects]; self.cache[@"scale"] = @(self.scale); }
    double dt = MIN(0.1, MAX(0.0, T - self.lastT)); self.lastT = T; self.frameDt = dt;
    double sw = T - self.switchT; BOOL switching = self.prevGame != gi && sw < 0.7; GCGame *shown = switching && sw < 0.3 ? self.games[self.prevGame] : g;
    BOOL layered = self.artL != nil;                                     /* (the window: the glow and art on layers; a shot: all drawn here) */
    if (!layered) { [ink() setFill]; NSRectFill(b); }
    const double PER = 5.2;                                              /* a loading screen's turn: a hard cut, a flash, a push */
    NSPoint pt = NSMakePoint(self.mouse.x ? (self.mouse.x - W / 2) / (W / 2) : 0, self.mouse.y ? (self.mouse.y - H / 2) / (H / 2) : 0);   /* the pointer: -1..1, */
    double pk = shot_mode() ? 1 : 1 - exp(-dt * 7); NSPoint par = NSMakePoint(self.parS.x + (pt.x - self.parS.x) * pk, self.parS.y + (pt.y - self.parS.y) * pk); self.parS = par;   /* followed smoothly (the art never jumps with the pointer) */
    NSUInteger n = shown.loads.count, k = n ? (NSUInteger)(T / PER) % n : 0; double age = fmod(T, PER);
    if (layered) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        NSImage *gsrc = n ? shown.glows[k] : shown.scenes.count ? shown.scenes[(NSUInteger)(T / PER) % shown.scenes.count] : nil;
        if (gsrc != self.glowShown) { self.glowL.contents = gsrc; self.glowShown = gsrc; }   /* (contents set again re-uploads them) */
        self.glowL.frame = NSInsetRect(NSOffsetRect(b, -0.02 * par.x * W, 0), -W * 0.1, -H * 0.1);
        [CATransaction commit];
    } else {
        if (n) draw_fill_z(shown.glows[k], b, 1, 1.2, (CGFloat)(0.5 - 0.02 * par.x), 0.5, NSImageInterpolationLow);   /* the window takes the screen's colours (a blur: the cheap filter is as good) */
        else if (shown.scenes.count) [self backdrop:shown alpha:1 clock:T];
        [[ink() colorWithAlphaComponent:0.50] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
    }
    NSRect plateR = NSZeroRect; NSImage *plateI = nil;
    {   /* the loading screen: the window's full height, behind everything; a hard cut each turn with a push from the right */
        double push = 0.03 * exp(-age * 4.0) + 0.015 * age / PER + (self.leaving ? 0.06 * MIN(1.0, (T - self.leaveT) / 0.45) : 0);
        NSImage *src = n ? shown.loads[k] : shown.scenes.count ? shown.scenes[(NSUInteger)(T / PER) % shown.scenes.count] : nil;
        double fx = n && k < shown.focus.count ? shown.focus[k].doubleValue : 0.6;
        if (src) {
            NSImage *pl = [self plate:src vice:shown == self.games[1]]; NSRect pr = [self plateFor:src focus:fx]; CGFloat z = (CGFloat)(1 + push);
            NSRect d = NSMakeRect(NSMaxX(pr) - pr.size.width * z - 8 * par.x, -(H * (z - 1)) * 0.45 - 5 * par.y, pr.size.width * z, H * z);
            plateR = d; plateI = pl;
            if (layered) { [CATransaction begin]; [CATransaction setDisableActions:YES]; if (pl != self.artShown) { self.artL.contents = pl; self.artShown = pl; } self.artL.frame = d; self.artL.opacity = shown.installed ? 1 : 0.55; [CATransaction commit]; }
            else [pl drawInRect:d fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:shown.installed ? 1 : 0.55 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
        }
        if (!shot_mode()) for (GCGame *og in self.games) { NSUInteger on = og.loads.count; if (!on) continue;   /* every city's screen now, and next: made ahead, off the main thread */
            NSUInteger ok = (NSUInteger)(T / PER) % on; [self prefetchPlate:og.loads[ok] vice:og == self.games[1]]; if (on > 1 && age > 1.0) [self prefetchPlate:og.loads[(ok + 1) % on] vice:og == self.games[1]]; }
        if (n && age < 0.12 && plateI)   /* the cut's flash: light added on the picture itself (its own alpha: no edge) */
            [plateI drawInRect:plateR fromRect:NSZeroRect operation:NSCompositingOperationPlusLighter fraction:(CGFloat)(0.35 * (1 - age / 0.12)) respectFlipped:YES hints:nil];
    }
    if (gi == 0) {                                                     /* Liberty City: rain, slanting, a parallax layer of its own */
        [[NSColor colorWithSRGBRed:0.80 green:0.86 blue:0.96 alpha:0.20] setStroke]; NSBezierPath *rain = [NSBezierPath bezierPath]; rain.lineWidth = 1;
        for (int i = 0; i < 120; i++) { double sx = hash01(i * 1.618), sy = hash01(i * 2.414 + 7), sp = 0.7 + 0.6 * hash01(i * 0.577 + 3);
            double y = fmod(sy * (H + 40) + T * 460 * sp, H + 40) - 20, x = fmod(sx * (W + 60) - T * 70 * sp + 900 + 14 * par.x * sp, W + 60) - 30;
            [rain moveToPoint:NSMakePoint(x, y)]; [rain lineToPoint:NSMakePoint(x - 3, y + 15)]; }
        [rain stroke];
    } else if (gi == 1) {                                              /* Vice City: neon haze, pink and cyan, drifting */
        for (int c = 0; c < 2; c++) { NSImage *bk = [self sprite:[NSString stringWithFormat:@"vcneon%d", c] colors:c ? @[[NSColor colorWithSRGBRed:0.3 green:0.9 blue:1 alpha:0.8], [NSColor colorWithSRGBRed:0.3 green:0.9 blue:1 alpha:0.25], [NSColor colorWithSRGBRed:0.3 green:0.9 blue:1 alpha:0]] : @[[NSColor colorWithSRGBRed:1 green:0.35 blue:0.75 alpha:0.85], [NSColor colorWithSRGBRed:1 green:0.35 blue:0.75 alpha:0.3], [NSColor colorWithSRGBRed:1 green:0.35 blue:0.75 alpha:0]]];
            for (int i = c; i < 22; i += 2) { double sx = hash01(i * 3.3 + 1), sy = hash01(i * 5.7 + 2), sp = 0.3 + hash01(i * 0.9 + 4), rr = 8 + 22 * hash01(i * 7.1);
                draw_sprite(bk, NSMakePoint(fmod(sx * (W + 80) + T * 7 * sp + 10 * par.x, W + 80) - 40, H * (0.08 + 0.7 * sy) + 8 * sin(T * 0.3 * sp + i)), rr, rr, 0.10 + 0.25 * pow(fabs(sin(T * (0.4 + sp) + i * 1.7)), 3)); } }
    } else for (int i = 0; i < 70; i++) {                              /* San Andreas: dust in the heat */
        double sx = hash01(i * 1.618), sy = hash01(i * 2.414 + 7), sp = 0.35 + hash01(i * 0.577 + 3);
        double x = fmod(sx * (W + 60) + T * 12 * sp + 10 * sin(T * 0.5 + i) + 10 * par.x * sp, W + 60) - 30, y = fmod(sy * (H + 20) - T * 5 * sp + 40 * H, H + 20);
        [[NSColor colorWithSRGBRed:1 green:0.86 blue:0.62 alpha:0.10 + 0.22 * fabs(sin(T * 0.7 * sp + i))] setFill]; CGFloat r = (CGFloat)(0.6 + 1.0 * sp);
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - r, y - r, 2 * r, 2 * r)] fill];
    }
    for (NSInteger i = 0; i < NGAMES; i++) {   /* another city under the pointer: its colours teased in (eased in and out) */
        CGFloat tease = [self amt:HIT_CARD + i]; GCGame *og = self.games[i];
        if (tease > 0.002 && og.glows.count) draw_fill_z(og.glows[(NSUInteger)(T / PER) % og.glows.count], b, 0.40f * tease, 1.2, 0.5, 0.5, NSImageInterpolationLow);
    }
    {   /* the highlight: a band in the game's colour that springs to the lit line (its height too), fading under the panel */
        NSRect lr = [self lineRect:self.litLine]; CGFloat show = (CGFloat)((1 - [self amt:C_PANEL]) * [self rowIn:0]);
        if (!NSIsEmptyRect(lr)) {
            if (self.barY <= 0 || shot_mode()) { self.barY = lr.origin.y; barH = lr.size.height; barYv = barHv = 0; }
            else { double y = self.barY; spring_step(&y, &barYv, lr.origin.y, dt, 32); self.barY = y; spring_step(&barH, &barHv, lr.size.height, dt, 32); }
        }
        if (show > 0.002 && barH > 0) {
            NSRect band = NSMakeRect(28, self.barY + 2, 380, barH - 4);
            [[[NSGradient alloc] initWithColorsAndLocations:[accent() colorWithAlphaComponent:0.34 * show], 0.0, [accent() colorWithAlphaComponent:0.10 * show], 0.62, [accent() colorWithAlphaComponent:0], 1.0, nil] drawInRect:band angle:0];
            [[accent() colorWithAlphaComponent:show] setFill]; NSRectFillUsingOperation(NSMakeRect(band.origin.x, band.origin.y + 3, 4, band.size.height - 6), NSCompositingOperationSourceOver);
        }
    }
    if (switching && sw < 0.30 && self.prevGame != gi) {   /* the old city's lines going, in its own faces and colours */
        self.game = self.prevGame; g_theme = (int)self.prevGame; [self drawStill]; self.game = gi; g_theme = (int)gi;
    } else [self drawStill];
    if (!self.open && !self.leaving && (self.radioShown || (!self.radioOn && self.t - self.radioT < 0.3))) [self drawTuner:dt];
    if (switching) {   /* the change of city, in that city's manner; the new city's picture takes over at the peak (0.3 s) */
        double a = sw;
        if (gi == 0) {                                                 /* Liberty City: a cut to black in the rain, then lightning twice on the new picture */
            CGFloat bl = (CGFloat)(a < 0.12 ? a / 0.12 : a < 0.30 ? 1 : MAX(0.0, 1 - (a - 0.30) / 0.30)); [[NSColor colorWithWhite:0 alpha:bl] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
            [[NSColor colorWithSRGBRed:0.85 green:0.9 blue:1 alpha:0.45 * bl] setStroke]; NSBezierPath *rs = [NSBezierPath bezierPath]; rs.lineWidth = 1.2;
            for (int i = 0; i < 90; i++) { double x = hash01(i * 4.1 + floor(a * 40)) * W, y = hash01(i * 2.7 + floor(a * 40)) * H; [rs moveToPoint:NSMakePoint(x, y)]; [rs lineToPoint:NSMakePoint(x - 8, y + 40)]; }
            [rs stroke];
            BOOL bolt = (a >= 0.30 && a < 0.34) || (a >= 0.40 && a < 0.44);
            if (bolt && plateI) { [plateI drawInRect:plateR fromRect:NSZeroRect operation:NSCompositingOperationPlusLighter fraction:0.8 respectFlipped:YES hints:nil];
                                  [[NSColor colorWithSRGBRed:0.85 green:0.9 blue:1 alpha:0.18] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver); }
        } else if (gi == 1) {                                          /* Vice City: the dark, then the logo lit like a neon sign, tubes catching */
            CGFloat dk = (CGFloat)(a < 0.08 ? a / 0.08 * 0.92 : a < 0.30 ? 0.92 : MAX(0.0, 0.92 * (1 - (a - 0.30) / 0.35))); [[NSColor colorWithWhite:0 alpha:dk] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
            static const double fl[] = {0, 0.9, 0.1, 0.7, 0, 1, 0.6, 1}; int st = (int)((a - 0.08) / 0.045);
            CGFloat f = (CGFloat)(a < 0.08 ? 0 : st < 8 ? fl[st] : 1);
            if (g.logo && f > 0 && a < 0.7) {   /* (its neon glow drawn once) */
                NSImage *lg = [self piece:@"vclogo" size:NSMakeSize(310 + 80, 138 + 80) draw:^{ NSShadow *ng = [NSShadow new]; ng.shadowColor = accent(); ng.shadowBlurRadius = 18; ng.shadowOffset = NSZeroSize;
                    [NSGraphicsContext saveGraphicsState]; [ng set]; draw_fit(g.logo, NSMakeRect(40, 40, 310, 138), 1); [NSGraphicsContext restoreGraphicsState]; }];
                place(lg, NSMakePoint(36 - 40, 18 - 40), f * (CGFloat)MAX(0.0, 1 - (a - 0.5) / 0.2 * (a > 0.5))); }
        } else {                                                        /* San Andreas: the heat: a warm wash and a lens streak drawn across the picture */
            double p = a / 0.7; CGFloat wash = (CGFloat)(p < 0.4 ? p / 0.4 : MAX(0.0, 1 - (p - 0.4) / 0.6));
            [[NSColor colorWithSRGBRed:1 green:0.76 blue:0.42 alpha:0.35 * wash] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
            CGFloat sy = H * 0.34, sx = (CGFloat)(-200 + (W + 400) * p);
            NSGradient *streak = [[NSGradient alloc] initWithColorsAndLocations:[NSColor colorWithSRGBRed:1 green:0.85 blue:0.55 alpha:0], 0.0, [NSColor colorWithSRGBRed:1 green:0.97 blue:0.88 alpha:0.95 * wash], 0.5, [NSColor colorWithSRGBRed:1 green:0.85 blue:0.55 alpha:0], 1.0, nil];
            [NSGraphicsContext saveGraphicsState]; NSShadow *gl = [NSShadow new]; gl.shadowColor = [NSColor colorWithSRGBRed:1 green:0.7 blue:0.3 alpha:0.9 * wash]; gl.shadowBlurRadius = 10; gl.shadowOffset = NSZeroSize; [gl set];
            [streak drawInRect:NSMakeRect(sx - 450, sy - 1, 900, 2) angle:0]; [NSGraphicsContext restoreGraphicsState];
            draw_sprite([self sprite:@"saflare" colors:@[[NSColor colorWithSRGBRed:1 green:0.97 blue:0.85 alpha:1], [NSColor colorWithSRGBRed:1 green:0.7 blue:0.3 alpha:0.35], [NSColor colorWithSRGBRed:1 green:0.5 blue:0.2 alpha:0]]], NSMakePoint(sx, sy), 70, 70, wash);
        }
        self.needsDisplay = YES;
    }
    if (self.leaving) {   /* Start: to black, and the game's own title card coming up as it does when the game starts */
        CGFloat la = (CGFloat)MIN(1.0, (T - self.leaveT) / 0.45); [[NSColor colorWithWhite:0 alpha:MIN(1.0, la * 1.6)] setFill]; NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
        if (g.titleCard && la > 0.4) {   /* the card whole (its logo never cut), fitted on black, scaled up once with Lanczos, a soft vignette at its sides */
            NSImage *card = [self titleCard:gi];
            if (card) {
            CGFloat z = (CGFloat)(0.97 + 0.03 * la); NSSize cs = card.size; NSRect cr = NSMakeRect(W / 2 - cs.width * z / 2, H / 2 - cs.height * z / 2, cs.width * z, cs.height * z);
            [card drawInRect:cr fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:(la - 0.4) / 0.6 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
            for (int side = 0; side < 2; side++) [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0 alpha:0.9] endingColor:[NSColor colorWithWhite:0 alpha:0]]
                drawInRect:NSMakeRect(side ? NSMaxX(cr) - 60 : cr.origin.x, cr.origin.y, 60, cr.size.height) angle:side ? 180 : 0];
            }
        }
        self.needsDisplay = YES;
    }
}
/* the tuner, as the games show a station in the car: its logo from the game's own front end on a dial of the city's
 * stations (round it goes), the name in the game's title face, grey while it tunes and in colour once the sound is
 * there; the tuned logo beats with the bass and its glow follows the level */
- (void)drawTuner:(double)dt
{
    GCGame *g = self.chosen; NSArray<NSDictionary *> *st = g.stations; NSInteger n = (NSInteger)st.count, sel = MIN(g.radioSel, n - 1); if (n <= 0) return;
    CGFloat A = (CGFloat)([self tunerIn] * [self rowIn:3]); if (A <= 0.01) return;
    double target = sel + n * round((self.radioScroll - sel) / n);   /* (the short way round) */
    if (getenv("GTAC_LAUNCHER_SHOT")) self.radioScroll = sel; else self.radioScroll += (target - self.radioScroll) * MIN(1.0, dt * 11);
    if (fabs(target - self.radioScroll) < 0.001) self.radioScroll = sel;
    float lv[4] = {0}; gcr_levels(lv); double since = self.t - self.tuneT; BOOL live = gcr_live();
    if (getenv("GTAC_LAUNCHER_RADIOLEVEL")) { float f = (float)atof(getenv("GTAC_LAUNCHER_RADIOLEVEL")); lv[0] = f; lv[1] = f; lv[2] = f * 0.8f; lv[3] = f * 0.6f; live = YES; since = 9; }
    double lock = live ? MIN(1.0, MAX(0.0, (since - 0.35) / 0.25)) : 0;   /* 0 tuning .. 1 locked (a moment of tuning at least, so it reads) */
    NSRect R = self.tunerRect; CGFloat dy = 12 * (1 - A);
    NSMutableArray<NSNumber *> *order = [NSMutableArray array]; for (NSInteger i = 0; i < n; i++) [order addObject:@(i)];
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { double da = fabs([self logoOffset:a.integerValue]), db = fabs([self logoOffset:b.integerValue]); return da > db ? NSOrderedAscending : da < db ? NSOrderedDescending : NSOrderedSame; }];
    for (NSNumber *num in order) {   /* far ones first, the tuned one on top */
        NSInteger i = num.integerValue; double la = [self logoAlpha:i]; if (la <= 0.01) continue;
        NSRect lr = NSOffsetRect([self logoRect:i], 0, dy); BOOL tuned = i == sel, hot = self.hover == HIT_RADIO + i && !tuned;
        CGFloat a = (CGFloat)(la * (tuned || hot ? 1 : 0.8)) * A;
        if (hot) {   /* under the pointer: larger, full, lit from under (no bar: an underline here means the one chosen) */
            lr = NSInsetRect(lr, (lr.size.width - 48) / 2, (lr.size.height - 48) / 2);
            draw_sprite_op([self sprite:[NSString stringWithFormat:@"radioGlow%d", g_theme] colors:@[[accent() colorWithAlphaComponent:0.9], [accent() colorWithAlphaComponent:0.25], [accent() colorWithAlphaComponent:0]]],
                           NSMakePoint(NSMidX(lr), NSMaxY(lr) + 6), 34, 12, 0.5 * A, NSCompositingOperationPlusLighter);
        }
        if (tuned) {
            if (lock < 1) a *= (CGFloat)(0.5 + 0.5 * lock + (since < 1.5 ? 0.12 * (1 - lock) * cos(since * 2 * M_PI * 2.5) : 0));   /* tuning: dimmed, breathing slowly (1.5 s at most) */
            CGFloat pulse = 1 + 0.08f * lv[1] * (CGFloat)lock; lr = NSInsetRect(lr, -lr.size.width * (pulse - 1) / 2, -lr.size.height * (pulse - 1) / 2);
            NSImage *gl = [self sprite:[NSString stringWithFormat:@"radioGlow%d", g_theme] colors:@[[accent() colorWithAlphaComponent:0.9], [accent() colorWithAlphaComponent:0.25], [accent() colorWithAlphaComponent:0]]];
            draw_sprite_op(gl, NSMakePoint(NSMidX(lr), NSMidY(lr)), 46 + 16 * lv[1], 40 + 14 * lv[1], A * (CGFloat)lock * (0.14 + 0.42 * lv[0]), NSCompositingOperationPlusLighter);
        }
        NSImage *img = st[i][@"image"];
        if (img) {   /* the game's own logo, its shape kept */
            CGFloat pad = [st[i][@"pad"] doubleValue]; NSSize is = NSMakeSize(img.size.width - 2 * pad, img.size.height - 2 * pad);   /* (its drop shadow is in the picture, round it) */
            CGFloat k = MIN(lr.size.width / is.width, lr.size.height / is.height);
            NSRect d = NSInsetRect(NSMakeRect(NSMidX(lr) - is.width * k / 2, NSMidY(lr) - is.height * k / 2, is.width * k, is.height * k), -pad * k, -pad * k);
            [img drawInRect:d fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:a respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationMedium)}];
        } else draw_text([st[i][@"name"] uppercaseString], heavy(tuned ? 13 : 9), [text_c() colorWithAlphaComponent:a], NSInsetRect(lr, -10, lr.size.height / 2 - 9), NSTextAlignmentCenter, nil, 1);
    }
    CGFloat nameY = NSMidY([self logoRect:sel]) + 32 + 14 + dy;   /* the tuned logo's foot (at its fullest beat), then room */
    {   /* the name: grey while tuning, the game's colour once locked */
        GFont *tf = g.titleFont; NSString *name = st[sel][@"name"]; CGFloat sz = 27, tr = g_theme == 1 ? -0.06 * sz : 0.8;
        NSColor *on = g_theme == 1 ? [NSColor colorWithSRGBRed:1 green:0.55 blue:0.86 alpha:1] : g_theme == 0 ? accent() : [NSColor colorWithSRGBRed:0.97 green:0.95 blue:0.90 alpha:1];
        NSColor *nc = [[dim() blendedColorWithFraction:lock ofColor:on] colorWithAlphaComponent:A];
        if (tf) {
            CGFloat w = font_width(tf, name, sz, tr); if (w > R.size.width - 20) { sz *= (R.size.width - 20) / w; w = R.size.width - 20; }
            NSPoint at = NSMakePoint(NSMidX(R) - w / 2, nameY);
            if (g_theme == 1) {   /* Vice City: neon, lit as it locks */
                NSString *key = [NSString stringWithFormat:@"rname%@%.1f", name, sz];
                NSImage *ni = self.cache[key] ?: (self.cache[key] = glow_baked(font_image(tf, name, sz, on, tr, self.scale), [accent() colorWithAlphaComponent:0.85], 12, 0, 0, 24, self.scale));
                NSString *gk = [key stringByAppendingString:@"g"]; NSImage *gi = self.cache[gk] ?: (self.cache[gk] = font_image(tf, name, sz, dim(), tr, self.scale));
                if (lock < 1) [gi drawInRect:NSMakeRect(at.x - 4, at.y - 4, gi.size.width, gi.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:A * (CGFloat)(1 - lock) respectFlipped:YES hints:nil];
                if (lock > 0) [ni drawInRect:NSMakeRect(at.x - 28, at.y - 28, ni.size.width, ni.size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:A * (CGFloat)lock respectFlipped:YES hints:nil];
            } else {   /* grey to the colour as two fixed tints (a blended colour would make a new tint every frame) */
                if (lock < 1) font_draw(tf, name, at, sz, [dim() colorWithAlphaComponent:A * (CGFloat)(1 - lock)], tr, 2);
                if (lock > 0) font_draw(tf, name, at, sz, [on colorWithAlphaComponent:A * (CGFloat)lock], tr, 2);
            }
        } else draw_text(name.uppercaseString, heavy(22), nc, NSMakeRect(R.origin.x, nameY - 2, R.size.width, 28), NSTextAlignmentCenter, nil, 2);
    }
    {   /* the game's state, kept small under it (the line the tuner stands in for said it) */
        NSString *stx = state_label(g);
        NSColor *sc = [(g.installed ? second() : dim()) colorWithAlphaComponent:0.85 * A];
        NSDictionary *at = @{NSFontAttributeName: heavy(10.5), NSKernAttributeName: @1.8}; CGFloat sw = [stx sizeWithAttributes:at].width + 12, x = NSMidX(R) - sw / 2, y = H - 34 + body(12, NO).ascender - heavy(10.5).ascender;   /* (on the hint's baseline) */
        [sc setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, y + 5, 6, 6)] fill];
        draw_text(stx, heavy(10.5), sc, NSMakeRect(x + 12, y, sw, 14), NSTextAlignmentLeft, nil, 1.8);
    }
}
- (NSImage *)logoPiece   /* the logo, its shape kept, its shadow drawn in once */
{
    GCGame *g = self.chosen; NSInteger gi = self.game; if (!g.logo) return nil;
    return [self piece:[NSString stringWithFormat:@"logo|%ld", (long)gi] size:NSMakeSize(310 + 60, 138 + 60) draw:^{   /* the logo, its shape kept, its shadow drawn in once */
        NSShadow *ls = [NSShadow new]; ls.shadowColor = [NSColor colorWithWhite:0 alpha:0.9]; ls.shadowOffset = NSMakeSize(0, -4); ls.shadowBlurRadius = 14;
        [NSGraphicsContext saveGraphicsState]; [ls set]; draw_fit(g.logo, NSMakeRect(30, 30, 310, 138), 1); [NSGraphicsContext restoreGraphicsState]; }];
}
- (NSImage *)infoPiece   /* the game's line: who made it, when, the game in a sentence, whether it's ready */
{
    GCGame *g = self.chosen; NSInteger gi = self.game; NSRect r = self.infoRect; NSShadow *sh = text_shadow();
    NSString *line = g.installed ? @(BLURB[gi]) : g.dropin ? setup_line(g) : [NSString stringWithFormat:@"Not installed: ./install.sh --games %s", g.def->id], *stx = state_label(g);
    BOOL running = [g.setupStage isEqual:@"running"];
    return [self piece:[NSString stringWithFormat:@"info|%ld|%d%d|%@|%@", (long)gi, g.installed, g.dropin, stx, line] size:NSMakeSize(r.size.width + 16, r.size.height + 16) draw:^{
            CGFloat x = 8 + 14, y = 8, w = r.size.width - 28;
            if (g.menuFont) font_draw(g.menuFont, [NSString stringWithFormat:@"ROCKSTAR GAMES  %s", YEAR[gi]], NSMakePoint(x, y + 8), 17, accent(), 0.8, 1.5);
            else draw_text([NSString stringWithFormat:@"ROCKSTAR GAMES  ·  %s", YEAR[gi]], heavy(13), accent(), NSMakeRect(x, y + 10, w, 18), NSTextAlignmentLeft, sh, 2.2);
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.lineSpacing = 1;
            [line drawWithRect:NSMakeRect(x, y + 34, w, 44) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: body(13, NO), NSForegroundColorAttributeName: [text_c() colorWithAlphaComponent:0.9], NSParagraphStyleAttributeName: ps, NSShadowAttributeName: sh}];
            if (running) return;   /* (the progress bar stands there: drawn live, drawStill) */
            NSColor *sc = g.installed ? second() : g.setupStage && ![g.setupStage isEqual:@"failed"] ? accent() : dim();
            [sc setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, y + 86, 6, 6)] fill];
            draw_text(stx, heavy(10.5), sc, NSMakeRect(x + 12, y + 81, w - 12, 14), NSTextAlignmentLeft, nil, 1.8);
        }];
}
- (NSImage *)hintPiece:(NSString *)s
{
    NSShadow *sh = text_shadow();
    return s.length ? [self piece:[@"hint|" stringByAppendingString:s] size:NSMakeSize(400 + 16, 18 + 16) draw:^{ draw_text(s, body(12, NO), dim(), NSMakeRect(8, 8, 400, 18), NSTextAlignmentLeft, sh, 0.2); }] : nil;
}
- (void)drawStill   /* the menu, from its pieces (each drawn once): every frame, so an entrance or a hover costs only their placing */
{
    GCGame *g = self.chosen; NSShadow *sh = text_shadow();
    {   /* the scrims: dark on the left for the menu, the lower third under the sting and the game's line (drawn once, at 1x: gradients) */
        NSImage *sc = self.cache[@"stillScrim"] ?: (self.cache[@"stillScrim"] = offscreen(self.bounds.size, 1, ^{
            [[[NSGradient alloc] initWithColorsAndLocations:[ink() colorWithAlphaComponent:0.88], 0.0, [ink() colorWithAlphaComponent:0.72], 0.36, [ink() colorWithAlphaComponent:0.25], 0.52, [ink() colorWithAlphaComponent:0], 0.64, nil] drawInRect:NSMakeRect(0, 0, W, H) angle:0];
            [[[NSGradient alloc] initWithColorsAndLocations:[ink() colorWithAlphaComponent:0], 0.0, [ink() colorWithAlphaComponent:0.45], 0.30, [ink() colorWithAlphaComponent:0.74], 0.52, [ink() colorWithAlphaComponent:0.88], 1.0, nil] drawInRect:NSMakeRect(0, H - 330, W, 330) angle:90]; }));
        [sc drawInRect:self.bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
    }
    double e = 1 - pow(1 - [self rowIn:0], 3);
    if (g.logo) place([self logoPiece],
        NSMakePoint(36 - 20 * (1 - e) - 30, 18 - 30), (CGFloat)e);
    else if (e > 0) {   /* (no logo: the player's copy isn't set up) the title, as large as fits */
        NSString *tt = @(g.def->title).uppercaseString; CGFloat ts = 40;
        while (ts > 20 && [tt sizeWithAttributes:@{NSFontAttributeName: heavy(ts), NSKernAttributeName: @2}].width > 380) ts -= 1;
        draw_text(tt, heavy(ts), [text_c() colorWithAlphaComponent:(CGFloat)e], NSMakeRect(40, 80 + (40 - ts) * 0.6, 600, 50), NSTextAlignmentLeft, sh, 2);
    }
    if (!g.installed && !self.open) {   /* where its screens will be: what state it's in, large */
        NSString *big = !g.dropin ? @"NOT INSTALLED" : [g.setupStage isEqual:@"running"] ? @"SETTING UP" : [g.setupStage isEqual:@"searching"] ? @"SEARCHING" : [g.setupStage isEqual:@"found"] ? @"FOUND" :
                        [g.setupStage isEqual:@"failed"] ? @"NOT FINISHED" : g.hasCopy ? @"REBUILD" : @"NOT SET UP";
        NSString *key = [NSString stringWithFormat:@"big|%ld|%@", (long)self.game, big];
        place([self piece:key size:NSMakeSize(500, 90) draw:^{ draw_text(big, heavy(54), [accent() colorWithAlphaComponent:0.9], NSMakeRect(0, 10, 500, 70), NSTextAlignmentCenter, sh, 8); }],
              NSMakePoint(W - 30 - 440 - 30, 250), (CGFloat)e);
    }
    for (NSInteger i = 0; i < NGAMES; i++) [self drawCard:i shadow:sh];
    {   /* the chosen city's underline: it slides to the city chosen, its width to that name's */
        CGFloat al = (CGFloat)(1 - pow(1 - [self enterIn:0], 3)); NSRect cr = [self cardRect:realGame]; CGFloat lw = [self cardNameWidth:realGame], tx = NSMidX(cr) - lw / 2;
        if (ulW <= 0 || shot_mode()) { ulX = tx; ulW = lw; ulXv = ulWv = 0; } else { spring_step(&ulX, &ulXv, tx, self.frameDt, 26); spring_step(&ulW, &ulWv, lw, self.frameDt, 26); }
        if (al > 0) { [[accent() colorWithAlphaComponent:al] setFill]; NSRectFillUsingOperation(NSMakeRect(ulX, NSMaxY(cr) - 3, ulW, self.focus == -1 ? 3 : 2), NSCompositingOperationSourceOver); }
        [[text_c() colorWithAlphaComponent:(CGFloat)(0.16 * al)] setFill]; fill_over(NSMakeRect(40, 206, 360, 1));
    }
    [self drawButton:self.playRect title:play_title(g) code:HIT_PLAY primary:YES enabled:g.installed || g.dropin];
    for (NSInteger k = 0; k < (NSInteger)self.tiles.count; k++) [self drawTile:k shadow:sh];
    [self drawButton:self.quitRect title:@"Quit" code:HIT_QUIT primary:NO enabled:YES];
    {   /* the game's line under its screens: who made it, when, the game in a sentence, whether it's ready */
        NSRect r = self.infoRect; double ie = self.open ? 0 : [self rowIn:3];   /* (not under the options panel) */
        double ra = MIN(1.0, (self.t - self.radioT) / 0.25); ie *= self.radioShown ? 1 - ra : (self.radioT > 0 && !self.radioOn ? ra : 1);   /* (the tuner takes its place) */
        ie *= 1 - [self amt:C_PANEL];
        if (ie > 0.002) place([self infoPiece], NSMakePoint(r.origin.x - 8, r.origin.y - 8), (CGFloat)ie);
        if (ie > 0.002 && [g.setupStage isEqual:@"running"]) {   /* the setup's bar, in the game's colour, and the time left */
            CGFloat bx = r.origin.x + 14, by = r.origin.y + 88, bw = r.size.width - 28 - 170, f = (CGFloat)MAX(0.0, MIN(1.0, g.setupPct / 100));
            [[text_c() colorWithAlphaComponent:0.16 * (CGFloat)ie] setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(bx, by, bw, 5) xRadius:2.5 yRadius:2.5] fill];
            [[accent() colorWithAlphaComponent:(CGFloat)ie] setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(bx, by, MAX(5, bw * f), 5) xRadius:2.5 yRadius:2.5] fill];
            NSTimeInterval el = g.setupBegan ? -g.setupBegan.timeIntervalSinceNow : 0; NSString *left = [NSString stringWithFormat:@"%d%%", (int)g.setupPct];
            if (g.setupPct > 8 && el > 8) { int m = (int)ceil(el * (100 - g.setupPct) / g.setupPct / 60); left = [left stringByAppendingString:m <= 1 ? @"  ·  ABOUT A MINUTE" : [NSString stringWithFormat:@"  ·  ABOUT %d MINUTES", m]]; }
            place([self piece:[@"left|" stringByAppendingString:left] size:NSMakeSize(170, 18) draw:^{ draw_text(left, heavy(10.5), accent(), NSMakeRect(4, 2, 164, 14), NSTextAlignmentRight, nil, 1.6); }],
                  NSMakePoint(bx + bw, by - 6), (CGFloat)ie);
        }
    }
    {   /* the hint: the new one crossfading over the last (no flicker as the pointer runs down the lines) */
        NSString *hint = [self currentHint] ?: @"";
        if (![hint isEqualToString:self.hintNow ?: @""]) { self.hintPrev = self.hintNow; self.hintNow = hint; self.hintT = shot_mode() ? -10 : self.t; }
        double hp = MIN(1.0, (self.t - self.hintT) / 0.14); CGFloat ha = (CGFloat)[self rowIn:9];
        if (hp < 1) place([self hintPiece:self.hintPrev], NSMakePoint(40 - 8, H - 34 - 8), ha * (CGFloat)(1 - hp));
        place([self hintPiece:self.hintNow], NSMakePoint(40 - 8, H - 34 - 8), ha * (CGFloat)hp);
    }
    CGFloat pa = [self amt:C_PANEL]; if (pa > 0.002) [self drawPanel:pa];
}
@end

// ---------------------------------------------------------------- updates (the other ports' updater)
enum { UPD_NONE, UPD_CHECKING, UPD_CURRENT, UPD_AVAILABLE, UPD_ERROR };
static NSString *short_commit(NSString *c) { return c.length > 7 ? [c substringToIndex:7] : (c ?: @""); }
static NSString *update_check(NSString *updater)     /* the newest commit of the branch on GitHub; nil if it can't be reached */
{
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater, @"--check"];
    NSPipe *p = [NSPipe pipe]; t.standardOutput = p; t.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (![t launchAndReturnError:nil]) return nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{ if (t.running) [t terminate]; });
    NSData *d = [p.fileHandleForReading readDataToEndOfFile]; [t waitUntilExit];
    NSString *out = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.terminationStatus != 0 || !out.length) return nil;
    if (out.length >= 40) return [out substringToIndex:40];   /* a commit (an app built from source) */
    return [out rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound ? out : nil;   /* a release's tag (the downloaded app) */
}
static NSArray<NSDictionary *> *update_choice(int state, NSString *branch, NSString *built, NSString *latest)
{
    NSString *label = @"Unavailable", *note = @"This copy wasn't installed from the GitHub repository"; BOOL lit = NO;
    switch (state) {
    case UPD_CHECKING: label = @"Checking…"; note = [NSString stringWithFormat:@"Asking GitHub for the newest %@", branch]; break;
    case UPD_CURRENT: label = @"Up to Date"; note = [NSString stringWithFormat:@"%@ %@ · click to check again", branch, short_commit(built)]; break;
    case UPD_AVAILABLE: label = @"Update Ready"; lit = YES; note = [NSString stringWithFormat:@"%@ → %@: click to install (every installed game is rebuilt)", short_commit(built), short_commit(latest)]; break;
    case UPD_ERROR: label = @"Can’t Check"; note = @"GitHub unreachable or not signed in: click to retry"; break;
    }
    return @[@{@"value": @"", @"label": label, @"note": note, @"accent": @(lit)}];
}
static NSString *update_phase(NSString *line, NSString *branch)
{
    if ([branch isEqualToString:@"release"]) {   /* the downloaded app's updater (setup/update.sh) */
        if ([line hasPrefix:@"== downloading "]) return [NSString stringWithFormat:@"Downloading %@ from GitHub", [line substringFromIndex:15]];
        if ([line hasPrefix:@"== unpacking"]) return @"Unpacking it";
        if ([line hasPrefix:@"== installing"]) return @"Installing the new app";
        return nil;
    }
    if ([line hasPrefix:@"== fetching"]) return @"Downloading the update from GitHub";
    if ([line hasPrefix:[NSString stringWithFormat:@"== %@:", branch]]) return [@"Got " stringByAppendingString:[line substringFromIndex:branch.length + 4]];
    if ([line hasPrefix:@"== recompiling "]) {                          /* "== recompiling <game> from <folder> (...)" */
        NSString *rest = [line substringFromIndex:15]; NSRange f = [rest rangeOfString:@" from "];
        return [NSString stringWithFormat:@"Rebuilding %@ from your copy: translating it to native code", f.location != NSNotFound ? [rest substringToIndex:f.location] : rest];
    }
    if ([line hasPrefix:@"== installing"]) return @"Installing the new app";
    return nil;
}
@interface GCTicker : NSObject
@property (copy) void (^fire)(void);
- (void)tick:(CADisplayLink *)link;
@end
@implementation GCTicker
- (void)tick:(CADisplayLink *)link { (void)link; if (self.fire) self.fire(); }
@end
@interface GCBlockTarget : NSObject
@property (copy) void (^fire)(void);
- (void)clicked:(id)b;
@end
@implementation GCBlockTarget
- (void)clicked:(id)b { (void)b; if (self.fire) self.fire(); }
@end
static BOOL update_run(NSWindow *parent, NSString *updater, NSString *branch, NSString *logPath)   /* modal progress; YES when rebuilt */
{
    NSPanel *pn = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 520, 170) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    pn.title = @"Updating";
    NSTextField *title = [NSTextField labelWithString:@"Updating to the newest version"]; title.font = [NSFont boldSystemFontOfSize:14]; title.frame = NSMakeRect(20, 128, 480, 22);
    NSTextField *status = [NSTextField wrappingLabelWithString:@"Starting…"]; status.frame = NSMakeRect(20, 64, 480, 56);
    NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 44, 480, 12)]; spin.indeterminate = YES; [spin startAnimation:nil];
    NSTextField *time = [NSTextField labelWithString:@"A few minutes for each game. Your saves and settings are kept."]; time.font = [NSFont systemFontOfSize:11]; time.textColor = NSColor.secondaryLabelColor; time.frame = NSMakeRect(20, 14, 370, 18);
    NSButton *btn = [NSButton buttonWithTitle:@"Close" target:nil action:nil]; btn.frame = NSMakeRect(400, 8, 100, 30); btn.hidden = YES;
    for (NSView *x in @[title, status, spin, time, btn]) [pn.contentView addSubview:x];
    if (parent) [pn setFrameOrigin:NSMakePoint(NSMidX(parent.frame) - 260, NSMidY(parent.frame) - 85)]; else [pn center];
    [[NSFileManager defaultManager] createFileAtPath:logPath contents:nil attributes:nil];
    NSFileHandle *log = [NSFileHandle fileHandleForWritingAtPath:logPath];
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater];
    NSPipe *pipe = [NSPipe pipe]; t.standardOutput = pipe; t.standardError = pipe;
    NSMutableString *pending = [NSMutableString new], *tail = [NSMutableString new];
    pipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *d = h.availableData; if (!d.length) return;
        [log writeData:d];
        NSString *chunk = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
        @synchronized (pending) {
            [pending appendString:chunk]; NSRange nl;
            while ((nl = [pending rangeOfString:@"\n"]).location != NSNotFound) {
                NSString *line = [pending substringToIndex:nl.location]; [pending deleteCharactersInRange:NSMakeRange(0, nl.location + 1)];
                [tail appendFormat:@"%@\n", line]; if (tail.length > 600) [tail deleteCharactersInRange:NSMakeRange(0, tail.length - 600)];
                NSString *ph = update_phase(line, branch); if (ph) on_main(^{ status.stringValue = ph; });
            }
        }
    };
    __block BOOL ok = NO;
    __attribute__((objc_precise_lifetime)) GCBlockTarget *bt = [GCBlockTarget new];   /* a button's target is weak: kept here */
    bt.fire = ^{ [NSApp stopModal]; }; btn.target = bt; btn.action = @selector(clicked:);
    t.terminationHandler = ^(NSTask *task) {
        int code = task.terminationStatus;
        on_main(^{
            pipe.fileHandleForReading.readabilityHandler = nil; [log closeFile];
            [spin stopAnimation:nil]; spin.hidden = YES; btn.hidden = NO;
            if (code == 0) { ok = YES; title.stringValue = @"Updated"; status.stringValue = @"The new version is installed. The app restarts when you press Restart."; btn.title = @"Restart"; }
            else {
                NSString *last; @synchronized (pending) { last = [[tail componentsSeparatedByString:@"\n"] componentsJoinedByString:@" "]; }
                title.stringValue = @"The update didn't finish";
                status.stringValue = [NSString stringWithFormat:@"Nothing was changed if it stopped before installing. Details: %@  (%@)", logPath, last.length > 160 ? [last substringFromIndex:last.length - 160] : last];
                time.stringValue = @"";
            }
        });
    };
    if (![t launchAndReturnError:nil]) { [log closeFile]; return NO; }
    [pn makeKeyAndOrderFront:nil]; [NSApp runModalForWindow:pn]; [pn orderOut:nil];
    return ok;
}

// ---------------------------------------------------------------- images
static NSString *suite_release;
static NSArray<NSString *> *pending_open;   /* folders dropped on the app before its window was made */   /* the downloaded app: its release's tag (its updater follows releases) */
static NSString *user_home(void) { const char *h = getenv("GTAC_LAUNCHER_HOME") ?: getenv("HOME"); return h && *h ? @(h) : NSHomeDirectory(); }   /* $HOME (tests point it elsewhere) */
static NSImage *image_at(NSArray<NSString *> *dirs, NSString *name)
{
    for (NSString *d in dirs) { NSImage *i = [[NSImage alloc] initWithContentsOfFile:[d stringByAppendingPathComponent:name]]; if (i.size.width > 16) return i; }
    return nil;
}
static NSImage *trimmed(NSImage *img)   /* a logo without its empty margins (Steam's logos sit in 640x360 with differing room) */
{
    CGImageRef cg = [img CGImageForProposedRect:NULL context:nil hints:nil]; if (!cg) return img;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    uint8_t *px = calloc(w * h, 4); if (!px) return img;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(cs);
    if (!ctx) { free(px); return img; }
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    size_t x0 = w, y0 = h, x1 = 0, y1 = 0;
    for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) if (px[(y * w + x) * 4 + 3] > 8) {
        if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
    CGContextRelease(ctx); free(px);
    if (x1 <= x0 || y1 <= y0) return img;
    CGImageRef sub = CGImageCreateWithImageInRect(cg, CGRectMake(x0, y0, x1 - x0 + 1, y1 - y0 + 1));   /* rows from the top */
    NSImage *out = [[NSImage alloc] initWithCGImage:sub size:NSMakeSize(x1 - x0 + 1, y1 - y0 + 1)]; CGImageRelease(sub);
    return out;
}

// ---------------------------------------------------------------- the launcher
static NSInteger index_of(NSArray<NSDictionary *> *c, id v, NSInteger dflt)
{ for (NSUInteger k = 0; k < c.count; k++) if ([c[k][@"value"] isEqual:v]) return (NSInteger)k; return dflt; }
static NSString *licences_folder(void) { return [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"Licenses"]; }
static NSString *val(GCTile *t) { return t.choices[t.index][@"value"]; }
/* the game's video mode for these choices (gta3_launcher.m mode_for): 4:3, as tall as the screen (below the notch's band
 * if so) or the window, in points or (Retina) pixels; "" = as set in the game */
/* the video mode: the display's height (less the notch's band below it, or main.m's 4:3 window), in points or pixels;
 * 4:3 wide, or with Widescreen the display's own shape */
/* the picture's shape for the Widescreen choice: the display's own (the area the picture has), 16:9, or 4:3 */
static double shape_for(NSString *wide, double area)
{ return [wide isEqualToString:@"off"] ? 4.0 / 3 : [wide isEqualToString:@"16:9"] ? 16.0 / 9 : area; }
static NSString *wh(double w, double h) { return [NSString stringWithFormat:@"%dx%d", (int)lround(w) & ~1, (int)lround(h) & ~1]; }
static NSString *fit(double aw, double ah, double shape)   /* the largest size of this shape in aw x ah */
{ return aw / ah > shape ? wh(floor(ah) * shape, floor(ah)) : wh(floor(aw), floor(aw) / shape); }
/* The panel's own pixels: a scaled display mode (a MacBook Pro's "More Space", 2056 x 1329 points = 4112 x 2658 pixels)
 * draws more pixels than the panel has (3456 x 2234) and macOS scales them down. The mode that shows the panel's pixels
 * one to one at twice its points (macOS's default for the display), if it isn't the current one; *pw, *ph its pixels. */
static CGDisplayModeRef native_panel_mode(CGDirectDisplayID d, size_t *pw, size_t *ph)
{
    CFArrayRef modes = CGDisplayCopyAllDisplayModes(d, (__bridge CFDictionaryRef)@{(__bridge id)kCGDisplayShowDuplicateLowResolutionModes: @YES});
    if (!modes) return NULL;
    size_t nw = 0, nh = 0; CFIndex n = CFArrayGetCount(modes);
    for (CFIndex i = 0; i < n; i++) { CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if ((CGDisplayModeGetIOFlags(m) & 0x02000000) && CGDisplayModeGetPixelWidth(m) > nw) { nw = CGDisplayModeGetPixelWidth(m); nh = CGDisplayModeGetPixelHeight(m); } }   /* kDisplayModeNativeFlag */
    CGDisplayModeRef cur = CGDisplayCopyDisplayMode(d), best = NULL; double cr = cur ? CGDisplayModeGetRefreshRate(cur) : 0;
    for (CFIndex i = 0; nw && i < n; i++) { CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, i);
        if (CGDisplayModeGetPixelWidth(m) != nw || CGDisplayModeGetPixelHeight(m) != nh || CGDisplayModeGetWidth(m) * 2 != nw || !CGDisplayModeIsUsableForDesktopGUI(m)) continue;
        if (!best || fabs(CGDisplayModeGetRefreshRate(m) - cr) < fabs(CGDisplayModeGetRefreshRate(best) - cr)) best = m; }
    if (best && cur && CGDisplayModeGetPixelWidth(cur) == nw && CGDisplayModeGetPixelHeight(cur) == nh) best = NULL;   /* already one to one */
    if (best) { CGDisplayModeRetain(best); if (pw) *pw = nw; if (ph) *ph = nh; }
    if (cur) CGDisplayModeRelease(cur); CFRelease(modes);
    return best;
}
static NSString *mode_for(NSString *display, NSString *notch, NSString *res, NSString *wide)
{
    if ([res isEqualToString:@"game"]) return @"";
    NSScreen *s = NSScreen.mainScreen; CGFloat top = 0; if (@available(macOS 12.0, *)) top = s.safeAreaInsets.top;
    BOOL win = [display isEqualToString:@"window"];
    CGFloat band = !win && ![notch isEqualToString:@"around"] ? top : 0;
    double shape = shape_for(wide, s.frame.size.width / (s.frame.size.height - band));   /* the area the picture has */
    CGFloat w = s.frame.size.width, h = s.frame.size.height - band;
    if (win) { h = floor(s.visibleFrame.size.height * 0.78) - 28; w = s.visibleFrame.size.width * 0.9; }   /* main.m's window */
    if ([res isEqualToString:@"native"] && !win) {   /* the panel's pixels (the display switched while the game runs); the notch's
                                                         band is the same height of glass */
        size_t pw = 0, ph = 0; CGDisplayModeRef m = native_panel_mode([s.deviceDescription[@"NSScreenNumber"] unsignedIntValue], &pw, &ph);
        if (m) { CGDisplayModeRelease(m); double k = (double)ph / (s.frame.size.height * s.backingScaleFactor);
                 return fit(pw, ph - band * s.backingScaleFactor * k, shape_for(wide, pw / (ph - band * s.backingScaleFactor * k))); }
        res = @"retina";
    }
    if ([res isEqualToString:@"retina"] || [res isEqualToString:@"native"]) { w *= s.backingScaleFactor; h *= s.backingScaleFactor; }
    if (h < 480) return @"640x480";
    return fit(w, h, shape);
}
/* every shape of this display for the games' own Resolution lists: its whole height and below the notch, the display's
 * shape, 16:9, 16:10 and 4:3, in points and (Retina) pixels */
static NSString *modes_for_display(void)
{
    NSScreen *s = NSScreen.mainScreen; NSMutableOrderedSet *m = [NSMutableOrderedSet orderedSet];
    CGFloat top = 0; if (@available(macOS 12.0, *)) top = s.safeAreaInsets.top;
    for (int px = 0; px < (s.backingScaleFactor > 1 ? 2 : 1); px++) {
        double sc = px ? s.backingScaleFactor : 1, W = s.frame.size.width * sc;
        for (int below = 0; below < (top > 0 ? 2 : 1); below++) {
            double Hh = (s.frame.size.height - (below ? top : 0)) * sc;
            for (NSNumber *a in @[@(W / Hh), @(16.0 / 9), @(16.0 / 10), @(4.0 / 3)]) [m addObject:fit(W, Hh, a.doubleValue)];
        }
    }
    return [m.array componentsJoinedByString:@","];
}
/* a station's logo made ready once: San Andreas draws its on a black square (the in-car icon); the black taken out with
 * a soft edge so every game's float the same; then scaled up with Lanczos to the tuner's size at 2x (the textures
 * are 64 or 128 pixels), a light sharpen after */
enum { LOGO_PAD = 22 };
static NSImage *logo_prep(NSImage *img, BOOL keyBlack)
{
    CGImageRef cg = [img CGImageForProposedRect:NULL context:nil hints:nil]; if (!cg) return img;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg); NSMutableData *buf = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!c) { CGColorSpaceRelease(cs); return img; }
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg);
    if (keyBlack) { uint8_t *q = buf.mutableBytes;
        for (size_t i = 0; i < w * h; i++, q += 4) { double m = MAX(q[0], MAX(q[1], q[2])) / 255.0, k = MIN(1.0, MAX(0.0, (m - 0.035) / 0.12)); k = k * k * (3 - 2 * k);
            for (int j = 0; j < 4; j++) q[j] = (uint8_t)lround(q[j] * k); } }
    CGImageRef keyed = CGBitmapContextCreateImage(c); CGContextRelease(c);
    CIImage *in = [CIImage imageWithCGImage:keyed]; double sc = 150.0 / MAX(w, h);
    CIImage *up = [[in imageByApplyingFilter:@"CILanczosScaleTransform" withInputParameters:@{kCIInputScaleKey: @(sc), kCIInputAspectRatioKey: @1}]
                   imageByApplyingFilter:@"CISharpenLuminance" withInputParameters:@{kCIInputSharpnessKey: @0.3}];
    static CIContext *cx; if (!cx) cx = [CIContext contextWithOptions:@{kCIContextWorkingColorSpace: (__bridge id)cs}];
    CGImageRef big = [cx createCGImage:up fromRect:CGRectMake(0, 0, round(w * sc), round(h * sc))]; CGImageRelease(keyed); CGColorSpaceRelease(cs);
    if (!big) return img;
    NSSize os = NSMakeSize(round(w * sc), round(h * sc)); NSImage *o = [[NSImage alloc] initWithCGImage:big size:os]; CGImageRelease(big);
    return offscreen(NSMakeSize(os.width + 2 * LOGO_PAD, os.height + 2 * LOGO_PAD), 1, ^{   /* its drop shadow drawn in once (not blurred every frame) */
        NSShadow *sh = [NSShadow new]; sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.8]; sh.shadowOffset = NSMakeSize(0, -5); sh.shadowBlurRadius = 14;
        [NSGraphicsContext saveGraphicsState]; [sh set];
        [o drawInRect:NSMakeRect(LOGO_PAD, LOGO_PAD, os.width, os.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState]; });
}
static NSAlert *alert(NSString *msg, NSString *info) { NSAlert *a = [NSAlert new]; a.messageText = msg; a.informativeText = info; return a; }

@interface Launcher : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window; @property (strong) GCLaunchView *view;
@property (strong) GCTile *display, *notch, *resolution, *vsync, *wide, *hud, *aa, *aniso, *depth, *fps, *light, *bright, *contrast, *sat, *gamma, *controls, *look, *invert, *updates, *crash;
@property NSString *home, *plistPath;
@property (strong) NSMutableDictionary *perGame; @property NSInteger settingsGame;   /* every row but Display and Notch is kept for each game */
@property (strong) NSArray<GCTile *> *gameTiles; @property (strong) NSArray<NSString *> *gameKeys;
@property (strong) CADisplayLink *link;   /* the window's frames */
@property BOOL opening;   /* a game is being opened: see applicationShouldTerminateAfterLastWindowClosed */
@end

@implementation Launcher
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    if (getenv("GTAC_LAUNCHER_DROP") && !pending_open) pending_open = @[@(getenv("GTAC_LAUNCHER_DROP"))];   /* development: what a drop on the app does */
    self.home = [user_home() stringByAppendingPathComponent:@"Games/GTAClassics"];
    self.plistPath = [self.home stringByAppendingPathComponent:@"launcher.plist"];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:self.plistPath] ?: @{};
    NSString *macos = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent, *res = NSBundle.mainBundle.resourcePath ?: @"";
    NSDictionary *installed = [NSDictionary dictionaryWithContentsOfFile:[res stringByAppendingPathComponent:@"games.plist"]] ?: @{};
    NSFileManager *fm = NSFileManager.defaultManager;

    NSMutableArray<GCGame *> *games = [NSMutableArray array];
    for (int i = 0; i < NGAMES; i++) {
        const GameDef *d = &GAMES[i]; NSDictionary *e = installed[@(d->id)];
        GCGame *g = [GCGame new]; g.def = d;
        g.data = e[@"data"] ?: [user_home() stringByAppendingPathComponent:[@"Games" stringByAppendingPathComponent:@(d->dataDir)]];
        g.game = e[@"game"] ?: [g.data stringByAppendingPathComponent:[@"game-files" stringByAppendingPathComponent:@(d->folder)]];
        g.built = e[@"built"] ?: @"";
        g.binPath = [macos stringByAppendingPathComponent:e[@"bin"] ?: @(d->bin)];
        g.exePath = [res stringByAppendingPathComponent:e[@"exe"] ?: @(d->exe)];
        g.installed = e && [fm isExecutableFileAtPath:g.binPath] && [fm fileExistsAtPath:g.exePath];
        NSData *sj = [NSData dataWithContentsOfFile:[res stringByAppendingPathComponent:[NSString stringWithFormat:@"setup/%s.json", d->bin]]];
        NSDictionary *sc = sj ? [NSJSONSerialization JSONObjectWithData:sj options:0 error:nil] : nil;
        if (sc) {   /* the downloaded app (make_suite.sh): each game set up by its own binary into ~/Games/<folder> (setup/setup_ui.m) */
            NSString *root = [user_home() stringByAppendingPathComponent:[@"Games" stringByAppendingPathComponent:sc[@"folder"]]];
            g.dropin = YES; g.data = root; g.game = [root stringByAppendingPathComponent:@"game-files"];
            g.libDir = [root stringByAppendingPathComponent:@"recomp"]; g.exePath = [g.libDir stringByAppendingPathComponent:@(d->exe)];
            g.binPath = [macos stringByAppendingPathComponent:@(d->bin)]; g.built = sc[@"release"] ?: @"";
            NSData *rj = [NSData dataWithContentsOfFile:[g.libDir stringByAppendingPathComponent:@"ready.json"]];
            NSDictionary *ready = rj ? [NSJSONSerialization JSONObjectWithData:rj options:0 error:nil] : nil;
            g.installed = [ready[@"code"] isEqual:sc[@"code"]] && [fm fileExistsAtPath:[g.libDir stringByAppendingPathComponent:@"libgame.dylib"]]
                          && [fm fileExistsAtPath:g.exePath] && [fm isExecutableFileAtPath:g.binPath];   /* else Set Up (re)builds it */
            g.hasCopy = !g.installed && [fm fileExistsAtPath:[g.game stringByAppendingPathComponent:sc[@"exe"] ?: @(d->exe)]];   /* set up by an earlier version: rebuilt */
            g.setupMinutes = [sc[@"minutes"] intValue];
            const char *fake = getenv("GTAC_LAUNCHER_SETUP");   /* development: a shot of a setup state, <stage>|<pct>|<text> */
            if (fake && *fake) { NSArray *f = [@(fake) componentsSeparatedByString:@"|"]; g.setupStage = [f[0] length] ? f[0] : nil;
                g.setupPct = f.count > 1 ? [f[1] doubleValue] : 0; g.setupText = f.count > 2 ? f[2] : nil; g.setupBegan = [NSDate dateWithTimeIntervalSinceNow:-120];
                if ([g.setupStage isEqual:@"found"]) { g.setupFound = [NSString stringWithFormat:@"%@/Library/Application Support/Steam/steamapps/common/%s", user_home(), d->folder]; g.setupVersion = @"Steam (Mac, 12250)"; } }
            suite_release = g.built;
        }
        NSArray *art = @[[res stringByAppendingPathComponent:[@"art" stringByAppendingPathComponent:@(d->id)]],
                         [self.home stringByAppendingPathComponent:[@"art" stringByAppendingPathComponent:@(d->id)]], [g.data stringByAppendingPathComponent:@"art"]];
        g.hero = image_at(art, @"hero.jpg"); g.card = ready(image_at(art, @"scene-2.jpg") ?: image_at(art, @"slide-2.jpg"), 1000) ?: image_at(art, @"shot1.jpg");   /* (a full-size slide: sharp on the card) */
        {   /* the slides: the store's screenshots at their original size (else an older folder's 1920x1080 copies, else the small ones, Steam's key art first); the capsule */
            NSMutableArray *sc = [NSMutableArray array];
            for (int k = 1; k <= 8; k++) { NSImage *im = ready(image_at(art, [NSString stringWithFormat:@"scene-%d.jpg", k]), 1920); if (im) [sc addObject:im]; }   /* (1600x1200, 1920x1200: filling 1920x1320 pixels) */
            if (sc.count < 2) for (int k = 1; k <= 8; k++) { NSImage *im = ready(image_at(art, [NSString stringWithFormat:@"slide-%d.jpg", k]), 1600); if (im) [sc addObject:im]; }
            if (sc.count < 2 && g.hero) [sc insertObject:ready(g.hero, 2000) atIndex:0];   /* (the wide key art only without the slides: 620 high, it is soft filling the window) */
            if (sc.count < 2) for (int k = 1; k <= 3; k++) { NSImage *im = ready(image_at(art, [NSString stringWithFormat:@"shot%d.jpg", k]), 1000); if (im) [sc addObject:im]; }
            g.scenes = sc; g.portrait = ready(image_at(art, @"portrait.jpg") ?: g.hero, 900);
        }
        NSImage *logo = image_at(art, @"logo.png"); g.logo = logo ? trimmed(logo) : nil;
        if (!getenv("GTAC_NO_LOADSC")) {   /* the game's own loading screens, from the player's copy, and their glows */
            g.loads = loading_screens(g.game); NSMutableArray *gl = [NSMutableArray array], *fo = [NSMutableArray array];
            for (NSImage *i in g.loads) { [gl addObject:glow_of(i) ?: i]; [fo addObject:@(subject_x(i))]; } g.glows = gl; g.focus = fo;
            for (NSString *sub in @[@"txd", @"models/txd"]) { NSString *dd = g.game; for (NSString *part in [sub componentsSeparatedByString:@"/"]) dd = dd ? find_ci_in(dd, part) : nil;
                NSString *f0 = dd ? find_ci_in(dd, @"loadsc0.txd") : nil; if (f0) { NSImage *t0 = txd_first(f0); if (t0) { NSImage *sh0 = screen_shape(t0);   /* the collage, without its legal lines and badges below */
                    CGImageRef c0 = [sh0 CGImageForProposedRect:NULL context:nil hints:nil]; size_t cw0 = CGImageGetWidth(c0), ch0 = CGImageGetHeight(c0);
                    NSMutableData *buf = [NSMutableData dataWithLength:cw0 * ch0 * 4]; CGColorSpaceRef cs0 = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
                    CGContextRef bc = CGBitmapContextCreate(buf.mutableBytes, cw0, ch0, 8, cw0 * 4, cs0, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big); CGColorSpaceRelease(cs0);
                    CGContextDrawImage(bc, CGRectMake(0, 0, cw0, ch0), c0); CGContextRelease(bc); const uint8_t *q = buf.bytes;
                    double (^rich)(size_t) = ^double(size_t y) {   /* how much of a row is coloured art (the collage), not black, white or grey small print */
                        size_t n = 0; for (size_t x = 0; x < cw0; x++) { const uint8_t *r = q + (y * cw0 + x) * 4; int mx = MAX(r[0], MAX(r[1], r[2])), mn = MIN(r[0], MIN(r[1], r[2])), l = (r[0] + r[1] + r[2]) / 3;
                            if (mx - mn > 45 || (l > 60 && l < 200 && mx - mn > 20)) n++; } return (double)n / cw0; };
                    size_t y0 = 0, y1 = ch0; while (y0 < ch0 / 3 && rich(y0) < 0.08) y0++;
                    while (y1 > ch0 / 2 && rich(y1 - 1) < 0.25) y1--;               /* (up from the foot to the collage's last full row) */
                    CGImageRef cut = CGImageCreateWithImageInRect(c0, CGRectMake(0, y0, cw0, y1 - y0));
                    if (cut) { g.titleCard = [[NSImage alloc] initWithCGImage:cut size:NSMakeSize(sh0.size.width, sh0.size.height * (y1 - y0) / ch0)]; CGImageRelease(cut); } } break; } }
            BOOL three = !strcmp(d->id, "gta3");                       /* III: font1 its titles, font2 its menus; Vice City, San Andreas: the other way */
            g.titleFont = game_font(g.game, three ? @"font1" : @"font2"); g.menuFont = game_font(g.game, three ? @"font2" : @"font1");
            g.menuFont.kern = three ? 0.06 : 0; g.titleFont.kern = 0;
            if (!strcmp(d->id, "vc") && g.titleFont) {   /* Vice City's script: its t's crossbar and tail curl over the next letter, as the game sets it; the advance stops short of them */
                GFont *tf = g.titleFont; tf.stems = YES; for (int i = 0; i < 224; i++) tf->adv[i] = tf->wid[i];
                tf->adv['t' - 32] = tf->wid['t' - 32] * 0.62;
            }   /* (III's wide italic: a touch on its worst capital pairs; the others as drawn) */
        }
        {   /* its radio: the stations in its audio folder, their logos from its front end */
            NSMutableArray *sts = [NSMutableArray array];
            for (NSDictionary *d0 in gcr_stations(i, g.game)) { NSMutableDictionary *m = [d0 mutableCopy]; NSImage *li = [d0[@"txd"] length] ? txd_texture(d0[@"txd"], d0[@"logo"]) : nil; if (li) { m[@"image"] = logo_prep(li, i == 2); m[@"pad"] = @(LOGO_PAD); } [sts addObject:m]; }
            g.stations = sts; NSString *pick = [saved[@"radio"] isKindOfClass:NSDictionary.class] ? saved[@"radio"][@(d->id)] : nil;
            for (NSUInteger k = 0; k < sts.count; k++) if ([sts[k][@"name"] isEqual:pick]) g.radioSel = (NSInteger)k;
        }
        [games addObject:g];
    }
    if (getenv("GTAC_RADIO_TEST")) {   /* development: every station of each game decoded for a while (no sound out) */
        int bad = 0; for (GCGame *g in games) bad += gcr_test((int)(g.def - GAMES), g.game, atof(getenv("GTAC_RADIO_TEST"))); exit(bad ? 1 : 0);
    }

    GCLaunchView *v = [[GCLaunchView alloc] initWithFrame:NSMakeRect(0, 0, W, H)]; self.view = v; [v registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    v.hover = v.pressed = HIT_NONE; v.focus = -1; v.games = games;
    NSInteger first = 0; while (first < NGAMES - 1 && !games[first].installed) first++;
    v.game = 0; for (int i = 0; i < NGAMES; i++) if ([saved[@"game"] isEqual:@(GAMES[i].id)]) v.game = i;
    if (!saved[@"game"] || !games[v.game].installed) v.game = games[first].installed ? first : v.game;
    v.hint = @"←/→ choose a game · ↑/↓ settings · Return plays · Esc quits";

    NSScreen *scr = NSScreen.mainScreen;
    CGFloat notchH = 0; if (@available(macOS 12.0, *)) notchH = scr.safeAreaInsets.top;
    GCTile *display = self.display = [GCTile new], *notch = self.notch = [GCTile new], *resTile = self.resolution = [GCTile new], *vsync = self.vsync = [GCTile new];
    display.title = @"Display";
    display.choices = @[@{@"value": @"fullscreen", @"label": @"Full Screen", @"note": @"The whole display, the Dock and menu bar out of the way: Game Mode on"},
                        @{@"value": @"window", @"label": @"Window", @"note": @"A window on the desktop (4:3, resizable); ⌘-Tab and the Dock as usual"}];
    display.index = index_of(display.choices, saved[@"display"], 0);
    notch.title = @"Notch";
    notch.choices = @[@{@"value": @"below", @"label": @"Below It", @"note": @"The picture under the camera housing, the band above it black"},
                      @{@"value": @"around", @"label": @"Around It", @"note": @"The whole display's height: the notch over the top of the picture"}];
    notch.index = notchH > 0 ? index_of(notch.choices, saved[@"notch"], 0) : 0;
    resTile.title = @"Resolution";
    resTile.choices = @[@{@"value": @"standard", @"label": @"Standard", @"note": [NSString stringWithFormat:@"Display height in points (%@), scaled up by macOS", mode_for(@"fullscreen", @"around", @"standard", @"on")]},
                        @{@"value": @"retina", @"label": @"Retina", @"note": [NSString stringWithFormat:@"Every pixel (%@ full screen): the sharpest picture", mode_for(@"fullscreen", @"around", @"retina", @"on")]},
                        @{@"value": @"game", @"label": @"As Set in Game", @"note": @"Each game's own display menu decides (640 × 480 at first)"}];
    if (scr.backingScaleFactor <= 1) resTile.choices = @[resTile.choices[0], resTile.choices[2]];
    {   size_t pw = 0, ph = 0; CGDisplayModeRef m = native_panel_mode([scr.deviceDescription[@"NSScreenNumber"] unsignedIntValue], &pw, &ph);
        if (m) { CGDisplayModeRelease(m);   /* a scaled mode: the panel's own pixels, a mode switch while the game runs */
            NSMutableArray *c = [resTile.choices mutableCopy];
            [c insertObject:@{@"value": @"native", @"label": @"Native", @"short": @"Native",
                              @"note": [NSString stringWithFormat:@"The panel's own %zu × %zu pixels, one to one (the display switches while you play)", pw, ph]} atIndex:2];
            resTile.choices = c; } }
    resTile.index = index_of(resTile.choices, saved[@"resolution"], 0);
    NSInteger hz = scr.maximumFramesPerSecond; if (hz <= 0) hz = 60;
    vsync.title = @"VSync";
    vsync.choices = @[@{@"value": @"1", @"label": @"On", @"short": @"VSync", @"note": [NSString stringWithFormat:@"Frames paced to the display's %ld Hz: no tearing", (long)hz]},
                      @{@"value": @"0", @"label": @"Off", @"short": @"No VSync", @"note": @"Frames shown as soon as they're drawn: lowest latency, may tear"}];
    vsync.index = index_of(vsync.choices, saved[@"vsync"], 0);
    GCTile *wide = self.wide = [GCTile new];
    double shapeFull = scr.frame.size.width / (scr.frame.size.height - notchH);
    NSString *shapeName = fabs(shapeFull - 16.0 / 10) < 0.02 ? @"16:10" : fabs(shapeFull - 16.0 / 9) < 0.02 ? @"16:9" : [NSString stringWithFormat:@"%.2f:1", shapeFull];
    wide.title = @"Widescreen";
    wide.choices = @[@{@"value": @"on", @"label": [NSString stringWithFormat:@"Display (%@)", shapeName], @"short": @"Widescreen",
                       @"note": @"The display's own shape, filled: a wider view (the 4:3 height kept), the HUD in the corners"},
                     @{@"value": @"16:9", @"label": @"16:9", @"short": @"16:9",
                       @"note": fabs(shapeFull - 16.0 / 9) < 0.02 ? @"A true 16:9 picture: a wider view, the HUD in the corners" : @"A true 16:9 picture (thin black bars above and below on this display)"},
                     @{@"value": @"off", @"label": @"Off (4:3)", @"short": @"4:3", @"note": @"As the games were made: 4:3, black bars at the sides"}];
    NSString *savedWide = saved[@"wide"]; if ([savedWide isEqual:@"center"]) savedWide = @"on";   /* (an older choice: centred HUD) */
    wide.index = index_of(wide.choices, savedWide, 0);
    GCTile *hud = self.hud = [GCTile new];
    hud.title = @"HUD";
    hud.choices = @[@{@"value": @"anchor", @"label": @"Corners", @"note": @"Radar, health, money and stars at the screen's corners, in their own shape"},
                    @{@"value": @"center", @"label": @"Centred 4:3", @"note": @"The HUD in a 4:3 frame in the middle, as on a 4:3 screen"}];
    hud.index = index_of(hud.choices, saved[@"hud"] ?: ([saved[@"wide"] isEqual:@"center"] ? @"center" : @"anchor"), 0);
    GCTile *depth = self.depth = [GCTile new];
    depth.title = @"Colour";
    depth.choices = @[@{@"value": @"32", @"label": @"32-Bit", @"note": @"Full colour"},
                      @{@"value": @"16", @"label": @"16-Bit", @"note": @"As a 16-bit screen showed it: fewer colours, dithered (the games' x 16 modes)"}];
    depth.index = index_of(depth.choices, saved[@"depth"], 0);
    GCTile *aa = self.aa = [GCTile new];
    aa.title = @"Anti-Aliasing";
    {   NSMutableArray *c = [NSMutableArray arrayWithObject:@{@"value": @"1", @"label": @"Off", @"note": @"Edges as drawn"}];
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        for (int n = 2; n <= 8; n *= 2) if ([dev supportsTextureSampleCount:(NSUInteger)n])
            [c addObject:@{@"value": [NSString stringWithFormat:@"%d", n], @"label": [NSString stringWithFormat:@"%dx MSAA", n],
                           @"note": n >= 4 ? @"4 samples a pixel: the smoothest edges (an M1 Pro holds about 120 in all three at Retina sizes)"
                                           : @"2 samples a pixel: smooth edges at little cost (San Andreas: also its own Display Setup)"}];
        aa.choices = c; }
    aa.index = index_of(aa.choices, saved[@"aa"], aa.choices.count > 1 ? 1 : 0);   /* 2x unless chosen */
    GCTile *aniso = self.aniso = [GCTile new];
    aniso.title = @"Texture Filtering";
    aniso.choices = @[@{@"value": @"16", @"label": @"16x Anisotropic", @"short": @"16x filtering", @"note": @"Roads and walls seen at a slant: steady into the distance instead of shimmering"},
                      @{@"value": @"4", @"label": @"4x Anisotropic", @"short": @"4x filtering", @"note": @"Less shimmer at a slant than as released, a little lighter on the GPU"},
                      @{@"value": @"1", @"label": @"Off (As Released)", @"short": @"Trilinear", @"note": @"As released: distant ground shimmers as you move (San Andreas' own 16x on its main textures stays)"}];
    aniso.index = index_of(aniso.choices, saved[@"aniso"], 0);
    GCTile *fps = self.fps = [GCTile new];
    fps.title = @"Frame Rate";
    fps.choices = @[@{@"value": @"60", @"label": @"60", @"short": @"60 fps", @"note": @"Twice the original rate, timers and effects at 30's pace (the game's Frame Limiter off: the display's rate)"},
                    @{@"value": [NSString stringWithFormat:@"%ld", (long)hz], @"label": [NSString stringWithFormat:@"%ld (Display)", (long)hz], @"short": [NSString stringWithFormat:@"%ld fps", (long)hz],
                      @"note": @"As fast as the display shows: smoothest (San Andreas' physics have quirks this high)"},
                    @{@"value": @"30", @"label": @"30 (Original)", @"short": @"30 fps", @"note": @"The games' own frame limiter, as released"}];
    if (hz <= 60) fps.choices = @[fps.choices[0], fps.choices[2]];
    fps.index = index_of(fps.choices, saved[@"fps"], 0);
    GCTile *light = self.light = [GCTile new];
    light.title = @"Lighting";
    light.choices = @[@{@"value": @"ps2", @"label": @"PS2", @"short": @"PS2 light", @"note": @"As on the PS2: San Andreas' warm colour filter, cars and people lit without washing out"},
                      @{@"value": @"pc", @"label": @"PC (As Released)", @"short": @"PC light", @"note": @"The PC versions' own lighting and colour filter (brighter, flatter)"}];
    light.index = index_of(light.choices, saved[@"light"], 0);
    GCTile *controls = self.controls = [GCTile new];
    controls.title = @"Controls";
    controls.choices = @[@{@"value": @"classic", @"label": @"Classic (PS2)", @"short": @"Classic pad",
                           @"note": @"The PS2's layout: A sprint and accelerate, X jump and brake, B fire, RB target"},
                         @{@"value": @"modern", @"label": @"Modern", @"short": @"Modern pad",
                           @"note": @"Right stick turns the camera round you, left stick runs as on the PS2; RT / LT accelerate and brake as far as pressed"}];
    controls.index = index_of(controls.choices, saved[@"controls"], 0);
    GCTile *look = self.look = [GCTile new];
    look.title = @"Look Speed";
    look.choices = @[@{@"value": @"350", @"label": @"Slowest", @"short": @"Look slowest", @"note": @"Modern: the right stick turns the camera very gently"},
                     @{@"value": @"500", @"label": @"Slower", @"short": @"Look slower", @"note": @"Modern: a gentler camera than Slow"},
                     @{@"value": @"650", @"label": @"Slow", @"short": @"Look slow", @"note": @"Modern: the right stick turns the camera slowly (fine aim)"},
                     @{@"value": @"900", @"label": @"Normal", @"short": @"Look normal", @"note": @"Modern: how fast the right stick turns the camera"},
                     @{@"value": @"1400", @"label": @"High", @"short": @"Look high", @"note": @"Modern: a quicker camera"},
                     @{@"value": @"2000", @"label": @"Very High", @"short": @"Look very high", @"note": @"Modern: quicker still"},
                     @{@"value": @"2800", @"label": @"Highest", @"short": @"Look highest", @"note": @"Modern: the quickest camera"}];
    look.index = index_of(look.choices, saved[@"look"], 3);
    GCTile *invert = self.invert = [GCTile new];
    invert.title = @"Invert Look";
    invert.choices = @[@{@"value": @"0", @"label": @"Off", @"note": @"Up on the right stick looks up (Classic: as the games did: GTA III and Vice City look down)"},
                       @{@"value": @"1", @"label": @"On", @"note": @"Up and down on the right stick the other way round, Classic and Modern"}];
    invert.index = index_of(invert.choices, saved[@"invert"], 0);
    /* the picture: adjusted as it goes to the screen (renderer.m fs_present), as a TV's own settings */
    NSArray *(^steps)(NSArray *, NSString *(^)(NSString *), NSString *, NSString *) = ^NSArray *(NSArray *vals, NSString *(^lab)(NSString *), NSString *made, NSString *note) {
        NSMutableArray *c = [NSMutableArray array];
        for (NSString *x in vals) [c addObject:@{@"value": x, @"label": [x isEqual:made] ? [lab(x) stringByAppendingString:@" (As Made)"] : lab(x), @"short": lab(x), @"note": note}];
        return c;
    };
    NSString *(^signedPct)(NSString *) = ^NSString *(NSString *x) { int n = x.intValue; return n > 0 ? [NSString stringWithFormat:@"+%d%%", n] : n < 0 ? [NSString stringWithFormat:@"\u2212%d%%", -n] : @"0%"; };
    NSString *(^pct)(NSString *) = ^NSString *(NSString *x) { return [x stringByAppendingString:@"%"]; };
    GCTile *bright = self.bright = [GCTile new]; bright.title = @"Brightness";
    bright.choices = steps(@[@"-20", @"-15", @"-10", @"-5", @"0", @"5", @"10", @"15", @"20"], signedPct, @"0", @"The whole picture lighter or darker (the game's own Brightness in its menu still works too)");
    bright.index = index_of(bright.choices, saved[@"bright"], 4);
    GCTile *contrast = self.contrast = [GCTile new]; contrast.title = @"Contrast";
    contrast.choices = steps(@[@"70", @"80", @"90", @"100", @"110", @"120", @"130"], pct, @"100", @"The darks darker and the lights lighter (above 100%), or the picture flatter (below)");
    contrast.index = index_of(contrast.choices, saved[@"contrast"], 3);
    GCTile *sat = self.sat = [GCTile new]; sat.title = @"Saturation";
    sat.choices = steps(@[@"0", @"50", @"60", @"70", @"80", @"90", @"100", @"110", @"120", @"130", @"140", @"150"], pct, @"100", @"How strong the colours are: 0% is black and white");
    sat.index = index_of(sat.choices, saved[@"sat"], 6);
    GCTile *gam = self.gamma = [GCTile new]; gam.title = @"Gamma";
    gam.choices = steps(@[@"0.7", @"0.8", @"0.9", @"1.0", @"1.1", @"1.2", @"1.3"], ^NSString *(NSString *x) { return x; }, @"1.0", @"The middle tones: higher lifts the shadows without washing out the brightest parts");
    gam.index = index_of(gam.choices, saved[@"gamma"], 3);
    v.rows = notchH > 0 ? @[display, notch, resTile, depth, wide, hud, aa, aniso, vsync, fps, light, bright, contrast, sat, gam, controls, look, invert] : @[display, resTile, depth, wide, hud, aa, aniso, vsync, fps, light, bright, contrast, sat, gam, controls, look, invert];
    /* Every row but Display and Notch is kept for each game (San Andreas may want 2x antialiasing or 60 while GTA III and
     * Vice City run at 4x and the display's rate), each seeded from the one setting an older launcher kept */
    self.gameTiles = @[resTile, depth, wide, hud, aa, aniso, vsync, fps, light, bright, contrast, sat, gam, controls, look, invert];
    self.gameKeys = @[@"resolution", @"depth", @"wide", @"hud", @"aa", @"aniso", @"vsync", @"fps", @"light", @"bright", @"contrast", @"sat", @"gamma", @"controls", @"look", @"invert"];
    {   NSDictionary *per = [saved[@"per_game"] isKindOfClass:NSDictionary.class] ? saved[@"per_game"] : @{};
        NSDictionary *oldFps = [saved[@"fps_by_game"] isKindOfClass:NSDictionary.class] ? saved[@"fps_by_game"] : @{};
        self.perGame = [NSMutableDictionary new];
        for (int i = 0; i < NGAMES; i++) {
            NSString *gid = @(GAMES[i].id);
            NSMutableDictionary *d = [per[gid] isKindOfClass:NSDictionary.class] ? [per[gid] mutableCopy] : [NSMutableDictionary new];
            if (!saved[@"look_v2"] && [d[@"look"] isEqual:@"1400"]) d[@"look"] = @"900";   /* the old Normal: Normal is slower now (1400 is High) */
            for (NSUInteger k = 0; k < self.gameKeys.count; k++)
                if (!d[self.gameKeys[k]]) d[self.gameKeys[k]] = [self.gameKeys[k] isEqual:@"fps"] && oldFps[gid] ? oldFps[gid] : val(self.gameTiles[k]);
            self.perGame[gid] = d;
        }
        self.settingsGame = v.game; [self loadGameSettings];
    }

    GCTile *gfx = [GCTile new]; gfx.title = @"Advanced Options"; gfx.wide = YES;
    gfx.choices = @[@{@"value": @"", @"label": @"", @"note": @"Display, resolution, widescreen, anti-aliasing, frame rate, lighting, picture, controls and look speed (kept for each game)"}];
    gfx.summary = ^NSString * {
        NSMutableArray *a = [NSMutableArray array];
        for (GCTile *t in @[display, resTile, wide, fps]) [a addObject:t.choices[t.index][@"short"] ?: t.choices[t.index][@"label"]];
        return [a componentsJoinedByString:@"  ·  "];
    };
    NSArray<GCTile *> *gfxRows = v.rows;
    __weak GCLaunchView *wv = v; gfx.activate = ^{ wv.rows = gfxRows; wv.panelTitle = nil; wv.panelCaption = nil; [wv openPanel]; };
    /* the crash log (crash_log.h): one row and what it keeps, in a panel of its own; Play passes it on as CRASH_LOG */
    NSArray *cc = crashlog_choices();
    GCTile *crash = self.crash = [GCTile new]; crash.title = @"Crash Log";
    crash.choices = @[@{@"value": @"on", @"label": @"On", @"note": cc[0][@"note"]}, @{@"value": @"off", @"label": @"Off", @"note": cc[1][@"note"]}];
    crash.index = crashlog_pref_on(saved) ? 0 : 1;
    __weak GCTile *wcr = crash;
    crash.summary = ^NSString * { return wcr.index ? @"Off" : @"On"; };
    crash.activate = ^{ GCTile *c = wcr; if (!c) return; wv.rows = @[c]; wv.panelTitle = @"CRASH LOG"; wv.panelCaption = CRASHLOG_CAPTION; [wv openPanel]; };
    NSString *(^userFiles)(GCGame *) = ^NSString *(GCGame *g) {
        return [g.data stringByAppendingPathComponent:[@"drive_c/Users/player/Documents" stringByAppendingPathComponent:@(g.def->userFiles)]];
    };
    GCTile *saves = [GCTile new]; saves.title = @"Saves";
    saves.current = ^NSDictionary * {
        GCGame *g = wv.chosen;
        if (!g.installed) return @{@"label": @"—", @"off": @YES, @"note": [NSString stringWithFormat:@"%s isn't installed", g.def->place]};
        return @{@"label": @"Open", @"note": [NSString stringWithFormat:@"%s's saves folder: its saved games and settings", g.def->title]};
    };
    saves.activate = ^{
        GCGame *g = wv.chosen; if (!g.installed) { NSBeep(); return; }
        NSString *u = userFiles(g); [[NSFileManager defaultManager] createDirectoryAtPath:u withIntermediateDirectories:YES attributes:nil error:nil];
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:u isDirectory:YES]];
    };
    GCTile *files = [GCTile new]; files.title = @"Game Files";
    files.current = ^NSDictionary * {
        GCGame *g = wv.chosen;
        if (!g.installed) return @{@"label": @"—", @"off": @YES, @"note": [NSString stringWithFormat:@"%s isn't installed", g.def->place]};
        return @{@"label": @"Open", @"note": [@"The game's own folder (models, audio, skins): " stringByAppendingString:g.game.stringByAbbreviatingWithTildeInPath]};
    };
    files.activate = ^{
        GCGame *g = wv.chosen; if (!g.installed || ![[NSFileManager defaultManager] fileExistsAtPath:g.game]) { NSBeep(); return; }
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:g.game isDirectory:YES]];
    };
    GCTile *mods = [GCTile new]; mods.title = @"Mods";
    mods.current = ^NSDictionary * {
        GCGame *g = wv.chosen;
        if (!g.installed) return @{@"label": @"—", @"off": @YES, @"note": [NSString stringWithFormat:@"%s isn't installed", g.def->place]};
        static NSString *was; static double when; static NSUInteger n, on;   /* (its index read at most twice a second: this is asked every frame) */
        if (![was isEqual:g.data] || CACurrentMediaTime() - when > 0.5) { n = on = 0; gcm_counts(g.data, &n, &on); was = g.data; when = CACurrentMediaTime(); }
        return @{@"label": n ? [NSString stringWithFormat:@"%lu On", (unsigned long)on] : @"Add Mods",
                 @"note": n ? [NSString stringWithFormat:@"%lu installed, %lu on: browse GameBanana, install, order and switch them", (unsigned long)n, (unsigned long)on]
                            : @"Browse GameBanana's mods for this game, or drop in a zip, rar or 7z"};
    };
    __weak Launcher *wl = self;
    mods.activate = ^{
        GCGame *g = wv.chosen; if (!g.installed) { NSBeep(); return; }
        NSUInteger k = 0; for (; k < NGAMES; k++) if (&GAMES[k] == g.def) break;
        gcm_show(wl.window, @(g.def->title), @(g.def->id), k < NGAMES ? GAMEBANANA[k] : 0, g.data, userFiles(g), g.game, ^{ wv.needsDisplay = YES; });
    };
    GCTile *radio = [GCTile new]; radio.title = @"Radio";
    radio.current = ^NSDictionary * {
        GCGame *g = wv.chosen; NSUInteger n = g.stations.count;
        if (!n) return @{@"label": @"—", @"off": @YES, @"note": [NSString stringWithFormat:@"%s's radio plays from its own audio folder: none found", g.def->place]};
        if (!wv.radioOn) return @{@"label": @"Off", @"note": [NSString stringWithFormat:@"%lu stations from your copy of %s: Return turns the radio on, ←/→ tunes", (unsigned long)n, g.def->place]};
        return @{@"label": @"On", @"note": [NSString stringWithFormat:@"%@  ·  ←/→ tunes, or click a station  ·  Return turns the radio off", g.stations[MIN((NSUInteger)g.radioSel, n - 1)][@"name"]]};
    };
    radio.activate = ^{ [wv setRadio:!wv.radioOn]; };
    [self setupUpdates];
    v.tiles = @[gfx, radio, mods, saves, files, crash, self.updates];
    __weak Launcher *ws = self;
    v.onPlay = ^{ [ws play]; };
    v.onQuit = ^{ [NSApp terminate:nil]; };
    v.onChange = ^{ [ws changed]; };
    v.onRadio = ^{ [ws save]; };

    if (getenv("GTAC_LAUNCHER_FILM")) {   /* development: the window's motion as numbered frames at 60 a second (no screen): the pointer down the menu, onto a city's tab, a change of city, the panel */
        NSString *dir = @(getenv("GTAC_LAUNCHER_FILM")); int frames = getenv("GTAC_LAUNCHER_FRAMES") ? atoi(getenv("GTAC_LAUNCHER_FRAMES")) : 150;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:W pixelsHigh:H bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        rep.size = v.bounds.size; v.t = 3; v.lastT = 3; v.switchT = -10; v.prevGame = v.game;
        NSPoint (^mid)(NSRect) = ^NSPoint(NSRect r) { return NSMakePoint(NSMidX(r), NSMidY(r)); };
        NSRect from = v.playRect, to = [v tileRect:3];
        for (int f = 0; f < frames; f++) {
            double s = f / 60.0;   /* the pointer glides from Start to Saves over 0.3 s, rests, onto Vice City's tab, back to the menu, clicks San Andreas, opens the panel */
            if (s < 0.5) { double k = MIN(1.0, s / 0.3); NSPoint a = mid(from), b = mid(to); [v pointerAt:NSMakePoint(a.x, a.y + (b.y - a.y) * k)]; }
            else if (s < 1.0) [v pointerAt:mid([v cardRect:1])];
            else if (s < 1.4) [v pointerAt:mid([v tileRect:1])];
            else if (s < 1.42) [v choose:2];
            else if (s >= 2.2 && s < 2.22) [v openPanel];
            [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"f%03d.png", f]] atomically:NO];
            v.t += 1.0 / 60;
        }
        exit(0);
    }
    const char *shot = getenv("GTAC_LAUNCHER_SHOT");
    if (getenv("GTAC_LAUNCHER_GAME")) { v.game = MAX(0, MIN(NGAMES - 1, atoi(getenv("GTAC_LAUNCHER_GAME")))); self.settingsGame = v.game; [self loadGameSettings]; }   /* development */
    if (shot) {                                                          /* development: the window as an image */
        if (getenv("GTAC_LAUNCHER_HOVER")) v.hover = atoi(getenv("GTAC_LAUNCHER_HOVER"));
        if (getenv("GTAC_LAUNCHER_OPEN") && !strcmp(getenv("GTAC_LAUNCHER_OPEN"), "crash")) crash.activate();
        else if (getenv("GTAC_LAUNCHER_OPEN")) { v.open = YES; if (getenv("GTAC_LAUNCHER_ROW")) { v.rowFocus = atoi(getenv("GTAC_LAUNCHER_ROW")); [v showRow:v.rowFocus]; } }
        if (getenv("GTAC_LAUNCHER_RADIO")) { GCGame *rg = v.chosen; if (rg.stations.count) { rg.radioSel = MIN((NSInteger)rg.stations.count - 1, atoi(getenv("GTAC_LAUNCHER_RADIO"))); v.radioOn = YES; v.radioT = v.tuneT = -10; } }   /* development: the tuner */
        v.t = getenv("GTAC_LAUNCHER_TIME") ? atof(getenv("GTAC_LAUNCHER_TIME")) : 4.0; v.switchT = -10; v.prevGame = v.game;
        if (getenv("GTAC_LAUNCHER_FONTCHECK")) {   /* development: every string the window sets in the games' faces */
            int bad = 0; NSArray *menu = @[@"START GAME", @"ADVANCED OPTIONS", @"MODS", @"SAVES", @"GAME FILES", @"UPDATES", @"QUIT", @"FULL SCREEN", @"ADD MODS", @"OPEN", @"RADIO", @"OFF", @"UPDATE READY", @"ROCKSTAR GAMES"];
            for (GCGame *gg in v.games) { NSString *why;
                for (NSString *m in menu) if (gg.menuFont && !font_gaps_ok(gg.menuFont, m, 0.8, &why)) { fprintf(stderr, "%s menu %s\n", gg.def->id, why.UTF8String); bad++; }
                for (NSString *m in menu) if (gg.menuFont && !font_word_gaps_ok(gg.menuFont, m, 22, 22 * 0.04, &why)) { fprintf(stderr, "%s menu (rendered) %s\n", gg.def->id, why.UTF8String); bad++; }
                for (NSDictionary *sd in gg.stations) { NSString *nm = sd[@"name"]; CGFloat tr = !strcmp(gg.def->id, "vc") ? -0.06 * 27 : 0.8;   /* the radio: names in the tuner's title face and on the Radio line */
                    if (gg.titleFont && !font_word_gaps_ok(gg.titleFont, nm, 27, tr, &why)) { fprintf(stderr, "%s station (rendered) %s\n", gg.def->id, why.UTF8String); bad++; }
                    if (gg.menuFont && !font_gaps_ok(gg.menuFont, nm.uppercaseString, 0.4, &why)) { fprintf(stderr, "%s station value %s\n", gg.def->id, why.UTF8String); bad++; } } }
            fprintf(stderr, "font check: %d strings too tight\n", bad); exit(bad ? 1 : 0);
        }
        if (getenv("GTAC_LAUNCHER_SWITCH")) { int from = 0; double age = 0; sscanf(getenv("GTAC_LAUNCHER_SWITCH"), "%d:%lf", &from, &age); v.prevGame = from; v.switchT = v.t - age; }   /* development: mid-change of city */
        if (getenv("GTAC_LAUNCHER_LEAVE")) { v.leaving = YES; v.leaveT = v.t - atof(getenv("GTAC_LAUNCHER_LEAVE")); }                                                     /* development: mid-Start */
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)v.bounds.size.width * 2 pixelsHigh:(NSInteger)v.bounds.size.height * 2
                                                                    bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        rep.size = v.bounds.size;
        [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        if (getenv("GTAC_LAUNCHER_TIMING")) {
            double t0 = CACurrentMediaTime();
            for (int k = 0; k < (getenv("GTAC_LAUNCHER_FRAMES") ? atoi(getenv("GTAC_LAUNCHER_FRAMES")) : 60); k++) { v.t += 1.0 / 60; [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]]; }
            fprintf(stderr, "frame: %.1f ms\n", (CACurrentMediaTime() - t0) * 1000 / (getenv("GTAC_LAUNCHER_FRAMES") ? atoi(getenv("GTAC_LAUNCHER_FRAMES")) : 60));
        }
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(shot) atomically:YES];
        exit(0);
    }
    NSMenu *bar = [NSMenu new], *appm = [NSMenu new]; NSMenuItem *it = [NSMenuItem new]; it.submenu = appm; [bar addItem:it];
    if ([NSFileManager.defaultManager fileExistsAtPath:licences_folder()]) {   /* the downloaded app's (setup/licenses.py) */
        [appm addItemWithTitle:@"Open Source Licences" action:@selector(showLicences:) keyEquivalent:@""].target = self; [appm addItem:NSMenuItem.separatorItem];
    }
    [appm addItemWithTitle:@"Quit GTA Classics" action:@selector(terminate:) keyEquivalent:@"q"]; NSApp.mainMenu = bar;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO; w.titlebarAppearsTransparent = YES; w.titleVisibility = NSWindowTitleHidden; w.movableByWindowBackground = YES;
    w.title = @"GTA Classics"; w.backgroundColor = NSColor.blackColor;
    {   /* the window: a back view (the glow and art, on layers) under the launch view */
        NSView *box = [[NSView alloc] initWithFrame:v.frame]; GCBackView *bg = [[GCBackView alloc] initWithFrame:v.bounds];
        [box addSubview:bg]; [box addSubview:v]; v.frame = box.bounds; w.contentView = box; [v attachLayersTo:bg];
    }
    [v warmUp];                                                         /* (the first frames at full pace: nothing made on them) */
    self.window = w; [w center]; [w makeKeyAndOrderFront:nil]; [w makeFirstResponder:v];
    [NSApp activateIgnoringOtherApps:YES];
    /* the animation, 60 times a second (in a modal loop's mode too); a controller: the d-pad or the left stick (left and
     * right the games, up and down the settings; held: repeats), A chooses, B goes back or quits, Start plays */
    v.switchT = -10; v.prevGame = v.game;
    __block double t0 = 0; __block int held = 0; __block double next = 0; __block uint32_t was = 0;
    [GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
    void (^key)(unsigned short) = ^(unsigned short code) {
        [wv keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:wv.window.windowNumber context:nil
                                    characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code]];
    };
    GCTicker *ticker = [GCTicker new]; ticker.fire = ^{   /* (on the display's refresh: a fixed 60 Hz timer judders on a 120 Hz screen) */
        GCLaunchView *sv = wv; if (!sv) return;
        double now = CACurrentMediaTime(); static double lastNow;
        if (t0 == 0) t0 = now;                                           /* the clock from the window's first frame, */
        else if (now - lastNow > 1.0 / 30) t0 += now - lastNow - 1.0 / 30;   /* and never a jump of more than a 30th of a second (a stall, as the window first shows: the motion waits, it doesn't skip) */
        lastNow = now; double t = sv.t = now - t0;
        GCExtendedGamepad *gp = (GCController.current ?: GCController.controllers.firstObject).extendedGamepad;
        if (gp && NSApp.active && sv.window.isKeyWindow) {
            float x = gp.leftThumbstick.xAxis.value, y = gp.leftThumbstick.yAxis.value;
            int dir = gp.dpad.left.pressed || x < -0.6f ? 0x7b : gp.dpad.right.pressed || x > 0.6f ? 0x7c : gp.dpad.up.pressed || y > 0.6f ? 0x7e : gp.dpad.down.pressed || y < -0.6f ? 0x7d : 0;
            if (dir != held) { held = dir; next = t + 0.38; if (dir) key((unsigned short)dir); }
            else if (dir && t >= next) { next = t + 0.14; key((unsigned short)dir); }
            uint32_t now = (gp.buttonA.pressed ? 1u : 0) | (gp.buttonB.pressed ? 2u : 0) | (gp.buttonMenu.pressed ? 4u : 0), down = now & ~was; was = now;
            if (down & 1) key(0x24); else if (down & 2) key(0x35); else if (down & 4) [sv startPlay];
        } else { held = 0; was = 0; }
        sv.needsDisplay = YES;
        static double lastT, lastTick, gapMax; if (lastTick > 0 && t - lastTick > gapMax) gapMax = t - lastTick;
        static double lastWall; if (lastWall > 0 && now - lastWall > 0.02 && getenv("GTAC_LAUNCHER_TIMING")) fprintf(stderr, "  gap of %.0f ms before %.2f s\n", (now - lastWall) * 1000, t); lastWall = now;
        lastTick = t;
        if (getenv("GTAC_LAUNCHER_TIMING") && t - lastT >= 1) { fprintf(stderr, "fps: %.0f  draw mean %.1f max %.1f ms, %d over 8 ms, longest gap %.0f ms\n", frames_drawn / (t - lastT), frames_drawn ? draw_ms_sum / frames_drawn : 0, draw_ms_max, draw_slow, gapMax * 1000);
                                                                 frames_drawn = 0; draw_ms_sum = draw_ms_max = 0; draw_slow = 0; gapMax = 0; lastT = t; }
    };
    CADisplayLink *link = [v displayLinkWithTarget:ticker selector:@selector(tick:)]; [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; self.link = link;
    if (getenv("GTAC_LAUNCHER_HOVERDEMO")) {   /* development: the pointer walked over the window from inside (no real events): each line, the cards, a change of city, the panel */
        __block int step = 0; NSMutableArray<NSValue *> *spots = [NSMutableArray array];
        [spots addObject:[NSValue valueWithPoint:NSMakePoint(NSMidX(wv.playRect), NSMidY(wv.playRect))]];
        for (NSInteger k = 0; k < (NSInteger)wv.tiles.count; k++) [spots addObject:[NSValue valueWithPoint:NSMakePoint(NSMidX([wv tileRect:k]), NSMidY([wv tileRect:k]))]];
        [spots addObject:[NSValue valueWithPoint:NSMakePoint(NSMidX(wv.quitRect), NSMidY(wv.quitRect))]];
        for (NSInteger i = 0; i < NGAMES; i++) [spots addObject:[NSValue valueWithPoint:NSMakePoint(NSMidX([wv cardRect:i]), NSMidY([wv cardRect:i]))]];
        double every = getenv("GTAC_LAUNCHER_HOVERSTEP") ? atof(getenv("GTAC_LAUNCHER_HOVERSTEP")) : 0.12; NSUInteger ns = spots.count;
        NSTimer *demo = [NSTimer timerWithTimeInterval:every repeats:YES block:^(NSTimer *tm) {
            int s = step++, round = s / (int)ns, i = s % (int)ns;
            if (round >= 6) { [tm invalidate]; [NSApp terminate:nil]; return; }
            if (i == 0 && round > 0 && round % 2 == 0) { fprintf(stderr, "demo: city %d\n", (int)((wv.game + 1) % NGAMES)); [wv choose:(wv.game + 1) % NGAMES]; }
            if (i == 0 && round == 3) { fprintf(stderr, "demo: panel\n"); [wv openPanel]; } if (i == 0 && round == 4) { fprintf(stderr, "demo: panel shut\n"); [wv closePanel]; }
            NSPoint p = round % 2 ? spots[ns - 1 - i].pointValue : spots[i].pointValue; [wv pointerAt:p];
        }];
        [[NSRunLoop currentRunLoop] addTimer:demo forMode:NSRunLoopCommonModes];
    }
    if (getenv("GTAC_LAUNCHER_RADIODEMO")) {   /* development: the radio driven from inside (keys to this window only): on, tune, change city, off */
        NSString *dir = @(getenv("GTAC_LAUNCHER_RADIODEMO")); __block int step = 0;
        void (^snap)(NSString *) = ^(NSString *name) { if ([dir isEqual:@"-"]) { fprintf(stderr, "demo %s: station %s\n", name.UTF8String, wv.chosen.stations.count ? [wv.chosen.stations[wv.chosen.radioSel][@"name"] UTF8String] : "-"); return; }   /* ("-": timing only, no pictures) */
            NSBitmapImageRep *r = [wv bitmapImageRepForCachingDisplayInRect:wv.bounds]; [wv cacheDisplayInRect:wv.bounds toBitmapImageRep:r];
            [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES];
            float l[4]; gcr_levels(l); fprintf(stderr, "demo %s: game %ld radio %d station %s live %d level %.2f\n", name.UTF8String, (long)wv.game, wv.radioOn,
                wv.chosen.stations.count ? [wv.chosen.stations[wv.chosen.radioSel][@"name"] UTF8String] : "-", gcr_live(), l[0]); };
        NSTimer *demo = [NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *tm) {
            switch (step++) {
            case 0: wv.focus = wv.radioTile; key(0x24); break;                 /* Return on the Radio line: on */
            case 1: snap(@"1-on.png"); key(0x7c); break;                       /* right: the next station */
            case 2: snap(@"2-next.png"); key(0x7b); key(0x7b); break;          /* left twice: round the dial */
            case 3: snap(@"3-wrap.png"); wv.focus = -1; key(0x7c); break;       /* the next city: the radio follows */
            case 4: snap(@"4-city.png"); wv.focus = wv.radioTile; key(0x24); break;   /* off */
            case 5: snap(@"5-off.png"); break;
            default: [tm invalidate]; [NSApp terminate:nil];
            }
        }];
        [[NSRunLoop currentRunLoop] addTimer:demo forMode:NSRunLoopCommonModes];
    }
    if (getenv("GTAC_LAUNCHER_PLAY")) dispatch_async(dispatch_get_main_queue(), ^{ [ws play]; });   /* development: Play at once */
    if (getenv("GTAC_MODS_OPEN")) dispatch_async(dispatch_get_main_queue(), ^{ mods.activate();   /* development: the Mods window (and its browser) */
        if (getenv("GTAC_MODS_BROWSE")) dispatch_async(dispatch_get_main_queue(), ^{ void gcm_browse(void); gcm_browse(); }); });
    if (pending_open) { NSArray *p = pending_open; pending_open = nil; dispatch_async(dispatch_get_main_queue(), ^{ [ws application:NSApp openFiles:p]; }); }
}
- (void)setupUpdates
{
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *updater = [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"update"];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:updater]) updater = nil;
    NSString *branch = info[@"GTACBranch"] ?: @"main", *built = info[@"GTACBuilt"] ?: @"";
    if (suite_release) { branch = @"release"; built = suite_release; }   /* the downloaded app (setup/update.sh) */
    GCTile *u = [GCTile new]; u.title = @"Updates"; self.updates = u;
    __block int state = updater ? UPD_CHECKING : UPD_NONE; __block NSString *latest = nil;
    u.choices = update_choice(state, branch, built, nil);
    __weak GCTile *wu = u; __weak Launcher *ws = self;
    void (^check)(void) = ^{
        if (!updater) return;
        state = UPD_CHECKING; wu.choices = update_choice(state, branch, built, nil); ws.view.needsDisplay = YES;
        void (^done)(NSString *) = ^(NSString *l) {
            latest = l; state = !l ? UPD_ERROR : [l isEqualToString:built] ? UPD_CURRENT : UPD_AVAILABLE;
            wu.choices = update_choice(state, branch, built, l); ws.view.needsDisplay = YES;
        };
        if (getenv("GTAC_LAUNCHER_SHOT")) { done(update_check(updater)); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ NSString *l = update_check(updater); on_main(^{ done(l); }); });
    };
    check();
    u.activate = ^{
        if (state == UPD_CHECKING || state == UPD_NONE) return;
        if (state != UPD_AVAILABLE) { check(); return; }
        NSAlert *a = alert([NSString stringWithFormat:@"Update to the newest %@?", [branch isEqualToString:@"nightly"] ? @"Nightly" : @"version"],
                           [branch isEqualToString:@"release"]
                           ? [NSString stringWithFormat:@"%@ is downloaded from GitHub and replaces this app. Your games, saves and settings are kept; "
                              "a game whose code changed is rebuilt from your copy when you next play it.", latest]
                           : [NSString stringWithFormat:@"The %@ branch (%@) is downloaded from GitHub and every installed game is rebuilt from your own copy, "
                            "which takes a few minutes for each. Your saves and settings are kept. The app restarts when it is done.", branch, short_commit(latest)]);
        [a addButtonWithTitle:@"Update"]; [a addButtonWithTitle:@"Cancel"];
        if ([a runModal] != NSAlertFirstButtonReturn) return;
        [[NSFileManager defaultManager] createDirectoryAtPath:ws.home withIntermediateDirectories:YES attributes:nil error:nil];
        if (update_run(ws.window, updater, branch, [ws.home stringByAppendingPathComponent:@"update.log"])) {
            NSTask *o = [NSTask new]; o.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"]; o.arguments = @[@"-n", NSBundle.mainBundle.bundlePath];
            [o launchAndReturnError:nil]; [o waitUntilExit];                /* the rebuilt app is at the same path */
            exit(0);
        }
        check();
    };
}
/* not while a game is being opened: Play hides the window, and an app that ended then, before LaunchServices had answered, left it
 * without the new instance's environment (the launch window came up again) or without the instance */
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a { return !self.opening; }
- (void)showLicences:(id)sender { (void)sender; [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:licences_folder()]]; }
/* the downloaded app: a game is set up by its own binary run headless (setup/setup_ui.m: DS_SETUP_HEADLESS), its steps
 * shown here in the game's style. Without a folder it searches; a folder (dropped, chosen) or the copy found is built
 * (go). When the build is done the launch window starts again, which reads the game, its art and fonts from the copy. */
- (void)setUp:(GCGame *)g folder:(NSString *)folder go:(BOOL)go update:(BOOL)update
{
    for (GCGame *o in self.view.games) if (o != g && o.setupTask.running) {
        [alert(@"One game at a time", [NSString stringWithFormat:@"%s is being set up. Set up %s when it's done.", o.def->title, g.def->title]) runModal]; return; }
    if (g.setupTask.running) return;
    [self save];
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:g.binPath];
    NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
    for (NSString *k in @[@"DS_SUITE", @"DS_SETUP_FOLDER", @"DS_SETUP_GO", @"DS_SETUP_UPDATE", @"DS_EASY_READY"]) [env removeObjectForKey:k];
    env[@"DS_SETUP_HEADLESS"] = @"1"; env[@"HOME"] = user_home();
    if (folder) env[@"DS_SETUP_FOLDER"] = folder;
    if (go) env[@"DS_SETUP_GO"] = @"1";
    if (update) env[@"DS_SETUP_UPDATE"] = @"1";
    t.environment = env;
    NSPipe *pipe = [NSPipe pipe]; t.standardOutput = pipe; t.standardError = [NSFileHandle fileHandleWithNullDevice];
    g.setupStage = go ? @"running" : @"searching"; g.setupText = folder && !go ? @"Checking that folder…" : nil; g.setupPct = 0; g.setupBegan = go ? [NSDate date] : nil; g.setupCancelled = NO;
    __weak Launcher *ws = self; __block NSMutableData *buf = [NSMutableData data];
    void (^handle)(NSDictionary *) = ^(NSDictionary *m) {
        NSString *st = m[@"stage"];
        fprintf(stderr, "GTA Classics: setup %s: %s %s%s\n", g.def->id, [st UTF8String] ?: "?", [[m[@"pct"] description] UTF8String] ?: "", [m[@"text"] ?: m[@"path"] ?: @"" UTF8String]);
        if ([st isEqual:@"searching"]) { g.setupStage = @"searching"; g.setupText = m[@"text"]; }
        else if ([st isEqual:@"found"]) { g.setupFound = m[@"path"]; g.setupVersion = m[@"version"]; if ([m[@"minutes"] intValue]) g.setupMinutes = [m[@"minutes"] intValue]; if (!go) g.setupStage = @"found"; }
        else if ([st isEqual:@"error"]) { g.setupStage = @"failed"; g.setupText = m[@"text"]; }
        else { if (![g.setupStage isEqual:@"running"]) { g.setupStage = @"running"; g.setupBegan = [NSDate date]; }
               if ([m[@"pct"] isKindOfClass:NSNumber.class]) g.setupPct = MAX(g.setupPct, [m[@"pct"] doubleValue]); if ([m[@"text"] length]) g.setupText = m[@"text"]; }
        ws.view.needsDisplay = YES;
    };
    pipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *d = h.availableData; if (!d.length) return;
        NSMutableArray *lines = [NSMutableArray array];
        @synchronized (buf) {
            [buf appendData:d];
            for (NSRange r; (r = [buf rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, buf.length)]).location != NSNotFound; ) {
                id m = [NSJSONSerialization JSONObjectWithData:[buf subdataWithRange:NSMakeRange(0, r.location)] options:0 error:nil];
                [buf replaceBytesInRange:NSMakeRange(0, r.location + 1) withBytes:NULL length:0];
                if ([m isKindOfClass:NSDictionary.class]) [lines addObject:m];
            }
        }
        if (lines.count) dispatch_async(dispatch_get_main_queue(), ^{ for (NSDictionary *m in lines) handle(m); });
    };
    t.terminationHandler = ^(NSTask *task) {
        int code = task.terminationStatus;
        dispatch_async(dispatch_get_main_queue(), ^{
            pipe.fileHandleForReading.readabilityHandler = nil;
            Launcher *l = ws; g.setupTask = nil;
            if (g.setupCancelled) { g.setupStage = g.setupFound ? @"found" : nil; g.setupText = nil; }
            else if (code == 0 && go) { [l save]; [l relaunch]; return; }                   /* built: the window again, with the game ready */
            else if (code == 0 && g.setupFound) g.setupStage = @"found";
            else if (![g.setupStage isEqual:@"failed"]) { g.setupStage = @"failed"; g.setupText = @"Setup stopped unexpectedly. Set Up tries again, picking up where it stopped."; }
            l.view.needsDisplay = YES;
        });
    };
    NSError *e = nil; [t launchAndReturnError:&e];
    if (e) { g.setupStage = @"failed"; g.setupText = [@"Setup did not start: " stringByAppendingString:e.localizedDescription]; }
    else g.setupTask = t;
    self.view.needsDisplay = YES;
}
- (void)setUpChosen   /* Set Up on the chosen game's line: the next step for where its setup stands */
{
    GCGame *g = self.view.chosen; NSString *st = g.setupStage;
    if ([st isEqual:@"running"]) {
        NSAlert *a = alert([NSString stringWithFormat:@"Stop setting up %s?", g.def->title], @"Setting it up again later picks up where it stopped.");
        [a addButtonWithTitle:@"Keep Going"]; [a addButtonWithTitle:@"Stop"];
        if ([a runModal] == NSAlertSecondButtonReturn && g.setupTask.running) { g.setupCancelled = YES; [g.setupTask terminate]; }
        return;
    }
    if ([st isEqual:@"searching"]) { NSBeep(); return; }
    if ([st isEqual:@"found"] && g.setupFound) { [self setUp:g folder:g.setupFound go:YES update:NO]; return; }
    if (g.hasCopy && !st) { [self setUp:g folder:nil go:YES update:YES]; return; }
    if ([st isEqual:@"failed"] && !g.setupFound) {   /* the search found nothing (or the copy was wrong): the player shows where it is */
        NSOpenPanel *o = [NSOpenPanel openPanel]; o.canChooseDirectories = YES; o.canChooseFiles = NO;
        o.message = [NSString stringWithFormat:@"Your Steam copy of %s: its folder (or the Steam app's game)", g.def->title]; o.prompt = @"Set Up";
        [o beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) { if (r == NSModalResponseOK) [self setUp:g folder:o.URL.path go:YES update:NO]; }];
        return;
    }
    [self setUp:g folder:nil go:NO update:NO];   /* Search first; the copy found is shown, and Set Up again builds it */
}
- (void)relaunch   /* the launch window again (the same app), now reading the game that was set up */
{
    const char *me = NSBundle.mainBundle.executablePath.fileSystemRepresentation; char *const av[] = {(char *)me, NULL};
    execv(me, av);
    [alert(@"Please open the app again", @"The game is set up.") runModal]; [NSApp terminate:nil];
}
- (void)applicationWillTerminate:(NSNotification *)n { for (GCGame *g in self.view.games) if (g.setupTask.running) [g.setupTask terminate]; }   /* (setup stops with the app: it resumes next time) */
/* which game a dropped folder holds: its executable at most 4 levels down, store wrapper apps included (TransGaming's) */
static BOOL holds_exe(NSString *dir, const char *exe, int depth)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *n in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if ([n caseInsensitiveCompare:@(exe)] == NSOrderedSame) return YES;
        NSString *sub = [dir stringByAppendingPathComponent:n]; BOOL isdir = NO;
        if (depth < 4 && ![n hasPrefix:@"."] && [fm fileExistsAtPath:sub isDirectory:&isdir] && isdir) {
            if ([n.pathExtension isEqualToString:@"app"]) { NSString *tg = [sub stringByAppendingPathComponent:@"Contents/Resources/transgaming/c_drive"];
                if ([fm fileExistsAtPath:tg] && holds_exe(tg, exe, -4)) return YES; continue; }
            if (holds_exe(sub, exe, depth + 1)) return YES;
        }
    }
    return NO;
}
- (void)restoreDisc:(NSString *)disc   /* San Andreas is the game the disc restores (III's and Vice City's Steam data match their discs) */
{
    NSUInteger k = 0; for (; k < NGAMES; k++) if (!strcmp(GAMES[k].id, "sa")) break;
    GCGame *g = nil; for (GCGame *x in self.view.games) if (x.def == &GAMES[k]) g = x;
    if (!g.installed) {
        [alert(@"Set up San Andreas first", @"Your original San Andreas PC disc brings back the game as first released: the full radio, the 2005 signs, loading screens and scripts, and the Hot Coffee switch. Set up San Andreas from your Steam copy, then drop the disc on the app again.") runModal];
        return;
    }
    [self.view choose:(NSInteger)[self.view.games indexOfObject:g]];
    GCLaunchView *wv = self.view;
    NSString *uf = [g.data stringByAppendingPathComponent:[@"drive_c/Users/player/Documents" stringByAppendingPathComponent:@(g.def->userFiles)]];
    gcm_show(self.window, @(g.def->title), @(g.def->id), GAMEBANANA[k], g.data, uf, g.game, ^{ wv.needsDisplay = YES; });
    gcm_restore(disc);
}
- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)paths
{
    if (!self.view.games) { pending_open = paths; return; }          /* the app opened by the drop: once its window is up */
    for (NSString *p in paths) {                                         /* the original PC disc (its image, or the mounted disc): Restore from Disc */
        BOOL root = [p.stringByDeletingLastPathComponent isEqualToString:@"/Volumes"], game = NO;
        if (root) for (GCGame *g in self.view.games) if (holds_exe(p, g.def->exe, 0)) game = YES;   /* (a drive holding a game's folder) */
        if ((root && !game) || [@[@"iso", @"img", @"cdr", @"dmg"] containsObject:p.pathExtension.lowercaseString]) { [self restoreDisc:p]; return; }
    }
    for (NSString *p in paths) for (GCGame *g in self.view.games) {
        if (!g.dropin || !holds_exe(p, g.def->exe, 0)) continue;
        [self.view choose:(NSInteger)[self.view.games indexOfObject:g]];
        if (g.installed) return;                                         /* set up already: its card */
        [self setUp:g folder:p go:YES update:NO]; return;                /* the drop says which copy: built at once, shown here */
    }
    [alert(@"That isn't one of the games", @"Drop the folder of your Steam copy of Grand Theft Auto III, Vice City or San Andreas on the app, or your original San Andreas PC disc (its image or the mounted disc) to restore its content.") runModal];
    [app replyToOpenOrPrint:NSApplicationDelegateReplyFailure];
}
- (NSDictionary *)radioPicks   /* each game's station, by name */
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (GCGame *g in self.view.games) if (g.stations.count) d[@(g.def->id)] = g.stations[MIN((NSUInteger)g.radioSel, g.stations.count - 1)][@"name"];
    return d;
}
- (NSDictionary *)choices
{
    return @{@"game": @(GAMES[self.view.game].id), CRASHLOG_KEY: self.crash ? val(self.crash) : @"on", @"display": val(self.display), @"notch": val(self.notch), @"resolution": val(self.resolution), @"vsync": val(self.vsync), @"wide": val(self.wide), @"hud": val(self.hud), @"aa": val(self.aa), @"aniso": val(self.aniso), @"depth": val(self.depth), @"fps": val(self.fps), @"per_game": self.perGame ?: @{}, @"light": val(self.light), @"controls": val(self.controls), @"look": val(self.look), @"invert": val(self.invert), @"radio": self.radioPicks,
             @"bright": val(self.bright), @"contrast": val(self.contrast), @"sat": val(self.sat), @"gamma": val(self.gamma), @"look_v2": @YES};
}
- (void)loadGameSettings   /* the chosen game's rows */
{
    NSDictionary *d = self.perGame[@(GAMES[self.view.game].id)];
    for (NSUInteger k = 0; k < self.gameKeys.count; k++) { GCTile *t = self.gameTiles[k]; t.index = index_of(t.choices, d[self.gameKeys[k]], t.index); }
}
- (void)changed   /* a tile or the game changed: the game's own settings shown, or the change kept for it */
{
    if (self.view.game != self.settingsGame) { self.settingsGame = self.view.game; [self loadGameSettings]; self.view.needsDisplay = YES; }
    else { NSMutableDictionary *d = self.perGame[@(GAMES[self.view.game].id)]; for (NSUInteger k = 0; k < self.gameKeys.count; k++) d[self.gameKeys[k]] = val(self.gameTiles[k]); }
    [self save];
}
- (void)save
{
    [[NSFileManager defaultManager] createDirectoryAtPath:self.home withIntermediateDirectories:YES attributes:nil error:nil];
    [self.choices writeToFile:self.plistPath atomically:YES];
}
- (void)play
{
    [self save];
    GCGame *g = self.view.chosen; NSFileManager *fm = NSFileManager.defaultManager;
    if (!g.installed && g.dropin) { [self setUpChosen]; return; }
    if (!g.installed) {
        [alert([NSString stringWithFormat:@"%s isn't installed", g.def->title],
               [NSString stringWithFormat:@"Install it from your Steam copy with the project's installer:\n\n./install.sh --games %s\n\n"
                "The games already in the app are kept.", g.def->id]) runModal];
        return;
    }
    if (![fm fileExistsAtPath:[g.game stringByAppendingPathComponent:@(g.def->exe)]]) {
        [alert(@"The game files are missing", [NSString stringWithFormat:@"Expected %s in %@. Run install.sh again.", g.def->exe, g.game]) runModal];
        return;
    }
    NSDictionary *c = self.choices;
    NSString *log = [g.data stringByAppendingPathComponent:[@(g.def->bin) stringByAppendingString:@".log"]];
    NSDictionary *env = @{@"DS_NO_LAUNCHER": @"1", @"CRASH_LOG": [c[CRASHLOG_KEY] isEqual:@"off"] ? @"0" : @"1", @"DS_DISPLAY": c[@"display"], @"DS_NOTCH": c[@"notch"], @"DSR_VSYNC": c[@"vsync"],
                          /* always set, "" for as set in the game: the game's own launch code keeps a value already set,
                           * and would otherwise take one from an older launcher.plist in its data folder */
                          @"GTA_MODE": mode_for(c[@"display"], c[@"notch"], c[@"resolution"], c[@"wide"]), @"DS_LOG_FILE": log,
                          @"GTA_MODS": gcm_env(g.data),    /* the Mods window's enabled mods (runtime/win32/files.c) */
                          /* gta3_mode.c (the 3D view), d3d9.c (the HUD) */
                          @"GTA_WIDESCREEN": [c[@"wide"] isEqual:@"off"] ? @"0" : @"1", @"GTA_WIDE_HUD": c[@"hud"],
                          @"GTA_MODES": modes_for_display(), @"GTA_DEPTH": c[@"depth"],   /* d3d9.c (the games' Resolution lists), gta3_mode.c */
                          @"GTA_MSAA": c[@"aa"],   /* d3d8.inc (GTA III, Vice City), gta3_mode.c (San Andreas' own setting) */
                          @"DSR_ANISO": c[@"aniso"],   /* renderer.m: mipmapped textures' anisotropic filtering */
                          @"GTA_FPS": c[@"fps"],   /* gta3_mode.c: the games' limiter, and the high-FPS fixes above 30 */
                          @"GTA_LIGHTING": c[@"light"],
                          @"DS_NATIVE_PANEL": [c[@"resolution"] isEqual:@"native"] && [c[@"display"] isEqual:@"fullscreen"] ? @"1" : @"0",   /* main.m */
                          @"GTA_CONTROLS": c[@"controls"], @"GTA_STICK_LOOK": c[@"look"], @"GTA_STICK_INVERT": c[@"invert"],
                          @"DSR_BRIGHTNESS": c[@"bright"], @"DSR_CONTRAST": c[@"contrast"], @"DSR_SATURATION": c[@"sat"], @"DSR_GAMMA": c[@"gamma"]};   /* renderer.m (the picture) */   /* gta3_mode.c gta_pad_layout */   /* renderer.m (lighting), gta3_mode.c + d3d9.c (San Andreas' colour filter) */
    NSArray<NSString *> *args = @[g.binPath, @"--exe", g.exePath, @"--game", g.game, @"--data", g.data];
    if (getenv("GTAC_LAUNCHER_DRY")) {                                   /* development: what Play runs */
        for (NSString *k in [env.allKeys sortedArrayUsingSelector:@selector(compare:)]) printf("%s=%s\n", k.UTF8String, [env[k] UTF8String]);
        for (NSString *a in args) printf("'%s' ", a.UTF8String);
        printf("2>>'%s'\n", log.UTF8String); fflush(stdout); exit(0);
    }
    /* The game runs in a fresh instance of the app that never shows a window: it execs the game at once (main below).
     * A full-screen game window from the process that showed this window can stay black and off the front (as in the
     * Diablo II port), and opened through LaunchServices the instance is still this app, so Game Mode turns on. */
    NSMutableDictionary *all = [NSProcessInfo.processInfo.environment mutableCopy];
    [all addEntriesFromDictionary:env];
    [all addEntriesFromDictionary:@{@"GTAC_PLAY_BIN": g.binPath, @"GTAC_PLAY_EXE": g.exePath, @"GTAC_PLAY_GAME": g.game, @"GTAC_PLAY_DATA": g.data}];
    if (g.libDir) all[@"GTAC_PLAY_LIB"] = g.libDir;                     /* the downloaded app: the game's library, set up in its folder */
    [all removeObjectForKey:@"GTAC_LAUNCHER_PLAY"];
    NSWorkspaceOpenConfiguration *cfg = [NSWorkspaceOpenConfiguration configuration];
    cfg.createsNewApplicationInstance = YES; cfg.environment = all; cfg.activates = YES;
    self.opening = YES; [self.window orderOut:nil];
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:NSBundle.mainBundle.bundleURL configuration:cfg completionHandler:^(NSRunningApplication *app, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (app) { [NSApp terminate:nil]; return; }
            self.opening = NO; [self.window makeKeyAndOrderFront:nil];
            [alert(@"The game did not start", err.localizedDescription ?: @"") runModal];
        });
    }];
}
@end

/* the game's instance (see play): straight into the game, its stderr in the game's log (the previous one kept as .old
 * past 5 MB) */
static void exec_game(void)
{
    const char *bin = getenv("GTAC_PLAY_BIN"), *log = getenv("DS_LOG_FILE");
    const char *argv[] = {bin, "--exe", getenv("GTAC_PLAY_EXE"), "--game", getenv("GTAC_PLAY_GAME"), "--data", getenv("GTAC_PLAY_DATA"), 0};
    for (int k = 2; k < 7; k += 2) if (!argv[k]) return;
    mkdir(argv[6], 0755);
    if (log) {
        struct stat st;
        if (!stat(log, &st) && st.st_size > 5000000) { char old[2048]; snprintf(old, sizeof old, "%.*s.old.log", (int)(strlen(log) - 4), log); rename(log, old); }
        int fd = open(log, O_WRONLY | O_APPEND | O_CREAT, 0644); if (fd >= 0) { dup2(fd, 2); close(fd); }
    }
    char *keep[4]; const char *names[4] = {"GTAC_PLAY_BIN", "GTAC_PLAY_EXE", "GTAC_PLAY_GAME", "GTAC_PLAY_DATA"};
    for (int k = 0; k < 4; k++) { keep[k] = strdup(getenv(names[k])); }
    argv[0] = keep[0]; argv[2] = keep[1]; argv[4] = keep[2]; argv[6] = keep[3];
    for (int k = 0; k < 4; k++) unsetenv(names[k]);
    const char *lib = getenv("GTAC_PLAY_LIB");                        /* the downloaded app: bind the game's own library (setup/make_release.sh) */
    if (lib) { setenv("DYLD_LIBRARY_PATH", lib, 1); unsetenv("GTAC_PLAY_LIB"); }
    execv(argv[0], (char *const *)argv);
    fprintf(stderr, "GTA Classics: %s did not start: %s\n", argv[0], strerror(errno));
}

int main(int argc, const char **argv)
{
    (void)argc; (void)argv;
    if (getenv("GTAC_PLAY_BIN")) { exec_game(); return 1; }
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        Launcher *l = [Launcher new]; app.delegate = l;
        [app run];
    }
    return 0;
}
