#import "PVWMediaStore.h"
#import "../Shared/PVWShared.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <math.h>
#include <errno.h>

static void PVWOnMain(dispatch_block_t block) { dispatch_async(dispatch_get_main_queue(),block); }
static void PVWLibraryDidChange(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),(__bridge CFStringRef)PVWLibraryChangedNotification,NULL,NULL,YES);
}
static NSURL *PVWChildURL(NSString *folder,NSString *name) {
    NSString *base=folder.length?[PVWLibraryRoot() stringByAppendingPathComponent:folder]:PVWLibraryRoot();
    return [NSURL fileURLWithPath:[base stringByAppendingPathComponent:name]];
}
static BOOL PVWWriteAtomic(NSData *data,NSURL *destination,NSError **error) {
    if(!PVWLibraryDirectoriesAreSafe() || !data.length){if(error)*error=PVWError(20,@"素材目录已变化或写入内容为空");return NO;}
    struct stat old;
    if(lstat(destination.fileSystemRepresentation,&old)==0 && (!S_ISREG(old.st_mode)||S_ISLNK(old.st_mode))){if(error)*error=PVWError(21,@"拒绝覆盖非普通文件");return NO;}
    NSURL *temporary=PVWChildURL(@"Staging",[NSUUID.UUID.UUIDString.lowercaseString stringByAppendingString:@".write"]);
    int fd=open(temporary.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0644);
    if(fd<0){if(error)*error=PVWError(22,@"无法创建临时文件");return NO;}
    const uint8_t *bytes=data.bytes;NSUInteger offset=0;BOOL ok=YES;
    while(offset<data.length){ssize_t n=write(fd,bytes+offset,data.length-offset);if(n<0&&errno==EINTR)continue;if(n<=0){ok=NO;break;}offset+=(NSUInteger)n;}
    if(ok)ok=fsync(fd)==0;
    if(close(fd)!=0)ok=NO;
    if(ok && PVWLibraryDirectoriesAreSafe())ok=rename(temporary.fileSystemRepresentation,destination.fileSystemRepresentation)==0;else ok=NO;
    if(!ok){unlink(temporary.fileSystemRepresentation);if(error)*error=PVWError(23,@"素材写入失败，原记录未被替换");return NO;}
    int dir=open(destination.URLByDeletingLastPathComponent.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_CLOEXEC);
    if(dir>=0){fsync(dir);close(dir);}return YES;
}
static BOOL PVWWriteEntries(NSArray *entries,NSError **error) {
    NSArray *checked=PVWValidatedEntries(entries,error);
    if(!checked)return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:@{@"Schema":@1,@"Entries":checked} format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if(!data || data.length>512*1024){if(error && !*error)*error=PVWError(25,@"素材索引过大");return NO;}
    return PVWWriteAtomic(data,PVWChildURL(@"",@"Library.plist"),error);
}
static BOOL PVWSnapshot(NSURL *source,NSURL *destination,NSError **error) {
    int input=open(source.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK);
    if(input<0){if(error)*error=PVWError(30,@"无法读取所选视频，请先下载云端文件");return NO;}
    struct stat st;
    if(fstat(input,&st)!=0 || !S_ISREG(st.st_mode) || st.st_size<=0 || (unsigned long long)st.st_size>PVWMaximumVideoBytes){close(input);if(error)*error=PVWError(31,@"请选择不超过 250 MiB 的普通视频文件");return NO;}
    int output=open(destination.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0644);
    if(output<0){close(input);if(error)*error=PVWError(32,@"无法建立导入暂存文件");return NO;}
    unsigned long long total=0;BOOL ok=YES;uint8_t buffer[65536];
    while(YES){
        ssize_t count=read(input,buffer,sizeof(buffer));if(count<0&&errno==EINTR)continue;if(count==0)break;
        if(count<0 || total+(unsigned long long)count>PVWMaximumVideoBytes){ok=NO;break;}
        ssize_t offset=0;while(offset<count){ssize_t n=write(output,buffer+offset,(size_t)(count-offset));if(n<0&&errno==EINTR)continue;if(n<=0){ok=NO;break;}offset+=n;}
        if(!ok)break;total+=(unsigned long long)count;
    }
    if(total!=(unsigned long long)st.st_size)ok=NO;
    if(ok)ok=fsync(output)==0;
    close(input);if(close(output)!=0)ok=NO;
    if(!ok){unlink(destination.fileSystemRepresentation);if(error)*error=PVWError(33,@"视频复制不完整、文件变化或储存空间不足");}
    return ok;
}
static AVURLAsset *PVWLocalAsset(NSURL *url) {
    return [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@YES,AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll)}];
}
static BOOL PVWLoadKeys(id<AVAsynchronousKeyValueLoading> object,NSArray<NSString *> *keys,dispatch_time_t deadline,NSError **error) {
    dispatch_semaphore_t ready=dispatch_semaphore_create(0);
    [object loadValuesAsynchronouslyForKeys:keys completionHandler:^{dispatch_semaphore_signal(ready);}];
    if(dispatch_semaphore_wait(ready,deadline)!=0){if(error)*error=PVWError(40,@"读取视频或轨道信息超时");return NO;}
    for(NSString *key in keys)if([object statusOfValueForKey:key error:error]!=AVKeyValueStatusLoaded){if(error && !*error)*error=PVWError(41,@"无法读取视频或轨道信息");return NO;}
    return YES;
}
static BOOL PVWPrepareAsset(AVURLAsset *asset,CGSize *presentationSize,NSError **error) {
    // One monotonic deadline covers the asset AND every track; not 20 seconds per track.
    dispatch_time_t deadline=dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC);
    if(!PVWLoadKeys(asset,@[@"playable",@"tracks",@"duration",@"hasProtectedContent"],deadline,error)){[asset cancelLoading];return NO;}
    double duration=CMTimeGetSeconds(asset.duration);
    NSArray<AVAssetTrack *> *tracks=[asset tracksWithMediaType:AVMediaTypeVideo];
    if(!asset.playable || asset.hasProtectedContent || !tracks.count || tracks.count>16 || !isfinite(duration) || duration<PVWMinimumDuration || duration>PVWMaximumDuration){if(error)*error=PVWError(42,@"视频不可播放、受保护、时长无效或轨道数量不受支持");return NO;}
    CGSize firstSize=CGSizeZero;
    for(AVAssetTrack *track in tracks) {
        if(!PVWLoadKeys(track,@[@"naturalSize",@"preferredTransform"],deadline,error)){[asset cancelLoading];return NO;}
        CGSize raw=track.naturalSize;CGAffineTransform transform=track.preferredTransform;
        if(!isfinite(raw.width)||!isfinite(raw.height)||raw.width<1||raw.height<1||raw.width>PVWMaximumDimension||raw.height>PVWMaximumDimension ||
           !isfinite(transform.a)||!isfinite(transform.b)||!isfinite(transform.c)||!isfinite(transform.d)||!isfinite(transform.tx)||!isfinite(transform.ty)){
            if(error)*error=PVWError(57,@"某个视频轨道的原始尺寸或变换无效，单边上限为 4096 像素");return NO;
        }
        CGRect extent=CGRectApplyAffineTransform((CGRect){CGPointZero,raw},transform);
        CGSize size=extent.size;
        if(!isfinite(extent.origin.x)||!isfinite(extent.origin.y)||!isfinite(size.width)||!isfinite(size.height)||size.width<1||size.height<1||size.width>PVWMaximumDimension||size.height>PVWMaximumDimension){
            if(error)*error=PVWError(57,@"某个视频轨道的显示尺寸无效或超过 4096 像素单边限制");return NO;
        }
        if(track==tracks.firstObject)firstSize=size;
    }
    if(presentationSize)*presentationSize=firstSize;
    return YES;
}
static NSData *PVWPosterData(AVAsset *asset,NSTimeInterval seconds,NSError **error) {
    // Serial store calls may time out before AVFoundation acknowledges cancellation.
    // Hold this process-wide decoder permit through the actual terminal callback.
    static dispatch_semaphore_t rendererSlot;static dispatch_once_t once;
    dispatch_once(&once,^{rendererSlot=dispatch_semaphore_create(1);});
    if(dispatch_semaphore_wait(rendererSlot,DISPATCH_TIME_NOW)!=0){if(error)*error=PVWError(46,@"上一项封面解码仍在结束处理中，请稍后重试");return nil;}
    AVAssetImageGenerator *generator=[[AVAssetImageGenerator alloc] initWithAsset:asset];
    generator.appliesPreferredTrackTransform=YES;generator.maximumSize=CGSizeMake(512,512);
    generator.requestedTimeToleranceBefore=CMTimeMakeWithSeconds(0.15,600);generator.requestedTimeToleranceAfter=CMTimeMakeWithSeconds(0.15,600);
    NSLock *gate=[NSLock new];__block BOOL accepting=YES;__block BOOL terminal=NO;__block CGImageRef captured=NULL;__block NSError *failure=nil;
    dispatch_semaphore_t ready=dispatch_semaphore_create(0);
    [generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:CMTimeMakeWithSeconds(seconds,600)]] completionHandler:^(CMTime requested,CGImageRef image,CMTime actual,AVAssetImageGeneratorResult result,NSError *err){
        (void)requested;(void)actual;[gate lock];
        BOOL first=!terminal;terminal=YES;
        if(first && accepting){if(result==AVAssetImageGeneratorSucceeded && image)captured=CGImageRetain(image);else failure=err ?: PVWError(43,@"无法生成视频封面");}
        [gate unlock];
        if(first){dispatch_semaphore_signal(ready);dispatch_semaphore_signal(rendererSlot);}
    }];
    BOOL timedOut=dispatch_semaphore_wait(ready,dispatch_time(DISPATCH_TIME_NOW,15*NSEC_PER_SEC))!=0;
    [gate lock];accepting=NO;CGImageRef result=captured;captured=NULL;NSError *saved=failure;[gate unlock];
    [generator cancelAllCGImageGeneration];
    if(!result){if(error)*error=timedOut?PVWError(44,@"生成封面超时"):saved ?: PVWError(43,@"无法生成视频封面");return nil;}
    UIImage *image=[UIImage imageWithCGImage:result];CGImageRelease(result);
    NSData *jpeg=UIImageJPEGRepresentation(image,0.82);
    if(!jpeg.length || jpeg.length>2*1024*1024){if(error)*error=PVWError(45,@"封面图像大小无效");return nil;}
    return jpeg;
}

