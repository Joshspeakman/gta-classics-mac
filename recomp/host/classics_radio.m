/* classics_radio.m: the launch window's radio. Every station of the chosen game, played from the player's own copy
 * (nothing from the games is in the project):
 *
 *   III          audio/<STATION>.wav           IMA ADPCM WAVs, one long recording a station (Core Audio decodes them)
 *   Vice City    Audio/<STATION>.adf           MP3, each byte XOR 0x22
 *   San Andreas  audio/STREAMS/<pak>           a pack of Ogg Vorbis tracks (audio/CONFIG/TrakLkup.dat lists them),
 *                                              XOR'd with a 16-byte key; each track an 8068-byte header, then the Ogg
 *
 * III and Vice City are live as in the games: a station plays from where its recording is now (the clock, round its
 * length), so tuning away and back finds it moved on. San Andreas is put together as the game does: a song with one of
 * its DJ intros before it and one of its outros after, the DJs' chatter and IDs between, an advert break every few
 * songs; tuning in lands mid-song.
 *
 * The sound runs on its own: a thread decodes into a ring, the output pulls from it (AVAudioEngine), fading at each
 * change of station and measuring the level and three bands the window's tuner moves to. stb_vorbis decodes Ogg. */
#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Weverything"
#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_STDIO
#include "../third_party/stb_vorbis/stb_vorbis.c"
#undef L
#undef C
#undef R
#pragma clang diagnostic pop

// ---------------------------------------------------------------- the stations, in each game's own order
typedef struct { const char *name, *file, *logo; } GCRStation;
static const GCRStation ST_III[] = {
    {"Head Radio", "HEAD.wav", "fe_radio1"}, {"Double Clef FM", "CLASS.wav", "fe_radio2"}, {"K-Jah", "KJAH.wav", "fe_radio5"},
    {"Rise FM", "RISE.wav", "fe_radio7"}, {"Lips 106", "LIPS.wav", "fe_radio8"}, {"Game Radio FM", "GAME.wav", "fe_radio3"},
    {"MSX FM", "MSX.wav", "fe_radio4"}, {"Flashback 95.6", "FLASH.wav", "fe_radio6"}, {"Chatterbox FM", "CHAT.wav", "fe_radio9"}};
static const GCRStation ST_VC[] = {
    {"Wildstyle", "WILD.adf", "wildstyle"}, {"Flash FM", "FLASH.adf", "flash"}, {"K-Chat", "KCHAT.adf", "kchat"},
    {"Fever 105", "FEVER.adf", "fever"}, {"V-Rock", "VROCK.adf", "vrock"}, {"VCPR", "VCPR.adf", "vcpr"},
    {"Radio Espantoso", "ESPANT.adf", "espantoso"}, {"Emotion 98.3", "EMOTION.adf", "emotion"}, {"Wave 103", "WAVE.adf", "wave103"}};
static const GCRStation ST_SA[] = {
    {"Playback FM", "CH", "radio_playback"}, {"K-Rose", "CO", "radio_krose"}, {"K-DST", "CR", "radio_KDST"},
    {"Bounce FM", "DS", "radio_bounce"}, {"SF-UR", "HC", "radio_SFUR"}, {"Radio Los Santos", "MH", "radio_RLS"},
    {"Radio X", "MR", "radio_RADIOX"}, {"CSR 103.9", "NJ", "radio_csr"}, {"K-Jah West", "RE", "radio_kjah"},
    {"Master Sounds 98.3", "RG", "radio_mastersounds"}, {"WCTR", "TK", "radio_WCTR"}};
static const GCRStation *const TABLE[3] = {ST_III, ST_VC, ST_SA};
static const int COUNT[3] = {9, 9, 11};
static const char *const LOGO_TXD[3] = {"frontend.txd", "fronten2.txd", "fronten1.txd"};

