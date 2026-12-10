#import "VSBPrefsSupport.h"
#import <AVFoundation/AVFoundation.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>

static const off_t VSBLimit = 256LL * 1024 * 1024;
static BOOL VSBRealMediaDirectories(void) {
    struct stat st;
    // /var itself is Apple's system alias; only reject redirected mobile folders.
    for (NSString *dir in @[@"/var/mobile", @"/var/mobile/Library", VSBMediaDirectory()])
        if (lstat(dir.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) return NO;
    return YES;
}
static char VSBQueueKey;
dispatch_queue_t VSBPrefsQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.peng.vsblockscreen.prefs", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(q, &VSBQueueKey, &VSBQueueKey, NULL); });
    return q;
}
NSMutableDictionary *VSBEditablePrefs(void) {
    NSDictionary *raw = VSBReadPrefs();
    NSMutableArray *list = [NSMutableArray array];
    NSMutableSet *ids = [NSMutableSet set];
    id rows = raw[@"videos"];
    if ([rows isKindOfClass:NSArray.class]) for (id row in rows) {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        id ident = row[@"id"], path = row[@"videoPath"], cover = row[@"coverPath"], title = row[@"title"];
        if (![ident isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:ident] ||
            [ids containsObject:ident] || ![path isKindOfClass:NSString.class]) continue;
        [ids addObject:ident];
        if (![title isKindOfClass:NSString.class] || ![title length]) title = @"未命名视频";
        if ([title length] > 200) title = [title substringToIndex:200];
        [list addObject:@{@"id":ident, @"title":title, @"videoPath":path,
                          @"coverPath":[cover isKindOfClass:NSString.class] ? cover : @""}];
    }
    return [@{@"enabled":@(VSBBool(raw[@"enabled"], NO)),
              @"soundEnabled":@(VSBBool(raw[@"soundEnabled"], NO)),
              @"volume":@(VSBVolume(raw[@"volume"])),
              @"videoPath":[raw[@"videoPath"] isKindOfClass:NSString.class] ? raw[@"videoPath"] : @"",
              @"videos":list} mutableCopy];
}
void VSBMessage(UIViewController *vc, NSString *title, NSString *message) {
    NSCAssert(NSThread.isMainThread, @"UI must run on main");
    if (!vc.viewIfLoaded.window || vc.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:alert animated:YES completion:nil];
}
// Only UUID-owned direct regular files; unlink never follows a replaced symlink.
BOOL VSBRemoveMedia(NSString *path, NSString *ident) {
    if (![path isKindOfClass:NSString.class] || ![ident isKindOfClass:NSString.class] ||
        ![[NSUUID alloc] initWithUUIDString:ident]) return NO;
    NSArray *names = @[[ident stringByAppendingString:@".mp4"], [ident stringByAppendingString:@".mov"],
                       [ident stringByAppendingString:@".m4v"], [ident stringByAppendingString:@".jpg"],
                       [NSString stringWithFormat:@".%@.partial.mp4",ident],
                       [NSString stringWithFormat:@".%@.partial.mov",ident],
                       [NSString stringWithFormat:@".%@.partial.m4v",ident],
                       [NSString stringWithFormat:@".%@.partial.jpg",ident]];
    if (![names containsObject:path.lastPathComponent] ||
        ![path isEqualToString:path.stringByStandardizingPath] ||
        ![path.stringByDeletingLastPathComponent isEqualToString:VSBMediaDirectory()] ||
        !VSBRealMediaDirectories()) return NO;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0) return errno == ENOENT;
    return S_ISREG(st.st_mode) && unlink(path.fileSystemRepresentation) == 0;
}

