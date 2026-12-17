// MediaHelper: 지금 재생 중인 음악 정보를 JSON 한 줄씩 표준 출력으로 내보내는 작은 라이브러리.
//
// macOS 15.4부터 MediaRemote(비공개 프레임워크)의 "지금 재생 중" 정보는 Apple 프로세스에만 열려 있다.
// 그래서 이 라이브러리를 Apple이 서명한 /usr/bin/perl에 불러들여(media-helper.pl) 그 안에서 MediaRemote를 부른다.
// 같은 원리를 쓰는 오픈소스로 mediaremote-adapter(BSD-3)가 있으며, 이 파일은 그 코드를 가져오지 않고 새로 작성했다.
//
// 내보내는 줄: {"playing":bool,"title":..,"artist":..,"album":..,"duration":초,"elapsed":초,"rate":배속,
//              "timestamp":유닉스초,"bundle":번들ID,"artwork":base64(제목이나 앨범이 바뀐 경우에만)}

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <dlfcn.h>

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRIsPlayingFn)(dispatch_queue_t, void (^)(BOOL));
typedef void (*MRGetPIDFn)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef NSString *(*MRClientBundleFn)(id);

static MRRegisterFn mrRegister;
static MRGetInfoFn mrGetInfo;
static MRIsPlayingFn mrIsPlaying;
static MRGetPIDFn mrGetPID;
// 재생 앱 정보(있으면): 프로세스 번호로 앱 이름을 못 찾을 때 쓴다(2026-12-17)
static MRGetClientFn mrGetClient;
static MRClientBundleFn mrClientBundle, mrClientParentBundle;
static NSString *lastArtworkKey = nil;

static BOOL loadMediaRemote(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!h) return NO;
    mrRegister = (MRRegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
    mrGetInfo = (MRGetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    mrIsPlaying = (MRIsPlayingFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    mrGetPID = (MRGetPIDFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationPID");
    mrGetClient = (MRGetClientFn)dlsym(h, "MRMediaRemoteGetNowPlayingClient");
    mrClientBundle = (MRClientBundleFn)dlsym(h, "MRNowPlayingClientGetBundleIdentifier");
    mrClientParentBundle = (MRClientBundleFn)dlsym(h, "MRNowPlayingClientGetParentAppBundleIdentifier");
    return mrRegister && mrGetInfo && mrIsPlaying && mrGetPID;
}

static void emit(NSDictionary *obj) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    if (!d) return;
    fwrite(d.bytes, 1, d.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

/// 지금 재생 정보를 모아 한 줄 내보낸다.
static void report(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    mrGetInfo(q, ^(NSDictionary *info) {
        mrIsPlaying(q, ^(BOOL playing) {
            mrGetPID(q, ^(int pid) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"playing"] = @(playing);
                NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
                NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
                NSString *album = info[@"kMRMediaRemoteNowPlayingInfoAlbum"];
                if (title) out[@"title"] = title;
                if (artist) out[@"artist"] = artist;
                if (album) out[@"album"] = album;
                id dur = info[@"kMRMediaRemoteNowPlayingInfoDuration"];
                id el = info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
                id rate = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
                NSDate *ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                if (dur) out[@"duration"] = dur;
                if (el) out[@"elapsed"] = el;
                if (rate) out[@"rate"] = rate;
                if ([ts isKindOfClass:[NSDate class]]) out[@"timestamp"] = @([ts timeIntervalSince1970]);
                if (pid > 0) {
                    NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
                    if (app.bundleIdentifier) out[@"bundle"] = app.bundleIdentifier;
                }
                // 프로세스 번호로 앱 이름을 못 찾았으면(재생 전용 프로세스 등) 재생 앱 정보의 앱 이름을 쓴다
                if (!out[@"bundle"] && mrGetClient) {
                    __block NSString *fallback = nil;
                    dispatch_semaphore_t done = dispatch_semaphore_create(0);
                    mrGetClient(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(id client) {
                        if (client) {
                            NSString *parent = mrClientParentBundle ? mrClientParentBundle(client) : nil;
                            NSString *own = mrClientBundle ? mrClientBundle(client) : nil;
                            fallback = parent.length ? parent : (own.length ? own : nil);
                        }
                        dispatch_semaphore_signal(done);
                    });
                    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)));
                    if (fallback) out[@"bundle"] = fallback;
                }
                // Apple Music: 앱이 "재생 중 아님"으로 알려도 재생 속도가 0보다 크면 재생 중으로 본다
                // (2026-12-17: 다른 Mac에서 Apple Music이 노치에 뜨지 않는다는 제보. 재생 정보가 엇갈려 오는 경우를 막는다.
                //  스포티파이는 멈추는 순간 "멈춤, 속도 1"을 먼저 보내므로 여기에 넣지 않는다)
                id rateValue = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
                BOOL rateOn = [rateValue respondsToSelector:@selector(doubleValue)] && [rateValue doubleValue] > 0;
                if (!playing && rateOn && [out[@"bundle"] hasPrefix:@"com.apple.Music"]) out[@"playing"] = @YES;
                // 앨범 아트는 곡(제목+앨범)이 바뀐 경우에만 보낸다
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSString *key = [NSString stringWithFormat:@"%@|%@|%lu", title ?: @"", album ?: @"", (unsigned long)art.length];
                if (art.length > 0 && ![key isEqualToString:lastArtworkKey]) {
                    out[@"artwork"] = [art base64EncodedStringWithOptions:0];
                    lastArtworkKey = key;
                }
                emit(out);
            });
        });
    });
}