static NSString *ci(NSString *dir, NSString *name)   /* a file or folder in dir, any case */
{
    if (!dir) return nil;
    for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) if ([f caseInsensitiveCompare:name] == NSOrderedSame) return [dir stringByAppendingPathComponent:f];
    return nil;
}
static NSString *ci_path(NSString *root, NSArray<NSString *> *parts) { for (NSString *p in parts) { root = ci(root, p); if (!root) return nil; } return root; }
static NSString *game_root(NSString *root)   /* the folder holding audio/ and models/ (or the one folder inside it that does) */
{
    if (ci(root, @"audio") && ci(root, @"models")) return root;
    for (NSString *sub in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil]) {
        NSString *r = [root stringByAppendingPathComponent:sub]; if (ci(r, @"audio") && ci(r, @"models")) return r;
    }
    return root;
}
static NSString *station_path(int game, NSString *root, int k)
{
    root = game_root(root); const GCRStation *s = &TABLE[game][k];
    return game == 2 ? ci_path(root, @[@"audio", @"STREAMS", @(s->file)]) : ci_path(root, @[@"audio", @(s->file)]);
}
NSArray<NSDictionary *> *gcr_stations(int game, NSString *root)
{
    if (game < 0 || game > 2 || !root) return @[];
    NSMutableArray *out = [NSMutableArray array]; NSString *txd = ci_path(game_root(root), @[@"models", @(LOGO_TXD[game])]);
    for (int k = 0; k < COUNT[game]; k++) {
        if (!station_path(game, root, k)) continue;
        [out addObject:@{@"index": @(k), @"name": @(TABLE[game][k].name), @"logo": @(TABLE[game][k].logo), @"txd": txd ?: @""}];
    }
    return out;
}

// ---------------------------------------------------------------- sources: something that fills 48 kHz stereo floats
typedef struct GCRSource { void *s; int (*read)(void *s, float *out, int frames); void (*close)(void *s); } GCRSource;
enum { RATE = 48000 };

/* III and Vice City: a whole station in one file, through Core Audio (the reads XOR'd for Vice City) */
typedef struct { int fd; uint8_t x; SInt64 size; AudioFileID af; ExtAudioFileRef ext; } CAS;
static OSStatus cas_read_cb(void *u, SInt64 pos, UInt32 req, void *buf, UInt32 *got)
{
    CAS *c = u; ssize_t r = pread(c->fd, buf, req, pos); if (r < 0) { *got = 0; return kAudioFileUnspecifiedError; }
    if (c->x) { uint8_t *b = buf; for (ssize_t i = 0; i < r; i++) b[i] ^= c->x; }
    *got = (UInt32)r; return noErr;
}
static SInt64 cas_size_cb(void *u) { return ((CAS *)u)->size; }
static void cas_close(void *s) { CAS *c = s; if (c->ext) ExtAudioFileDispose(c->ext); if (c->af) AudioFileClose(c->af); if (c->fd >= 0) close(c->fd); free(c); }
static int cas_read(void *s, float *out, int frames)
{
    CAS *c = s; int done = 0;
    for (int tries = 0; done < frames && tries < 2; tries++) {
        AudioBufferList abl; abl.mNumberBuffers = 1; abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = (UInt32)(frames - done) * 8; abl.mBuffers[0].mData = out + 2 * done;
        UInt32 n = (UInt32)(frames - done); if (ExtAudioFileRead(c->ext, &n, &abl) != noErr) break;
        if (n == 0) { ExtAudioFileSeek(c->ext, 0); continue; }   /* the end: round again, as the games' stations do */
        done += (int)n; tries = -1;
    }
    return done;
}
static BOOL cas_open(GCRSource *src, NSString *path, uint8_t x, AudioFileTypeID hint, double salt)
{
    CAS *c = calloc(1, sizeof *c); c->fd = open(path.fileSystemRepresentation, O_RDONLY); c->x = x;
    struct stat st; if (c->fd < 0 || fstat(c->fd, &st) != 0) { cas_close(c); return NO; } c->size = st.st_size;
    if (AudioFileOpenWithCallbacks(c, cas_read_cb, NULL, cas_size_cb, NULL, hint, &c->af) != noErr) { c->af = NULL; cas_close(c); return NO; }
    if (ExtAudioFileWrapAudioFileID(c->af, false, &c->ext) != noErr) { c->ext = NULL; cas_close(c); return NO; }
    AudioStreamBasicDescription ff = {0}; UInt32 sz = sizeof ff; ExtAudioFileGetProperty(c->ext, kExtAudioFileProperty_FileDataFormat, &sz, &ff);
    AudioStreamBasicDescription cf = {.mSampleRate = RATE, .mFormatID = kAudioFormatLinearPCM, .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                      .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8, .mChannelsPerFrame = 2, .mBitsPerChannel = 32};
    if (ExtAudioFileSetProperty(c->ext, kExtAudioFileProperty_ClientDataFormat, sizeof cf, &cf) != noErr) { cas_close(c); return NO; }
    SInt64 len = 0; sz = sizeof len; ExtAudioFileGetProperty(c->ext, kExtAudioFileProperty_FileLengthFrames, &sz, &len);
    if (len > 0 && ff.mSampleRate > 0) {   /* live: where the station is now (each its own offset, so they aren't in step) */
        double dur = (double)len / ff.mSampleRate, at = fmod(CFAbsoluteTimeGetCurrent() + salt, dur);
        ExtAudioFileSeek(c->ext, (SInt64)(at * ff.mSampleRate));
    }
    src->s = c; src->read = cas_read; src->close = cas_close; return YES;
}

