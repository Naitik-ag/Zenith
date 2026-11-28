// ZenithNowPlaying: a tiny library that /usr/bin/perl loads to read Now Playing (PLAN.md §3.2).
//
// Since macOS 15.4, MediaRemote only answers Apple-signed processes. perl is one (com.apple.perl),
// so Zenith runs `perl nowplaying.pl <this dylib> zenith_nowplaying_stream`, and perl calls into
// this file. Written for Zenith (MIT); the perl-host idea comes from ungive/mediaremote-adapter.
//
// Protocol: newline-delimited JSON on stdout, commands on stdin. Event-driven: MediaRemote
// notifications, coalesced for 60 ms. Exits when stdin closes, so it can't outlive Zenith.
//
//   out {"type":"artwork","id":"…","data":"<base64>"}       once per new artwork
//   out {"type":"state","playing":true,"title":"…","artist":"…","album":"…","duration":215.3,
//        "elapsed":12.0,"elapsedAt":1764331234.5,"rate":1,"bundle":"com.apple.Music","artworkId":"…"}
//   out {"type":"none"}                                     nothing is playing anywhere
//   in  toggle | play | pause | next | previous | seek <seconds>
//       cmd <MRMediaRemoteCommand> | rate <speed> | skip <±seconds> | shufflemode <n> | repeatmode <n>
//
// State also carries "commands" (the player's supported MRMediaRemoteCommand ids, so Zenith only
// shows controls that work) and, when the player publishes them, shuffle/repeat/rate/liked/explicit.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>
#import <math.h>

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*MRClientStringFn)(id);
typedef Boolean (*MRSendFn)(int, NSDictionary *);
typedef void (*MRSetElapsedFn)(double);
typedef id (*MRLocalOriginFn)(void);
typedef void (*MRGetCommandsFn)(id, dispatch_queue_t, void (^)(NSArray *));
typedef int (*MRCommandInfoIntFn)(id);

static MRGetInfoFn getInfo;
static MRGetPlayingFn getPlaying;
static MRGetClientFn getClient;
static MRClientStringFn clientBundle, clientParentBundle;
static MRSendFn sendCommand;
static MRSetElapsedFn setElapsed;
static MRLocalOriginFn localOrigin;
static MRGetCommandsFn getCommands;
static MRCommandInfoIntFn commandOf, commandEnabled;
static NSString *lastArtworkID;
static BOOL refreshScheduled;

static void emit(NSDictionary *object) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static id orNull(id value) { return value ?: [NSNull null]; }

static void refresh(void) {
    refreshScheduled = NO;
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        if (info.count == 0) { lastArtworkID = nil; emit(@{@"type": @"none"}); return; }
        getPlaying(dispatch_get_main_queue(), ^(BOOL playing) {
            void (^finish)(NSString *, NSArray *) = ^(NSString *bundle, NSArray *commands) {
                NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
                NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
                NSString *album = info[@"kMRMediaRemoteNowPlayingInfoAlbum"];
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSString *artID = nil;
                if ([art isKindOfClass:NSData.class] && art.length > 0) {
                    artID = [NSString stringWithFormat:@"%lx-%lu", (unsigned long)art.hash, (unsigned long)art.length];
                    if (![artID isEqualToString:lastArtworkID]) {
                        emit(@{@"type": @"artwork", @"id": artID, @"data": [art base64EncodedStringWithOptions:0]});
                        lastArtworkID = artID;
                    }
                }
                NSDate *stamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                NSNumber *elapsed = info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
                emit(@{
                    @"type": @"state",
                    @"playing": @(playing),
                    @"title": orNull(title),
                    @"artist": orNull(artist),
                    @"album": orNull(album),
                    @"duration": orNull(info[@"kMRMediaRemoteNowPlayingInfoDuration"]),
                    @"elapsed": orNull(elapsed),
                    @"elapsedAt": @([stamp isKindOfClass:NSDate.class] ? stamp.timeIntervalSince1970 : NSDate.date.timeIntervalSince1970),
                    @"rate": orNull(info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]),
                    @"bundle": orNull(bundle),
                    @"artworkId": orNull(artID),
                    @"commands": commands ?: @[],
                    @"shuffle": orNull(info[@"kMRMediaRemoteNowPlayingInfoShuffleMode"]),
                    @"repeat": orNull(info[@"kMRMediaRemoteNowPlayingInfoRepeatMode"]),
                    @"defaultRate": orNull(info[@"kMRMediaRemoteNowPlayingInfoDefaultPlaybackRate"]),
                    @"liked": orNull(info[@"kMRMediaRemoteNowPlayingInfoIsLiked"] ?: info[@"kMRMediaRemoteNowPlayingInfoIsInWishList"]),
                    @"explicit": orNull(info[@"kMRMediaRemoteNowPlayingInfoIsExplicitTrack"]),
                });
            };
            void (^withBundle)(NSString *) = ^(NSString *bundle) {
                if (!getCommands || !localOrigin || !commandOf) { finish(bundle, @[]); return; }
                getCommands(localOrigin(), dispatch_get_main_queue(), ^(NSArray *infos) {
                    NSMutableArray *ids = [NSMutableArray array];
                    for (id c in infos) {
                        if (commandEnabled && !commandEnabled(c)) continue;
                        [ids addObject:@(commandOf(c))];
                    }
                    finish(bundle, ids);
                });
            };
            if (!getClient || !clientBundle) { withBundle(nil); return; }
            getClient(dispatch_get_main_queue(), ^(id client) {
                NSString *bundle = nil;
                if (client) {
                    bundle = clientParentBundle ? clientParentBundle(client) : nil;
                    if (bundle.length == 0) bundle = clientBundle(client);
                }
                withBundle(bundle);
            });
        });
    });
}