@interface VSBImport ()
@property (atomic) BOOL cancelled;
@property (atomic, strong) NSProgress *progress;
@property (nonatomic, copy) void (^completion)(BOOL, NSString *);
@property (nonatomic, copy) NSString *identifier, *stage, *video, *coverStage, *cover, *displayTitle;
@property (nonatomic, strong) AVURLAsset *asset;
@property (nonatomic, strong) AVAssetImageGenerator *generator;
@property (nonatomic) NSUInteger generation, pending;
@property (nonatomic) BOOL finished, sourceReceived;
@property (nonatomic) CFAbsoluteTime deadline;
@end
static VSBImport *VSBActiveImport;

@implementation VSBImport
+ (instancetype)begin:(void (^)(BOOL, NSString *))completion {
    __block VSBImport *job;
    dispatch_sync(VSBPrefsQueue(), ^{
        if (VSBActiveImport) return;
        job = [VSBImport new]; job.completion = completion;
        job.pending = 1; // The provider/Files source callback must drain even on cancel.
        job.identifier = NSUUID.UUID.UUIDString;
        job.deadline = CFAbsoluteTimeGetCurrent() + 120;
        VSBActiveImport = job;
        [job armTimeout:120 message:@"导入超时，请重试。"];
    });
    return job;
}
- (void)attachProgress:(NSProgress *)progress {
    dispatch_async(VSBPrefsQueue(), ^{
        if (self.cancelled || self.finished) [progress cancel];
        else self.progress = progress;
    });
}
- (void)cancel {
    self.cancelled = YES; [self.progress cancel];
    dispatch_async(VSBPrefsQueue(), ^{ [self finish:NO message:@"已取消导入。"]; });
}
- (void)armTimeout:(NSTimeInterval)seconds message:(NSString *)message {
    NSUInteger token = ++self.generation;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), VSBPrefsQueue(), ^{
        VSBImport *job = weakSelf;
        if (job && !job.finished && job.generation == token) [job finish:NO message:message];
    });
}
- (void)releaseIfDrained {
    if (!self.finished || self.pending) return;
    self.asset = nil; self.generator = nil;
    if (VSBActiveImport == self) VSBActiveImport = nil;
}
- (void)settled {
    if (self.pending) --self.pending;
    [self releaseIfDrained];
}
- (void)finish:(BOOL)success message:(NSString *)message {
    if (self.finished) return;
    self.finished = YES; ++self.generation;
    [self.progress cancel]; self.progress = nil;
    [self.asset cancelLoading]; [self.generator cancelAllCGImageGeneration];
    // Keep the single permit until cancelled asset/image callbacks drain.
    // A stuck system decoder blocks new imports rather than spawning more workers.
    if (!success) for (NSString *path in @[self.stage ?: @"", self.coverStage ?: @"", self.video ?: @"", self.cover ?: @""])
        VSBRemoveMedia(path, self.identifier);
    [self releaseIfDrained];
    void (^completion)(BOOL, NSString *) = self.completion; self.completion = nil;
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(success, message); });
}
- (BOOL)copySource:(NSURL *)url {
    if (!url.isFileURL) return NO;
    NSString *ext = url.pathExtension.lowercaseString;
    if (![@[@"mp4", @"mov", @"m4v"] containsObject:ext]) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:VSBMediaDirectory() withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil] ||
        !VSBRealMediaDirectories()) return NO;
    self.stage = [VSBMediaDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@".%@.partial.%@",self.identifier,ext]];
    self.video = [VSBMediaDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@",self.identifier,ext]];
    self.coverStage = [VSBMediaDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@".%@.partial.jpg",self.identifier]];
    self.cover = [VSBMediaDirectory() stringByAppendingPathComponent:[self.identifier stringByAppendingString:@".jpg"]];
    int input = open(url.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (input < 0) return NO;
    struct stat before, after, copied;
    BOOL valid = fstat(input, &before) == 0 && S_ISREG(before.st_mode) && before.st_size > 0 && before.st_size <= VSBLimit;
    int output = valid ? open(self.stage.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600) : -1;
    valid = valid && output >= 0;
    off_t total = 0; char buffer[64 * 1024];
    while (valid) {
        if (self.cancelled || CFAbsoluteTimeGetCurrent() > self.deadline) { valid = NO; break; }
        ssize_t n = read(input, buffer, sizeof(buffer));
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) { valid = NO; break; }
        if (!n) break;
        total += n;
        if (total > VSBLimit || total > before.st_size) { valid = NO; break; }
        ssize_t offset = 0;
        while (offset < n) {
            ssize_t wrote = write(output, buffer + offset, (size_t)(n - offset));
            if (wrote < 0 && errno == EINTR) continue;
            if (wrote <= 0) { valid = NO; break; }
            offset += wrote;
        }
    }
    // Inspect both sizes after copy as well as the original size before any write.
    valid = valid && total == before.st_size && fstat(input, &after) == 0 && after.st_size == before.st_size &&
        fstat(output, &copied) == 0 && copied.st_size == total && copied.st_size <= VSBLimit;
    if (output >= 0) { if (valid && fsync(output) != 0) valid = NO; if (close(output) != 0) valid = NO; }
    close(input);
    NSString *title = url.lastPathComponent.stringByDeletingPathExtension;
    self.displayTitle = title.length ? [title substringToIndex:MIN(title.length, (NSUInteger)200)] : @"导入视频";
    return valid && !self.cancelled;
}
- (void)receiveURL:(NSURL *)url error:(NSError *)error scoped:(BOOL)scoped {
    // dispatch_sync is intentional: PHPicker destroys its temporary URL on return.
    void (^stage)(void) = ^{
        if (self.sourceReceived) return;
        self.sourceReceived = YES;
        [self settled];
        if (self.finished) return;
        BOOL access = scoped && [url startAccessingSecurityScopedResource];
        BOOL ok = NO;
        @try { if (!error && !self.cancelled) ok = [self copySource:url]; }
        @finally { if (access) [url stopAccessingSecurityScopedResource]; }
        if (!ok) { [self finish:NO message:self.cancelled ? @"已取消导入。" : @"无法复制视频。仅支持本地 MP4 / MOV / M4V，大小须为 1 字节至 256 MiB。请先下载云端文件。"]; return; }
        [self validate];
    };
    if (dispatch_get_specific(&VSBQueueKey)) stage(); else dispatch_sync(VSBPrefsQueue(), stage);
}
- (BOOL)loaded:(NSArray<NSString *> *)keys object:(AVAsset *)object {
    for (NSString *key in keys) if ([object statusOfValueForKey:key error:nil] != AVKeyValueStatusLoaded) return NO;
    return YES;
}
- (void)validate {
    if (self.cancelled) { [self finish:NO message:@"已取消导入。"]; return; }
    self.asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:self.stage]
        options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@YES,
                  AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll)}];
    NSArray *keys = @[@"tracks", @"duration", @"playable"];
    [self armTimeout:20 message:@"读取视频信息超时。"];
    NSUInteger token = self.generation; AVURLAsset *asset = self.asset;
    ++self.pending;
    [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
        dispatch_async(VSBPrefsQueue(), ^{
            [self settled];
            if (self.finished || token != self.generation) return;
            // Never touch unloaded AVAsset properties: doing so may block this queue.
            if (![self loaded:keys object:asset]) { [self finish:NO message:@"无法读取视频信息。"]; return; }
            NSArray *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
            double duration = CMTimeGetSeconds(asset.duration);
            AVAssetTrack *track = tracks.firstObject;
            if (!asset.playable || !track || tracks.count > 16 || asset.tracks.count > 16 || !CMTIME_IS_NUMERIC(asset.duration) || !isfinite(duration) || duration <= 0) {
                [self finish:NO message:@"文件没有可播放的视频轨道或有效时长。"]; return;
            }
            NSArray *trackKeys = @[@"naturalSize", @"preferredTransform"];
            ++self.pending;
            [track loadValuesAsynchronouslyForKeys:trackKeys completionHandler:^{
                dispatch_async(VSBPrefsQueue(), ^{
                    [self settled];
                    if (self.finished || token != self.generation) return;
                    for (NSString *key in trackKeys) if ([track statusOfValueForKey:key error:nil] != AVKeyValueStatusLoaded) {
                        [self finish:NO message:@"无法读取视频尺寸。"]; return;
                    }
                    CGSize raw = track.naturalSize; CGAffineTransform transform = track.preferredTransform;
                    BOOL finiteTransform = isfinite(transform.a) && isfinite(transform.b) && isfinite(transform.c) &&
                        isfinite(transform.d) && isfinite(transform.tx) && isfinite(transform.ty);
                    CGRect extent = finiteTransform ? CGRectApplyAffineTransform((CGRect){CGPointZero, raw}, transform) : CGRectNull;
                    if (!finiteTransform || !isfinite(raw.width) || !isfinite(raw.height) || raw.width <= 0 || raw.height <= 0 ||
                        raw.width > 4096 || raw.height > 4096 || !isfinite(extent.origin.x) || !isfinite(extent.origin.y) ||
                        !isfinite(extent.size.width) || !isfinite(extent.size.height) || extent.size.width <= 0 || extent.size.height <= 0 ||
                        extent.size.width > 4096 || extent.size.height > 4096) {
                        [self finish:NO message:@"视频尺寸无效。"]; return;
                    }
                    [self thumbnail:duration];
                });
            }];
        });
    }];
}
- (void)thumbnail:(double)duration {
    if (self.cancelled) { [self finish:NO message:@"已取消导入。"]; return; }
    self.generator = [[AVAssetImageGenerator alloc] initWithAsset:self.asset];
    self.generator.appliesPreferredTrackTransform = YES;
    self.generator.maximumSize = CGSizeMake(320, 320);
    [self armTimeout:20 message:@"生成封面超时。"];
    NSUInteger token = self.generation;
    NSValue *time = [NSValue valueWithCMTime:CMTimeMakeWithSeconds(fmin(0.5, duration / 2), 600)];
    ++self.pending;
    [self.generator generateCGImagesAsynchronouslyForTimes:@[time] completionHandler:^(CMTime __unused requested, CGImageRef image, CMTime __unused actual, AVAssetImageGeneratorResult result, NSError *__unused error) {
        CGImageRef retained = image ? CGImageRetain(image) : NULL;
        dispatch_async(VSBPrefsQueue(), ^{
            [self settled];
            if (!self.finished && token == self.generation) {
                NSData *jpeg = retained && result == AVAssetImageGeneratorSucceeded ? UIImageJPEGRepresentation([UIImage imageWithCGImage:retained], 0.8) : nil;
                if (!jpeg.length || ![jpeg writeToFile:self.coverStage options:NSDataWritingWithoutOverwriting error:nil])
                    [self finish:NO message:@"无法生成或保存封面。"]; 
                else [self commit];
            }
            if (retained) CGImageRelease(retained);
        });
    }];
}
- (void)commit {
    if (self.cancelled) { [self finish:NO message:@"已取消导入。"]; return; }
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm moveItemAtPath:self.stage toPath:self.video error:nil] ||
        ![fm moveItemAtPath:self.coverStage toPath:self.cover error:nil] ||
        !VSBVideoPath(self.video) || !VSBManagedFile(self.cover)) {
        [self finish:NO message:@"无法提交媒体文件，未更改设置。"]; return;
    }
    NSMutableDictionary *prefs = VSBEditablePrefs();
    NSMutableArray *list = [prefs[@"videos"] mutableCopy];
    [list insertObject:@{@"id":self.identifier, @"title":self.displayTitle,
                        @"videoPath":self.video, @"coverPath":self.cover} atIndex:0];
    prefs[@"videos"] = list;
    if (self.cancelled || !VSBSavePrefs(prefs)) {
        [self finish:NO message:@"保存设置失败或导入已取消，已回滚媒体文件。"]; return;
    }
    [self finish:YES message:@"视频已加入视频库。请在预览中选择「应用到锁屏」；启用开关保持不变。"];
}
@end