/* San Andreas: a station's tracks out of its pack, put together as the game does */
static const uint8_t SA_KEY[16] = {0xEA, 0x3A, 0xC4, 0xA1, 0x9A, 0xA8, 0x14, 0xF3, 0x48, 0xB0, 0xD7, 0x23, 0x9D, 0xE8, 0xFF, 0xF1};
typedef struct { uint32_t off, len; uint8_t ads; } SATrk;
typedef struct { SATrk body; SATrk intro[6]; int ni; SATrk outro[6]; int no; } SAUnit;
typedef struct { stb_vorbis *v; uint8_t *mem; int left, total; } SAPlay;
typedef struct {
    int fd, afd; SATrk *chat; int nc; SAUnit *units; int nu; SATrk *ads; int na;
    SAPlay cur, nxt; int xfTotal, xfPos;
    SATrk q[24]; float qov[24]; int qn; int *bag, bagn, sinceAd, lastUnit; uint64_t rng;
    int srate; AudioConverterRef conv; float conv_in[2 * 4096];   /* the tracks' own rate (32 kHz), converted to the output's */
} SAS;
static uint32_t sa_rand(SAS *s) { s->rng = s->rng * 6364136223846793005ull + 1442695040888963407ull; return (uint32_t)(s->rng >> 33); }
static BOOL sa_load(SAS *s, SATrk t, SAPlay *p)   /* a track decrypted into memory and opened */
{
    int fd = t.ads ? s->afd : s->fd; uint8_t *m = malloc(t.len); if (!m) return NO;
    off_t at = (off_t)t.off + 8068; if (pread(fd, m, t.len, at) != (ssize_t)t.len) { free(m); return NO; }
    for (uint32_t i = 0; i < t.len; i++) m[i] ^= SA_KEY[(at + i) & 15];
    int err = 0; stb_vorbis *v = stb_vorbis_open_memory(m, (int)t.len, &err, NULL); if (!v) { free(m); return NO; }
    p->v = v; p->mem = m; p->total = p->left = (int)stb_vorbis_stream_length_in_samples(v);
    if (!s->srate) s->srate = (int)stb_vorbis_get_info(v).sample_rate;
    return p->left > 0;
}
static void sa_drop(SAPlay *p) { if (p->v) stb_vorbis_close(p->v); free(p->mem); memset(p, 0, sizeof *p); }
static int sa_frames(SAS *s, SATrk t) { SAPlay p = {0}; int n = sa_load(s, t, &p) ? p.left : 0; sa_drop(&p); return n; }
static void sa_push(SAS *s, SATrk t, double overlap) { if (s->qn < 24) { s->q[s->qn] = t; s->qov[s->qn] = (float)overlap; s->qn++; } }
static void sa_plan(SAS *s)   /* the next stretch of the programme: chatter or an advert break, then a song with its intro and outro */
{
    if (s->na && s->sinceAd >= 3) {
        sa_push(s, s->ads[sa_rand(s) % s->na], 0.05); if (sa_rand(s) % 2) sa_push(s, s->ads[sa_rand(s) % s->na], 0.05);
        if (s->nc) sa_push(s, s->chat[sa_rand(s) % s->nc], 0.05); s->sinceAd = 0;
    } else if (s->nc && sa_rand(s) % 100 < 40) sa_push(s, s->chat[sa_rand(s) % s->nc], 0.05);
    if (!s->nu) { if (s->nc) sa_push(s, s->chat[sa_rand(s) % s->nc], 0.05); return; }
    if (!s->bagn) { s->bagn = s->nu; for (int i = 0; i < s->nu; i++) s->bag[i] = i;
                    for (int i = s->nu - 1; i > 0; i--) { int j = (int)(sa_rand(s) % (uint32_t)(i + 1)), t = s->bag[i]; s->bag[i] = s->bag[j]; s->bag[j] = t; } }
    int u = s->bag[--s->bagn]; if (u == s->lastUnit && s->bagn) { int t = s->bag[s->bagn - 1]; s->bag[s->bagn - 1] = u; u = t; } s->lastUnit = u;
    SAUnit *un = &s->units[u];
    if (un->ni) sa_push(s, un->intro[sa_rand(s) % (uint32_t)un->ni], 0.05);
    sa_push(s, un->body, un->ni ? 0.5 : 0.05);
    if (un->no) sa_push(s, un->outro[sa_rand(s) % (uint32_t)un->no], 0.5);
    s->sinceAd++;
}
static SATrk sa_pop(SAS *s, float *ov) { if (!s->qn) sa_plan(s); SATrk t = s->q[0]; *ov = s->qov[0]; memmove(s->q, s->q + 1, sizeof(SATrk) * 23); memmove(s->qov, s->qov + 1, sizeof(float) * 23); s->qn--; return t; }
static float sa_peek_overlap(SAS *s) { if (!s->qn) sa_plan(s); return s->qn ? s->qov[0] : 0; }
static int sa_read_native(SAS *s, float *out, int frames)   /* the programme at the tracks' own rate */
{
    int done = 0; static float tmp[2 * 4096];
    for (int guard = 0; done < frames && guard < 64; guard++) {
        if (!s->cur.v) { float ov; SATrk t = sa_pop(s, &ov); if (!sa_load(s, t, &s->cur)) continue; }
        int ovf = (int)(sa_peek_overlap(s) * s->srate); if (ovf > s->cur.total / 2) ovf = s->cur.total / 2;
        if (!s->nxt.v && ovf > 0 && s->cur.left <= ovf) {   /* the next track comes in under this one's tail */
            float ov; SATrk t = sa_pop(s, &ov); if (sa_load(s, t, &s->nxt)) { s->xfTotal = MAX(1, s->cur.left); s->xfPos = 0; }
        }
        int chunk = MIN(frames - done, 4096); if (!s->nxt.v) chunk = MIN(chunk, s->cur.left - ovf); else chunk = MIN(chunk, s->cur.left);
        if (chunk <= 0) { if (!s->nxt.v && ovf <= 0) { sa_drop(&s->cur); } continue; }
        float *o = out + 2 * done;
        int got = stb_vorbis_get_samples_float_interleaved(s->cur.v, 2, o, chunk * 2);
        if (got <= 0) { s->cur.left = 0; got = 0; }
        if (s->nxt.v && got > 0) {   /* the crossfade, equal power */
            int g2 = stb_vorbis_get_samples_float_interleaved(s->nxt.v, 2, tmp, got * 2); s->nxt.left -= g2;
            for (int i = 0; i < got; i++) {
                double p = MIN(1.0, (double)(s->xfPos + i) / s->xfTotal), a = cos(p * M_PI / 2), b = sin(p * M_PI / 2);
                float l2 = i < g2 ? tmp[2 * i] : 0, r2 = i < g2 ? tmp[2 * i + 1] : 0;
                o[2 * i] = (float)(o[2 * i] * a + l2 * b); o[2 * i + 1] = (float)(o[2 * i + 1] * a + r2 * b);
            }
            s->xfPos += got;
        }
        s->cur.left -= got; done += got;
        if (s->cur.left <= 0) { sa_drop(&s->cur); if (s->nxt.v) { s->cur = s->nxt; memset(&s->nxt, 0, sizeof s->nxt); } }
    }
    if (done < frames) memset(out + 2 * done, 0, sizeof(float) * 2 * (size_t)(frames - done));
    return frames;
}
static OSStatus sa_conv_in(AudioConverterRef c, UInt32 *n, AudioBufferList *io, AudioStreamPacketDescription **pd, void *u)
{
    (void)c; (void)pd; SAS *s = u; UInt32 want = MIN(*n, (UInt32)4096); sa_read_native(s, s->conv_in, (int)want);
    io->mNumberBuffers = 1; io->mBuffers[0].mData = s->conv_in; io->mBuffers[0].mDataByteSize = want * 8; io->mBuffers[0].mNumberChannels = 2;
    *n = want; return noErr;
}
static int sa_read(void *sp, float *out, int frames)   /* San Andreas' streams are 32 kHz: resampled to the output's 48 (played as they were, a fifth too high) */
{
    SAS *s = sp; if (!s->conv) return sa_read_native(s, out, frames);
    UInt32 n = (UInt32)frames; AudioBufferList abl = {.mNumberBuffers = 1, .mBuffers = {{.mNumberChannels = 2, .mDataByteSize = (UInt32)frames * 8, .mData = out}}};
    if (AudioConverterFillComplexBuffer(s->conv, sa_conv_in, s, &n, &abl, NULL) != noErr) n = 0;
    if ((int)n < frames) memset(out + 2 * n, 0, sizeof(float) * 2 * (size_t)(frames - (int)n));
    return frames;
}
static void sa_close(void *sp)
{
    SAS *s = sp; if (s->conv) AudioConverterDispose(s->conv); sa_drop(&s->cur); sa_drop(&s->nxt);
    if (s->fd >= 0) close(s->fd); if (s->afd >= 0) close(s->afd);
    free(s->chat); free(s->units); free(s->ads); free(s->bag); free(s);
}
static BOOL sa_open(GCRSource *src, NSString *root, NSString *pak, double salt)
{
    root = game_root(root);
    NSData *names = [NSData dataWithContentsOfFile:ci_path(root, @[@"audio", @"CONFIG", @"StrmPaks.dat"]) ?: @""], *look = [NSData dataWithContentsOfFile:ci_path(root, @[@"audio", @"CONFIG", @"TrakLkup.dat"]) ?: @""];
    NSString *dir = ci_path(root, @[@"audio", @"STREAMS"]), *pp = ci(dir, pak), *ap = ci(dir, @"ADVERTS");
    if (!names.length || !look.length || !pp) return NO;
    int want = -1, adsPak = -1;
    for (NSUInteger i = 0; i * 16 + 16 <= names.length; i++) {
        char nm[17] = {0}; memcpy(nm, (const char *)names.bytes + i * 16, 16);
        if (!strcasecmp(nm, pak.UTF8String)) want = (int)i; if (!strcasecmp(nm, "ADVERTS")) adsPak = (int)i;
    }
    if (want < 0) return NO;
    SAS *s = calloc(1, sizeof *s); s->fd = open(pp.fileSystemRepresentation, O_RDONLY); s->afd = ap ? open(ap.fileSystemRepresentation, O_RDONLY) : -1; s->lastUnit = -1;
    s->rng = (uint64_t)(CFAbsoluteTimeGetCurrent() * 1000) ^ (uint64_t)(salt * 7919);
    if (s->fd < 0) { sa_close(s); return NO; }
    size_t n = look.length / 12; const uint8_t *L = look.bytes;
    s->chat = calloc(n, sizeof(SATrk)); s->units = calloc(n, sizeof(SAUnit)); s->ads = calloc(n, sizeof(SATrk)); s->bag = calloc(n, sizeof(int));
    SATrk *shorts = calloc(64, sizeof(SATrk)); int *slen = calloc(64, sizeof(int)); __block int ns = 0;
    void (^flush)(void) = ^{   /* the short tracks after a song: runs of equal length are its intros, then its outros; others are chatter */
        if (!s->nu) { for (int i = 0; i < ns; i++) s->chat[s->nc++] = shorts[i]; return; }
        SAUnit *u = &s->units[s->nu - 1]; int i = 0, grp = 0;
        for (int k = 0; k < ns; k++) slen[k] = sa_frames(s, shorts[k]);
        while (i < ns) {
            int j = i + 1; while (j < ns && abs(slen[j] - slen[i]) <= 1) j++;
            if (j - i >= 2 && grp < 2) { for (int k = i; k < j && k - i < 6; k++) { if (grp == 0) u->intro[u->ni++] = shorts[k]; else u->outro[u->no++] = shorts[k]; } grp++; }
            else for (int k = i; k < j; k++) s->chat[s->nc++] = shorts[k];
            i = j;
        }
    };
    for (size_t i = 0; i < n; i++) {
        const uint8_t *e = L + 12 * i; uint32_t off, len; memcpy(&off, e + 4, 4); memcpy(&len, e + 8, 4);
        if (e[0] == adsPak && s->afd >= 0 && len > 16384) { s->ads[s->na++] = (SATrk){off, len, 1}; continue; }
        if (e[0] != want || len <= 16384) continue;   /* (a few slots hold a placeholder: a track of a few bytes) */
        if (len > 1000000) { flush(); ns = 0; s->units[s->nu++].body = (SATrk){off, len, 0}; }
        else if (ns < 64) shorts[ns++] = (SATrk){off, len, 0};
    }
    flush(); free(slen); free(shorts);
    if (getenv("GTAC_RADIO_VERBOSE")) { int ni = 0, no = 0; for (int i = 0; i < s->nu; i++) { ni += s->units[i].ni; no += s->units[i].no; }
        fprintf(stderr, "  %s: %d songs (%d intros, %d outros), %d chatter, %d adverts\n", pak.UTF8String, s->nu, ni, no, s->nc, s->na); }
    if (!s->nu && !s->nc) { sa_close(s); return NO; }
    if (s->nu) {   /* tuning in lands mid-song (the game's stations are already playing) */
        int u = (int)(sa_rand(s) % (uint32_t)s->nu); s->lastUnit = u; SAUnit *un = &s->units[u];
        if (sa_load(s, un->body, &s->cur)) {
            int total = s->cur.left, at = (int)((0.15 + 0.5 * (sa_rand(s) % 1000) / 1000.0) * total);
            if (stb_vorbis_seek(s->cur.v, (unsigned)at)) s->cur.left = total - at;
            if (un->no) sa_push(s, un->outro[sa_rand(s) % (uint32_t)un->no], 0.5);
            s->sinceAd = 1;
        }
    }
    if (!s->srate) s->srate = RATE;
    if (s->srate != RATE) {
        AudioStreamBasicDescription in = {.mSampleRate = s->srate, .mFormatID = kAudioFormatLinearPCM, .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                          .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8, .mChannelsPerFrame = 2, .mBitsPerChannel = 32}, out = in;
        out.mSampleRate = RATE;
        if (AudioConverterNew(&in, &out, &s->conv) != noErr) { s->conv = NULL; sa_close(s); return NO; }
        UInt32 q = kAudioConverterQuality_High; AudioConverterSetProperty(s->conv, kAudioConverterSampleRateConverterQuality, sizeof q, &q);
    }
    src->s = s; src->read = sa_read; src->close = sa_close; return YES;
}
static BOOL source_open(GCRSource *src, int game, NSString *root, int k)
{
    if (game < 0 || game > 2 || k < 0 || k >= COUNT[game]) return NO;
    double salt = 1234.5 * (k + 1) + 977.0 * game;
    if (game == 2) return sa_open(src, root, @(TABLE[2][k].file), salt);
    NSString *p = station_path(game, root, k); if (!p) return NO;
    return cas_open(src, p, game == 1 ? 0x22 : 0, game == 1 ? kAudioFileMP3Type : kAudioFileWAVEType, salt);
}