static void scheduleRefresh(void) {
    if (refreshScheduled) return;
    refreshScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ refresh(); });
}

static void runCommand(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    NSString *cmd = parts.firstObject;
    // MRMediaRemoteCommand: 0 play, 1 pause, 2 toggle, 4 next, 5 previous.
    if ([cmd isEqualToString:@"play"]) sendCommand(0, nil);
    else if ([cmd isEqualToString:@"pause"]) sendCommand(1, nil);
    else if ([cmd isEqualToString:@"toggle"]) sendCommand(2, nil);
    else if ([cmd isEqualToString:@"next"]) sendCommand(4, nil);
    else if ([cmd isEqualToString:@"previous"]) sendCommand(5, nil);
    else if ([cmd isEqualToString:@"seek"] && parts.count > 1 && setElapsed) setElapsed(parts[1].doubleValue);
    // Generic MRMediaRemoteCommand: 6 advance shuffle, 7 advance repeat, 21 like, 22 dislike…
    else if ([cmd isEqualToString:@"cmd"] && parts.count > 1) sendCommand(parts[1].intValue, nil);
    // 26 ChangeShuffleMode / 25 ChangeRepeatMode with a target mode (1 off, 3 songs/all, 2 one).
    else if ([cmd isEqualToString:@"shufflemode"] && parts.count > 1)
        sendCommand(26, @{@"kMRMediaRemoteOptionShuffleMode": @(parts[1].intValue)});
    else if ([cmd isEqualToString:@"repeatmode"] && parts.count > 1)
        sendCommand(25, @{@"kMRMediaRemoteOptionRepeatMode": @(parts[1].intValue)});
    // 19 ChangePlaybackRate with the rate option.
    else if ([cmd isEqualToString:@"rate"] && parts.count > 1)
        sendCommand(19, @{@"kMRMediaRemoteOptionPlaybackRate": @(parts[1].floatValue)});
    // 17 SkipForward / 18 SkipBackward with the interval option (podcasts).
    else if ([cmd isEqualToString:@"skip"] && parts.count > 1) {
        double v = parts[1].doubleValue;
        sendCommand(v >= 0 ? 17 : 18, @{@"kMRMediaRemoteOptionSkipInterval": @(fabs(v))});
    }
    else if ([cmd isEqualToString:@"refresh"]) scheduleRefresh();
}

static void readCommands(void) {
    static NSMutableData *buffer;
    buffer = [NSMutableData data];
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        char chunk[512];
        ssize_t n = read(STDIN_FILENO, chunk, sizeof chunk);
        if (n <= 0) exit(0); // Zenith went away
        [buffer appendBytes:chunk length:(NSUInteger)n];
        while (YES) {
            NSRange nl = [buffer rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, buffer.length)];
            if (nl.location == NSNotFound) break;
            NSString *line = [[NSString alloc] initWithData:[buffer subdataWithRange:NSMakeRange(0, nl.location)] encoding:NSUTF8StringEncoding];
            [buffer replaceBytesInRange:NSMakeRange(0, nl.location + 1) withBytes:NULL length:0];
            if (line.length) runCommand(line);
        }
        if (buffer.length > 4096) buffer.length = 0; // garbage guard
    });
    dispatch_resume(src);
    // Keep the source alive for the life of the process.
    static dispatch_source_t keep __attribute__((unused));
    keep = src;
}

/// Called by perl as an XSUB (`void fn(pTHX_ CV *)`); the arguments are ignored. Never returns.
__attribute__((visibility("default")))
void zenith_nowplaying_stream(void *interpreter, void *cv) {
    (void)interpreter; (void)cv;
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    MRRegisterFn reg = mr ? (MRRegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    getInfo = mr ? (MRGetInfoFn)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo") : NULL;
    getPlaying = mr ? (MRGetPlayingFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
    sendCommand = mr ? (MRSendFn)dlsym(mr, "MRMediaRemoteSendCommand") : NULL;
    setElapsed = mr ? (MRSetElapsedFn)dlsym(mr, "MRMediaRemoteSetElapsedTime") : NULL;
    getClient = mr ? (MRGetClientFn)dlsym(mr, "MRMediaRemoteGetNowPlayingClient") : NULL;
    clientBundle = mr ? (MRClientStringFn)dlsym(mr, "MRNowPlayingClientGetBundleIdentifier") : NULL;
    clientParentBundle = mr ? (MRClientStringFn)dlsym(mr, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
    localOrigin = mr ? (MRLocalOriginFn)dlsym(mr, "MRMediaRemoteGetLocalOrigin") : NULL;
    getCommands = mr ? (MRGetCommandsFn)dlsym(mr, "MRMediaRemoteGetSupportedCommandsForOrigin") : NULL;
    commandOf = mr ? (MRCommandInfoIntFn)dlsym(mr, "MRMediaRemoteCommandInfoGetCommand") : NULL;
    commandEnabled = mr ? (MRCommandInfoIntFn)dlsym(mr, "MRMediaRemoteCommandInfoGetEnabled") : NULL;
    if (!reg || !getInfo || !getPlaying || !sendCommand) {
        emit(@{@"type": @"error", @"message": @"MediaRemote symbols missing"});
        exit(2);
    }
    setvbuf(stdout, NULL, _IOFBF, 1 << 16);
    reg(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingPlaybackQueueChangedNotification",
                             @"kMRMediaRemoteSupportedCommandsDidChangeNotification"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *n) { (void)n; scheduleRefresh(); }];
    }
    readCommands();
    emit(@{@"type": @"ready"});
    scheduleRefresh();
    CFRunLoopRun();
    exit(0);
}