/// perl의 DynaLoader가 부르는 진입점(XSUB 모양: 인자 두 개는 쓰지 않는다).
/// mode는 환경 변수 NN_MEDIA_MODE로 받는다. "get"이면 한 번만 내보내고 끝, 아니면 바뀔 때마다 계속 내보낸다.
void nn_media_main(void *perl, void *cv) {
    (void)perl; (void)cv;
    @autoreleasepool {
        if (!loadMediaRemote()) {
            emit(@{@"error": @"MediaRemote를 불러오지 못했습니다"});
            exit(1);
        }
        const char *mode = getenv("NN_MEDIA_MODE");
        if (mode && strcmp(mode, "send") == 0) {
            // 재생 조작: NN_MEDIA_CMD = MRCommand 번호(2 재생/일시정지, 4 다음, 5 이전)
            typedef Boolean (*MRSendFn)(int, NSDictionary *);
            void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
            MRSendFn send = h ? (MRSendFn)dlsym(h, "MRMediaRemoteSendCommand") : NULL;
            const char *cmd = getenv("NN_MEDIA_CMD");
            if (!send || !cmd) exit(1);
            send(atoi(cmd), nil);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                exit(0);
            });
            CFRunLoopRun();
            return;
        }
        if (mode && strcmp(mode, "seek") == 0) {
            // 재생 위치 이동: NN_MEDIA_POS = 초
            typedef void (*MRSetElapsedFn)(double);
            void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
            MRSetElapsedFn seek = h ? (MRSetElapsedFn)dlsym(h, "MRMediaRemoteSetElapsedTime") : NULL;
            const char *pos = getenv("NN_MEDIA_POS");
            if (!seek || !pos) exit(1);
            seek(atof(pos));
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                exit(0);
            });
            CFRunLoopRun();
            return;
        }
        if (mode && strcmp(mode, "get") == 0) {
            report();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                exit(0);
            });
            CFRunLoopRun();
            return;
        }
        mrRegister(dispatch_get_main_queue());
        NSArray *names = @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"];
        for (NSString *n in names) {
            [[NSNotificationCenter defaultCenter] addObserverForName:n object:nil queue:nil
                                                          usingBlock:^(NSNotification *note) { report(); }];
        }
        report();
        // 부모(NotchNoti)가 끝나면 표준 입력이 닫히므로 같이 끝낸다
        dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(src, ^{
            char buf[64];
            if (read(STDIN_FILENO, buf, sizeof buf) <= 0) exit(0);
        });
        dispatch_resume(src);
        CFRunLoopRun();
    }
}