// ---------------------------------------------------------------- the player: a decoding thread, a ring, the output
enum { CAP = 1 << 15, FILL = 1 << 14 };
static float ring[2 * CAP];
static _Atomic uint64_t wpos, rpos;
static _Atomic int gen, flushedGen, liveGen = -1;          /* a tune bumps gen; the output fades, empties the ring and says so */
static _Atomic float lv[4];                                /* the level and its bass, mid and treble, smoothed */
static _Atomic float volume = 0.85f;   /* (a little under full: some recordings peak over it) */
static pthread_mutex_t reqLock = PTHREAD_MUTEX_INITIALIZER;
static int reqGame = -1, reqStation = -1; static NSString *reqRoot;
static AVAudioEngine *engine; static AVAudioSourceNode *node; static BOOL threadUp;

static void *decode_thread(void *arg)
{
    (void)arg; int have = -1; GCRSource src = {0}; static float buf[2 * 4096]; BOOL failed = NO;
    for (;;) @autoreleasepool {
        int g = atomic_load(&gen);
        if (g != have) { if (src.s) src.close(src.s); memset(&src, 0, sizeof src); have = g; failed = NO; }
        if (atomic_load(&flushedGen) != have) { usleep(2000); continue; }
        if (!src.s && !failed) {
            pthread_mutex_lock(&reqLock); int game = reqGame, k = reqStation; NSString *root = reqRoot; pthread_mutex_unlock(&reqLock);
            if (k < 0) { usleep(20000); continue; }
            if (!source_open(&src, game, root, k)) { failed = YES; continue; }
            if (atomic_load(&gen) != have) continue;
        }
        if (!src.s) { usleep(20000); continue; }
        uint64_t w = atomic_load(&wpos), r = atomic_load(&rpos);
        if (w - r >= FILL) { usleep(5000); continue; }
        int n = (int)MIN((uint64_t)4096, FILL - (w - r)); n = src.read(src.s, buf, n);
        if (n <= 0) { usleep(5000); continue; }
        for (int i = 0; i < n; i++) { uint64_t p = (w + (uint64_t)i) & (CAP - 1); ring[2 * p] = buf[2 * i]; ring[2 * p + 1] = buf[2 * i + 1]; }
        atomic_store(&wpos, w + (uint64_t)n);
        if (atomic_load(&liveGen) != have) atomic_store(&liveGen, have);
    }
    return NULL;
}
static void ensure_output(void)
{
    if (!threadUp) { pthread_t t; pthread_create(&t, NULL, decode_thread, NULL); pthread_detach(t); threadUp = YES; }
    if (engine) { if (!engine.isRunning) [engine startAndReturnError:nil]; return; }
    engine = [AVAudioEngine new];
    AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:RATE channels:2];
    __block int seen = 0; __block float gain = 0, lp = 0, lp2 = 0; static float e[4];
    node = [[AVAudioSourceNode alloc] initWithFormat:fmt renderBlock:^OSStatus(BOOL *silence, const AudioTimeStamp *ts, AVAudioFrameCount count, AudioBufferList *out) {
        (void)ts; float *L = out->mBuffers[0].mData, *R = out->mNumberBuffers > 1 ? out->mBuffers[1].mData : NULL;
        int g = atomic_load(&gen); BOOL retune = g != seen; float want = retune ? 0 : atomic_load(&volume);
        uint64_t r = atomic_load(&rpos), w = atomic_load(&wpos); double sq[4] = {0};
        for (AVAudioFrameCount i = 0; i < count; i++) {
            gain += (want - gain) * (want < gain ? (retune ? 0.004f : 0.0006f) : 0.0002f);   /* out fast at a change, in over ~0.1 s */
            float l = 0, rr = 0; if (r < w) { uint64_t p = r & (CAP - 1); l = ring[2 * p]; rr = ring[2 * p + 1]; r++; }
            l *= gain; rr *= gain; L[i] = l; if (R) R[i] = rr;
            float m = 0.5f * (l + rr); lp += 0.0194f * (m - lp); lp2 += 0.279f * (m - lp2);
            sq[0] += m * m; sq[1] += lp * lp; sq[2] += (lp2 - lp) * (lp2 - lp); sq[3] += (m - lp2) * (m - lp2);
        }
        atomic_store(&rpos, r);
        if (retune && gain < 0.002f) { gain = 0; atomic_store(&rpos, atomic_load(&wpos)); seen = g; atomic_store(&flushedGen, g); }
        static const float K[4] = {2.6f, 3.4f, 4.5f, 7.0f};   /* (each band to about 0..1 for music at the games' level) */
        for (int k = 0; k < 4; k++) { float v = MIN(1.0f, sqrtf((float)(sq[k] / MAX(1u, count))) * K[k]); e[k] += (v - e[k]) * (v > e[k] ? 0.6f : 0.12f); atomic_store(&lv[k], e[k]); }
        *silence = NO; return noErr;
    }];
    [engine attachNode:node];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [engine connect:node to:engine.mainMixerNode format:fmt];   /* (the app runs on macOS 14: the newer form isn't there) */