@interface PVWMediaStore ()
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic) BOOL importBusy;
@end
@implementation PVWMediaStore
+ (instancetype)sharedStore {static PVWMediaStore *store;static dispatch_once_t once;dispatch_once(&once,^{store=[PVWMediaStore new];store.queue=dispatch_queue_create("com.penggg.videowallpapers.store",DISPATCH_QUEUE_SERIAL);});return store;}
- (void)refreshWithCompletion:(void (^)(NSArray<NSDictionary *> *,NSError *))completion {
    dispatch_async(self.queue,^{NSError *error=nil;NSArray *entries=PVWReadLibraryEntries(&error);PVWOnMain(^{completion(entries ?: @[],error);});});
}
- (NSURL *)videoURLForEntry:(NSDictionary *)entry {return PVWVideoURLForID(entry[@"ID"]);}
- (NSURL *)posterURLForEntry:(NSDictionary *)entry {return PVWPosterURLForID(entry[@"ID"]);}
- (void)finishImport:(NSDictionary *)entry error:(NSError *)error completion:(void (^)(NSDictionary *,NSError *))completion {
    @synchronized(self){self.importBusy=NO;}
    PVWOnMain(^{completion(entry,error);});
}
- (void)importVideoAtURL:(NSURL *)url suggestedName:(NSString *)name completion:(void (^)(NSDictionary *,NSError *))completion {
    @synchronized(self){if(self.importBusy){PVWOnMain(^{completion(nil,PVWError(50,@"已有视频正在导入，请稍候"));});return;}self.importBusy=YES;}
    NSError *failure=nil;
    if(!url.isFileURL || !PVWEnsureLibraryDirectories(&failure)) {
        [self finishImport:nil error:failure ?: PVWError(51,@"请选择本地视频文件") completion:completion];return;
    }
    NSString *ext=url.pathExtension.lowercaseString;
    if(![@[@"mp4",@"mov",@"m4v"] containsObject:ext])ext=name.pathExtension.lowercaseString;
    if(![@[@"mp4",@"mov",@"m4v"] containsObject:ext]){[self finishImport:nil error:PVWError(52,@"支持 MP4、MOV、M4V 视频，请先转换其他格式") completion:completion];return;}
    NSString *identifier=NSUUID.UUID.UUIDString.lowercaseString;
    NSString *filename=[identifier stringByAppendingPathExtension:ext];NSURL *staged=PVWChildURL(@"Staging",filename);
    BOOL scoped=[url startAccessingSecurityScopedResource];__block BOOL copied=NO;__block NSError *copyError=nil;
    NSFileCoordinator *coordinator=[[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:&failure byAccessor:^(NSURL *readURL){copied=PVWSnapshot(readURL,staged,&copyError);}];
    if(scoped)[url stopAccessingSecurityScopedResource];
    if(!copied){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:copyError ?: failure ?: PVWError(53,@"视频导入已取消") completion:completion];return;}
    // PHPicker's temporary source URL is no longer used beyond this point.
    NSString *title=(name.length?name:url.lastPathComponent).stringByDeletingPathExtension;
    if(!title.length)title=@"未命名视频";if(title.length>120)title=[title substringToIndex:120];
    dispatch_async(self.queue,^{@autoreleasepool {
        NSError *error=nil;NSArray *old=PVWReadLibraryEntries(&error);
        if(!old || old.count>=PVWMaximumEntries){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:error ?: PVWError(54,@"素材库最多保存 128 个视频") completion:completion];return;}
        struct stat st;
        if(lstat(staged.fileSystemRepresentation,&st)!=0 || !S_ISREG(st.st_mode) || st.st_size<=0){[self finishImport:nil error:PVWError(55,@"导入暂存文件丢失") completion:completion];return;}
        unsigned long long total=(unsigned long long)st.st_size;for(NSDictionary *e in old)total += [e[@"Bytes"] unsignedLongLongValue];
        if(total>PVWMaximumLibraryBytes){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:PVWError(56,@"素材库总量不能超过 2 GiB，请先删除不需要的视频") completion:completion];return;}
        AVURLAsset *asset=PVWLocalAsset(staged);
        CGSize presentationSize=CGSizeZero;
        if(!PVWPrepareAsset(asset,&presentationSize,&error)){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:error completion:completion];return;}
        double width=presentationSize.width,height=presentationSize.height;
        NSTimeInterval duration=CMTimeGetSeconds(asset.duration);NSTimeInterval posterTime=MIN(0.1,duration/2);
        NSData *poster=PVWPosterData(asset,posterTime,&error);
        if(!poster){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:error completion:completion];return;}
        NSString *posterName=[identifier stringByAppendingPathExtension:@"jpg"];
        NSURL *mediaURL=PVWChildURL(@"Media",filename),*posterURL=PVWChildURL(@"Posters",posterName);
        if(!PVWLibraryDirectoriesAreSafe() || link(staged.fileSystemRepresentation,mediaURL.fileSystemRepresentation)!=0){unlink(staged.fileSystemRepresentation);[self finishImport:nil error:PVWError(58,@"无法提交视频文件，原素材库保持不变") completion:completion];return;}
        if(unlink(staged.fileSystemRepresentation)!=0){unlink(mediaURL.fileSystemRepresentation);[self finishImport:nil error:PVWError(59,@"无法清理视频暂存文件") completion:completion];return;}
        NSDictionary *entry=@{@"ID":identifier,@"Filename":filename,@"Title":title,@"CreatedAt":NSDate.date,@"Duration":@(duration),@"Width":@(width),@"Height":@(height),@"Bytes":@((unsigned long long)st.st_size),@"PosterFilename":posterName,@"PosterTime":@(posterTime)};
        NSMutableArray *updated=[old mutableCopy];[updated insertObject:entry atIndex:0];
        if(!PVWWriteAtomic(poster,posterURL,&error) || !PVWWriteEntries(updated,&error)){unlink(mediaURL.fileSystemRepresentation);unlink(posterURL.fileSystemRepresentation);[self finishImport:nil error:error completion:completion];return;}
        PVWLibraryDidChange();[self finishImport:entry error:nil completion:completion];
    }});
}
- (void)deleteVideoWithID:(NSString *)identifier completion:(void (^)(BOOL,NSError *))completion {
    if(!PVWIsValidVideoID(identifier)){PVWOnMain(^{completion(NO,PVWError(60,@"视频标识无效"));});return;}
    dispatch_async(self.queue,^{
        NSError *error=nil;NSArray *entries=PVWReadLibraryEntries(&error);NSDictionary *target=nil;
        for(NSDictionary *entry in entries)if([entry[@"ID"] isEqualToString:identifier]){target=entry;break;}
        if(!target){PVWOnMain(^{completion(NO,error ?: PVWError(61,@"该视频已不存在"));});return;}
        NSURL *video=PVWVideoURLForID(identifier),*poster=PVWPosterURLForID(identifier);
        NSDictionary *preferences=PVWReadPreferences();NSMutableDictionary *changes=[NSMutableDictionary dictionary];
        if([preferences[@"LockVideoID"] isEqualToString:identifier])changes[@"LockVideoID"]=@"";
        if([preferences[@"HomeVideoID"] isEqualToString:identifier])changes[@"HomeVideoID"]=@"";
        // Stop references before removing media. No unrelated setting is overwritten.
        if(changes.count && !PVWWritePreferences(changes,&error)){PVWOnMain(^{completion(NO,error);});return;}
        NSMutableArray *updated=[entries mutableCopy];[updated removeObject:target];
        if(!PVWWriteEntries(updated,&error)){PVWOnMain(^{completion(NO,PVWError(62,@"删除未完成：素材文件保留；相关视频选择已取消，请重试"));});return;}
        BOOL clean=YES;
        if(video && unlink(video.fileSystemRepresentation)!=0 && errno!=ENOENT)clean=NO;
        if(poster && unlink(poster.fileSystemRepresentation)!=0 && errno!=ENOENT)clean=NO;
        PVWLibraryDidChange();
        PVWOnMain(^{completion(YES,clean?nil:PVWError(63,@"视频已从素材库移除，但有未引用文件未能清理"));});
    });
}
- (void)updatePosterForVideoID:(NSString *)identifier atTime:(NSTimeInterval)time completion:(void (^)(BOOL,NSError *))completion {
    if(!PVWIsValidVideoID(identifier) || !isfinite(time) || time<0){PVWOnMain(^{completion(NO,PVWError(70,@"封面时间无效"));});return;}
    dispatch_async(self.queue,^{@autoreleasepool {
        NSError *error=nil;NSArray *entries=PVWReadLibraryEntries(&error);NSUInteger index=NSNotFound;
        for(NSUInteger i=0;i<entries.count;i++)if([entries[i][@"ID"] isEqualToString:identifier]){index=i;break;}
        NSURL *video=PVWVideoURLForID(identifier);
        if(index==NSNotFound || !video){PVWOnMain(^{completion(NO,error ?: PVWError(71,@"视频文件不可读取"));});return;}
        NSDictionary *old=entries[index];double duration=[old[@"Duration"] doubleValue];double seconds=MIN(time,MAX(0,duration-0.01));
        AVURLAsset *asset=PVWLocalAsset(video);
        if(!PVWPrepareAsset(asset,NULL,&error)){PVWOnMain(^{completion(NO,error);});return;}
        NSData *jpeg=PVWPosterData(asset,seconds,&error);
        if(!jpeg){PVWOnMain(^{completion(NO,error);});return;}
        NSURL *destination=PVWChildURL(@"Posters",old[@"PosterFilename"]);
        NSURL *existing=PVWPosterURLForID(identifier);NSData *previous=existing?[NSData dataWithContentsOfURL:existing]:nil;
        if(!PVWWriteAtomic(jpeg,destination,&error)){PVWOnMain(^{completion(NO,error);});return;}
        NSMutableDictionary *replacement=[old mutableCopy];replacement[@"PosterTime"]=@(seconds);
        NSMutableArray *updated=[entries mutableCopy];updated[index]=replacement;
        if(!PVWWriteEntries(updated,&error)){
            BOOL restored=previous?PVWWriteAtomic(previous,destination,NULL):(unlink(destination.fileSystemRepresentation)==0);
            PVWOnMain(^{completion(NO,restored?error:PVWError(72,@"封面元数据写入失败且回退不完整，请重新选择封面"));});return;
        }
        PVWLibraryDidChange();PVWOnMain(^{completion(YES,nil);});
    }});
}
@end