#pragma clang diagnostic pop
   
    if (getenv("GTAC_RADIO_MUTE")) engine.mainMixerNode.outputVolume = 0;   /* (tests: the levels still move, nothing is heard) */
    [engine startAndReturnError:nil];
}

void gcr_tune(int game, NSString *root, int station)   /* station: an index in the game's table; -1: off */
{
    pthread_mutex_lock(&reqLock); reqGame = game; reqStation = station; reqRoot = [root copy]; pthread_mutex_unlock(&reqLock);
    atomic_fetch_add(&gen, 1);
    static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("radio output", DISPATCH_QUEUE_SERIAL); });   /* (the engine made, started and paused off the main thread: its start took the window's frames for 0.15 s) */
    if (station >= 0) dispatch_async(q, ^{ ensure_output(); });
    else { int g = atomic_load(&gen); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), q, ^{
        if (engine && atomic_load(&gen) == g && engine.isRunning) [engine pause]; for (int k = 0; k < 4; k++) atomic_store(&lv[k], 0); }); }
}
BOOL gcr_live(void) { return atomic_load(&liveGen) == atomic_load(&gen) && reqStation >= 0; }   /* sound for the station tuned now */
void gcr_levels(float out[4]) { for (int k = 0; k < 4; k++) out[k] = atomic_load(&lv[k]); }
void gcr_fade_out(void) { atomic_store(&volume, 0); }

/* development: every station of a game opened and decoded (no sound out), San Andreas' far enough to cross its joins */
int gcr_test(int game, NSString *root, double seconds)
{
    int bad = 0; NSArray *st = gcr_stations(game, root); static float buf[2 * 4096];
    if (!st.count) { fprintf(stderr, "radio %d: no stations in %s\n", game, root.UTF8String); return 1; }
    for (NSDictionary *d in st) {
        int k = [d[@"index"] intValue]; GCRSource src = {0}; double t0 = CACurrentMediaTime();
        if (!source_open(&src, game, root, k)) { fprintf(stderr, "radio %d %-20s OPEN FAILED\n", game, [d[@"name"] UTF8String]); bad++; continue; }
        double sum = 0, peak = 0; long frames = 0, quiet = 0, longestQuiet = 0, nan = 0; long target = (long)(seconds * RATE);
        while (frames < target) {
            int n = src.read(src.s, buf, 4096); if (n <= 0) break;
            for (int i = 0; i < n; i++) { float l = buf[2 * i], r = buf[2 * i + 1]; if (l != l || r != r) { nan++; continue; }
                double m = fabs(l) + fabs(r); sum += l * l + r * r; peak = MAX(peak, m / 2);
                if (m < 2e-4) { quiet++; longestQuiet = MAX(longestQuiet, quiet); } else quiet = 0; }
            frames += n;
        }
        src.close(src.s);
        double rms = sqrt(sum / MAX(1, 2 * frames)); BOOL ok = frames >= target && rms > 0.01 && !nan && longestQuiet < RATE * 3;
        fprintf(stderr, "radio %d %-20s %s  %.0f s decoded in %.2f s  rms %.3f  peak %.2f  longest silence %.2f s%s\n", game, [d[@"name"] UTF8String], ok ? "ok  " : "BAD ",
                frames / (double)RATE, CACurrentMediaTime() - t0, rms, peak, longestQuiet / (double)RATE, nan ? "  NaN!" : "");
        if (!ok) bad++;
    }
    return bad;
}
