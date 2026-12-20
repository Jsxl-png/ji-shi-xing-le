#import "PMPrefsController.h"
#import "PMStore.h"
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <AVKit/AVKit.h>
#import <math.h>
#import <AVFoundation/AVFoundation.h>
#import <sys/stat.h>
#import <notify.h>
#import <stdlib.h>
#import <stdio.h>
#import "../PMDiagnostics.h"

// PM_DIAGNOSTIC_NATIVE_BEGIN: scalar parsing/notify helpers also exercised off-device.
// Contract offsets deliberately do not depend on the runtime's choice of macro names.
enum { PMDiagnosticV3 = 3, PMDiagnosticHomeABase = 68, PMDiagnosticHomeBBase = 132,
       PMDiagnosticHomeMeta = 196, PMDiagnosticV3ExtraCount = 197,
       PMDiagnosticV3TokenCount = 206 };
typedef char PMDiagnosticV3WireSize[(PM_DIAG_VERSION == PMDiagnosticV3 &&
    PM_DIAG_EXTRA_COUNT == PMDiagnosticV3ExtraCount && PM_DIAG_TOKEN_COUNT == PMDiagnosticV3TokenCount &&
    PM_DIAG_HISTORY_CAPACITY == 64 && PM_DIAG_HOME_HISTORY_CAPACITY == 64 &&
    PM_DIAG_EXTRA_HOME_A_BASE == PMDiagnosticHomeABase && PM_DIAG_EXTRA_HOME_B_BASE == PMDiagnosticHomeBBase &&
    PM_DIAG_EXTRA_HOME_META == PMDiagnosticHomeMeta) ? 1 : -1];
typedef struct {
    uint64_t runtime;
    uint64_t scenes[PM_DIAG_SCENE_COUNT];
    uint64_t extras[PM_DIAG_EXTRA_COUNT];
} PMDiagnosticSnapshot;
enum { PMDiagnosticPending, PMDiagnosticRuntimeReadFailed, PMDiagnosticSceneReadFailed,
       PMDiagnosticExtraReadFailed, PMDiagnosticIncompatible, PMDiagnosticComplete };
static void PMDiagnosticCancelTokens(int tokens[PM_DIAG_TOKEN_COUNT]) {
    for (unsigned i = 0; i < PM_DIAG_TOKEN_COUNT; ++i) {
        if (tokens[i] != NOTIFY_TOKEN_INVALID) notify_cancel(tokens[i]);
        tokens[i] = NOTIFY_TOKEN_INVALID;
    }
}
static int PMDiagnosticRegisterChecks(int tokens[PM_DIAG_TOKEN_COUNT]) {
    if (notify_register_check(PM_DIAG_REQUEST,&tokens[0]) != NOTIFY_STATUS_OK ||
        notify_register_check(PM_DIAG_RUNTIME,&tokens[1]) != NOTIFY_STATUS_OK) return 0;
    for (unsigned i = 0; i < PM_DIAG_SCENE_COUNT; ++i) {
        char name[128];
        snprintf(name,sizeof(name),"%s%u",PM_DIAG_SCENE_PREFIX,i);
        if (notify_register_check(name,&tokens[i+2]) != NOTIFY_STATUS_OK) return 0;
    }
    for (unsigned i = 0; i < PM_DIAG_EXTRA_COUNT; ++i) {
        char name[128];
        snprintf(name,sizeof(name),"%s%u",PM_DIAG_EXTRA_PREFIX,i);
        if (notify_register_check(name,&tokens[i+9]) != NOTIFY_STATUS_OK) return 0;
    }
    return 1;
}
static int PMDiagnosticReadSnapshot(const int tokens[PM_DIAG_TOKEN_COUNT], uint64_t nonce,
                                    PMDiagnosticSnapshot *snapshot) {
    uint64_t before = 0, after = 0;
    if (!nonce || notify_get_state(tokens[8],&before) != NOTIFY_STATUS_OK || before != nonce) return PMDiagnosticPending;
    if (notify_get_state(tokens[1],&snapshot->runtime) != NOTIFY_STATUS_OK) return PMDiagnosticRuntimeReadFailed;
    for (unsigned i = 0; i < PM_DIAG_SCENE_COUNT; ++i) {
        if (notify_get_state(tokens[i+2],&snapshot->scenes[i]) != NOTIFY_STATUS_OK) return PMDiagnosticSceneReadFailed;
    }
    // All 197 extras, including every physical A/B slot and both metadata words, are required.
    for (unsigned i = 0; i < PM_DIAG_EXTRA_COUNT; ++i) {
        if (notify_get_state(tokens[i+9],&snapshot->extras[i]) != NOTIFY_STATUS_OK) return PMDiagnosticExtraReadFailed;
    }
    if (notify_get_state(tokens[8],&after) != NOTIFY_STATUS_OK || after != nonce || before != after) return PMDiagnosticPending;
    // An old runtime must not pass even if someone accidentally builds with a v2 header.
    if ((snapshot->runtime & UINT64_C(255)) != PMDiagnosticV3 || !(snapshot->runtime & PM_DIAG_INJECTED)) return PMDiagnosticIncompatible;
    return PMDiagnosticComplete;
}
static int PMDiagnosticHistoryLayout(uint64_t meta, unsigned *count, unsigned *start, uint32_t *sequence) {
    const uint64_t allowed = UINT64_C(0x0000ffffffff3f7f);
    unsigned n = (unsigned)(meta & 127), next = (unsigned)((meta >> 8) & 63);
    uint32_t total = (uint32_t)(meta >> 16);
    if ((meta & ~allowed) || n > PM_DIAG_HISTORY_CAPACITY) return 0;
    // Before filling, slots must be 0..n-1; after filling, next follows total
    // until saturation. At UINT32_MAX the cursor keeps moving, so do not infer it.
    if (n < PM_DIAG_HISTORY_CAPACITY ? (total != n || next != n) :
        (total < PM_DIAG_HISTORY_CAPACITY || (total != UINT32_MAX && next != total % PM_DIAG_HISTORY_CAPACITY))) return 0;
    *count = n; *start = (next + PM_DIAG_HISTORY_CAPACITY - n) % PM_DIAG_HISTORY_CAPACITY;
    *sequence = total;
    return 1;
}
static int PMDiagnosticEventValid(uint64_t word) {
    unsigned scene = (unsigned)(word & 7), event = (unsigned)((word >> 3) & 31);
    return scene <= 6 && event >= PMDiagEventReconcile && event <= PMDiagEventNoncurrentIgnored &&
        ((word >> 8) & 255) <= PMDiagGateControlCover && ((word >> 16) & 255) <= PMDiagMountWindowSet;
}
static int PMDiagnosticHomePairValid(uint64_t a, uint64_t b) {
    unsigned event = (unsigned)((a >> 3) & 31);
    if (!PMDiagnosticEventValid(a) || (a & 7) != 4 ||
        (event != PMDiagEventReconcile && event != PMDiagEventSafety)) return 0;
    if ((b & UINT64_C(0x0000ffc000000000)) || !(b & PM_DIAG_BIT(36)) || (b & 3) == 3 ||
        (uint16_t)(b >> 48) != (uint16_t)(a >> 32)) return 0;
    unsigned currentKind = (unsigned)((b >> 32) & 3), canonicalKind = (unsigned)((b >> 34) & 3);
    if (!!(b & PM_DIAG_BIT(15)) != !!currentKind || !!(b & PM_DIAG_BIT(14)) != !!canonicalKind) return 0;
    if ((b & PM_DIAG_BIT(16)) && (!(b & PM_DIAG_BIT(14)) || !(b & PM_DIAG_BIT(15)))) return 0;
    if ((b & PM_DIAG_BIT(17)) && !(b & PM_DIAG_BIT(15))) return 0;
    if ((b & (PM_DIAG_BIT(18) | PM_DIAG_BIT(19) | PM_DIAG_BIT(21))) && !(b & PM_DIAG_BIT(17))) return 0;
    if ((b & (PM_DIAG_BIT(22) | PM_DIAG_BIT(23))) && !(b & PM_DIAG_BIT(21))) return 0;
    return 1;
}
static const char *PMDiagnosticBoolean(uint64_t value, unsigned bit, int known) {
    return !known ? "unknown" : (value & PM_DIAG_BIT(bit)) ? "yes" : "no";
}
static const char *PMDiagnosticFrontResult(uint64_t value) {
    static const char *const names[] = { "unknown", "nil", "explicitSpringBoardHome", "other/unrecognized" };
    return names[(value >> 2) & 3];
}
static const char *PMDiagnosticControllerKind(unsigned kind) {
    static const char *const names[] = { "0:unknown", "1:SBHomeScreenVC", "2:SBIconController", "3:otherUIViewController" };
    return names[kind & 3];
}
// This exact scalar formatter is used by UIKit and the extracted-C tests.
// Identity is boolean only: unavailable pointers/views do not become false equality/no-host.
static int PMDiagnosticHomeSummary(char *out, size_t size, uint64_t a, uint64_t b) {
    if (!PMDiagnosticHomePairValid(a,b)) return snprintf(out,size,"malformed Home A/B pair; rejected (not empty)");
    int canonical = !!(b & PM_DIAG_BIT(14)), current = !!(b & PM_DIAG_BIT(15));
    int loaded = current && !!(b & PM_DIAG_BIT(17)), scene = !!(b & PM_DIAG_BIT(21));
    static const char *const sources[] = { "none", "SpringBoard", "workspace" };
    return snprintf(out,size,
        "B contextLow48=0x%012llx (raw bitdata; availability-qualified interpretations below)\n"
        "joint front: source=%s result=%s frontGetter=%s bundleGetter=%s rawHome=%s\n"
        "canonical/current identity: typedGetter=%s canonicalKnown=%s canonicalKind=%s currentKnown=%s currentKind=%s equal=%s\n"
        "current view: loaded=%s registeredHomeOwner=%s visible=%s lifecycleFlag=%s\n"
        "windowScene: known=%s foregroundActive=%s equalsHomeInactiveScene=%s; screen: known=%s on=%s\n"
        "lock: getter=%s lockedOrUnknown(raw)=%s interpreted=%s; CC: getter=%s presentedOrUnknown(raw)=%s interpreted=%s latch=%s viewVisible=%s\n"
        "conditions: controlCover=%s lockCover=%s aggregateHome=%s sceneEnabled=%s selected=%s fileOK=%s freshReconcile=%s actualFrontEventSincePreviousCapture=%s\n",
        (unsigned long long)(b & UINT64_C(0x0000ffffffffffff)),
        sources[b & 3],PMDiagnosticFrontResult(b),PMDiagnosticBoolean(b,4,1),PMDiagnosticBoolean(b,5,1),PMDiagnosticBoolean(b,12,1),
        PMDiagnosticBoolean(b,13,1),PMDiagnosticBoolean(b,14,1),PMDiagnosticControllerKind((unsigned)(b >> 34)),
        PMDiagnosticBoolean(b,15,1),PMDiagnosticControllerKind((unsigned)(b >> 32)),PMDiagnosticBoolean(b,16,canonical && current),
        PMDiagnosticBoolean(b,17,current),PMDiagnosticBoolean(b,18,loaded),PMDiagnosticBoolean(b,19,loaded),PMDiagnosticBoolean(b,20,1),
        PMDiagnosticBoolean(b,21,1),PMDiagnosticBoolean(b,22,scene),PMDiagnosticBoolean(b,23,scene),
        PMDiagnosticBoolean(b,24,1),PMDiagnosticBoolean(b,25,!!(b & PM_DIAG_BIT(24))),
        PMDiagnosticBoolean(b,6,1),PMDiagnosticBoolean(b,7,1),
        !(b & PM_DIAG_BIT(6)) || (b & PM_DIAG_BIT(7)) ? "locked-or-unknown" : "unlocked",
        PMDiagnosticBoolean(b,8,1),PMDiagnosticBoolean(b,9,1),PMDiagnosticBoolean(b,9,!!(b & PM_DIAG_BIT(8))),PMDiagnosticBoolean(b,10,1),PMDiagnosticBoolean(b,11,1),
        PMDiagnosticBoolean(b,26,1),PMDiagnosticBoolean(b,27,1),PMDiagnosticBoolean(b,28,1),PMDiagnosticBoolean(b,29,1),PMDiagnosticBoolean(b,30,1),PMDiagnosticBoolean(b,31,1),
        PMDiagnosticBoolean(b,36,1),PMDiagnosticBoolean(b,37,1));
}
static int PMDiagnosticSnapshotAge(uint64_t runtime, uint64_t age, uint32_t *seconds) {
    uint32_t last = (uint32_t)age, request = (uint32_t)(age >> 32);
    // Conservatively unknown at baseline zero (also ambiguous with no reconcile).
    if (!(runtime & PM_DIAG_READY) || !last || last == UINT32_MAX || request == UINT32_MAX || request < last) return 0;
    *seconds = request - last;
    return 1;
}
// PM_DIAGNOSTIC_NATIVE_END

static NSString *PMDiagnosticYes(uint64_t value, unsigned bit) {
    return (value & PM_DIAG_BIT(bit)) ? @"是" : @"否";
}
static NSString *PMDiagnosticGateName(unsigned code) {
    NSArray<NSString *> *names = @[@"准入通过",@"运行未就绪",@"总开关关闭",@"屏幕未知",@"屏幕关闭",@"音频中断",
        @"场景关闭",@"未选择",@"文件未通过检查",@"无宿主",@"聚合宿主不可见",@"无控制器",@"非当前所有者",
        @"生命周期未激活",@"锁定或未知",@"前台非Home",@"锁屏覆盖",@"控制中心覆盖"];
    return code < names.count ? names[code] : @"未知gate";
}
static NSString *PMDiagnosticMountName(unsigned code) {
    NSArray<NSString *> *names = @[@"未尝试",@"结构验证通过（非实际像素证明）",@"所有者不匹配",@"不支持",
        @"背景getter不可用",@"前景getter不可用",@"无父视图",@"背景不在宿主内",@"背景不可见",@"背景不安全",
        @"分支顺序不安全",@"覆盖范围不足",@"兄弟视图不安全",@"Z平面不安全",@"壁纸控制器不安全",@"壁纸窗口不安全",
        @"场景未激活",@"场景不匹配",@"窗口顺序不安全",@"中间窗口遮挡风险",@"Home祖先不透明",@"存在呈现前景",
        @"背景分支不安全",@"所有者不可见",@"表面已脱离",@"表面分支已变",@"表面Z已变",@"表面顺序已变",
        @"位于所有者之外",@"非有限几何值",@"屏幕不匹配",@"安全检查无表面",@"卡片契约不满足",@"窗口集合不安全"];
    return code < names.count ? names[code] : @"未知mount";
}
static NSString *PMDiagnosticEventName(unsigned code) {
    NSArray<NSString *> *names = @[@"无事件",@"reconcile",@"加载",@"布局",@"将出现",@"已出现",@"将消失",@"已消失",
        @"前台变化",@"锁状态",@"屏幕状态",@"CC将呈现",@"CC已呈现",@"CC将关闭",@"CC已关闭",@"场景激活",
        @"场景停用",@"重载",@"安全检查",@"内存",@"音频中断",@"启动接管",@"转场取消",@"壁纸失效",@"忽略非当前"];
    return code < names.count ? names[code] : @"未知事件";
}
static NSString *PMDiagnosticSceneName(unsigned scene) {
    return scene < PM_DIAG_SCENE_COUNT ? PMSceneTitle(PMScenes()[scene]) : (scene == 6 ? @"全局" : @"未知场景");
}
static void PMDiagnosticAppendHomeHistory(NSMutableString *text, NSArray<NSNumber *> *extras) {
    unsigned count = 0, start = 0;
    uint32_t sequence = 0;
    uint64_t meta = extras[PMDiagnosticHomeMeta].unsignedLongLongValue;
    [text appendString:@"\nHome 联合上下文专用ring（v3，至多64项；独立于旧通用ring；按物理槽元数据 oldest→newest）\n"];
    if (!PMDiagnosticHistoryLayout(meta,&count,&start,&sequence)) {
        [text appendString:@"Home metadata格式错误（保留位/count/next/fullsequence）；拒绝解析，不推断为空。\n"];
        return;
    }
    [text appendFormat:@"count=%u startSlot=%u fullsequence=%u（32位饱和，非唯一ID）\n",count,start,sequence];
    if (!count) [text appendString:@"无保留Home联合样本；不是没有宿主/未注入的证据。\n"];
    for (unsigned n = 0; n < count; ++n) {
        unsigned slot = (start+n) % PM_DIAG_HISTORY_CAPACITY;
        uint64_t a = extras[PMDiagnosticHomeABase+slot].unsignedLongLongValue;
        uint64_t b = extras[PMDiagnosticHomeBBase+slot].unsignedLongLongValue;
        if (!PMDiagnosticHomePairValid(a,b)) {
            [text appendFormat:@"#%u slot%u Home A/B格式错误（scene/event/gate/mount/context保留位/可用性/pairtag）；拒绝该条，不推断为空。\n",n+1,slot];
            continue;
        }
        unsigned gate = (unsigned)((a >> 8) & 255), mount = (unsigned)((a >> 16) & 255);
        unsigned seconds = (unsigned)(a >> 48), seq = (unsigned)((a >> 32) & 65535);
        NSString *stamp = seconds == 65535 ? @"t≥65535s（饱和，年龄unknown）" : [NSString stringWithFormat:@"t=%us（相对基线，非年龄）",seconds];
        [text appendFormat:@"#%u slot%u Home %@ %@ seq16=%u pairtag=%u gate%u:%@ mount%u:%@\n"
            "A: owner%@ life%@ visible%@ eligible%@ tried%@ mounted%@ player%@ retired%@\n",
            n+1,slot,PMDiagnosticEventName((unsigned)((a >> 3) & 31)),stamp,seq,(unsigned)(b >> 48),
            gate,PMDiagnosticGateName(gate),mount,PMDiagnosticMountName(mount),
            PMDiagnosticYes(a,24),PMDiagnosticYes(a,25),PMDiagnosticYes(a,26),PMDiagnosticYes(a,27),
            PMDiagnosticYes(a,28),PMDiagnosticYes(a,29),PMDiagnosticYes(a,30),PMDiagnosticYes(a,31)];
        char summary[2048];
        int length = PMDiagnosticHomeSummary(summary,sizeof(summary),a,b);
        if (length < 0 || (size_t)length >= sizeof(summary)) [text appendString:@"联合上下文格式化失败；不作状态结论。\n"];
        else [text appendFormat:@"%s",summary];
    }
}

static NSString *PMDiagnosticDescription(uint64_t runtime, NSArray<NSNumber *> *scenes, NSArray<NSNumber *> *extras) {
    if (scenes.count != PM_DIAG_SCENE_COUNT || extras.count != PM_DIAG_EXTRA_COUNT)
        return @"诊断状态不完整；拒绝把缺失字段解释为关闭或未注入。";
    if ((runtime & UINT64_C(255)) != PMDiagnosticV3 || !(runtime & PM_DIAG_INJECTED))
        return @"仅接受完整v3运行响应；拒绝v2混用，不推断未注入或关闭。";
    if (runtime & ~UINT64_C(0x01ffff3fffffffff)) return @"runtime保留位非零：拒绝解析未知格式。";
    uint64_t context = extras[PM_DIAG_EXTRA_CONTEXT].unsignedLongLongValue;
    uint64_t caps = extras[PM_DIAG_EXTRA_CAPABILITIES].unsignedLongLongValue;
    uint64_t meta = extras[PM_DIAG_EXTRA_HISTORY_META].unsignedLongLongValue;
    uint32_t age = 0, sequence = 0;
    unsigned count = 0, start = 0;
    BOOL validHistory = PMDiagnosticHistoryLayout(meta,&count,&start,&sequence);
    NSMutableString *text = [NSMutableString stringWithFormat:
        @"当前缓存快照；设置在前台时，桌面和锁屏暂停属于正常情况。应结合下方实际场景历史，不能用此时eligible否确诊。\n"
         "已注入：%@；启动钩子：%@\n启动回调：%@；运行就绪：%@\n"
         "配置同步：%@；字典读取：%@；空域：%@\n"
         "运行端总开关：%@；读取结果：%llu（尝试%llu）\n"
         "屏幕已知/亮屏：%@/%@；dim/触摸停用/blank：%@/%@/%@\n"
         "屏幕getter/display通知/blank通知可用：%@/%@/%@；getter原始亮屏：%@；display值>1：%@\n"
         "只读授权返回成功：%@（不等于文件可读）\nUID为mobile：%@；音频中断：%@\n",
        PMDiagnosticYes(runtime,8),PMDiagnosticYes(runtime,9),PMDiagnosticYes(runtime,10),PMDiagnosticYes(runtime,11),
        PMDiagnosticYes(runtime,12),PMDiagnosticYes(runtime,13),PMDiagnosticYes(runtime,15),PMDiagnosticYes(runtime,14),
        (unsigned long long)PM_DIAG_PREFS_ERROR(runtime),(unsigned long long)PM_DIAG_ATTEMPT(runtime),
        PMDiagnosticYes(runtime,16),PMDiagnosticYes(runtime,17),PMDiagnosticYes(runtime,18),PMDiagnosticYes(runtime,19),PMDiagnosticYes(runtime,20),
        PMDiagnosticYes(runtime,52),PMDiagnosticYes(runtime,53),PMDiagnosticYes(runtime,54),PMDiagnosticYes(runtime,55),PMDiagnosticYes(runtime,56),
        PMDiagnosticYes(runtime,22),PMDiagnosticYes(runtime,23),PMDiagnosticYes(runtime,21)];
    if (PMDiagnosticSnapshotAge(runtime,extras[PM_DIAG_EXTRA_AGE].unsignedLongLongValue,&age))
        [text appendFormat:@"快照距末次reconcile缓存：%u秒（不是事件年龄）\n",age];
    else [text appendString:@"快照年龄：unknown（未ready、无可确认reconcile、基线零、时钟饱和或倒序）\n"];
    const uint64_t contextMask = UINT64_C(0x00003f3f3f001fff);
    BOOL contextValid = !(context & ~contextMask) && (context & 3) != 3;
    if (!contextValid) [text appendString:@"context格式错误/未知；以下current owner字段不可判定。\n"];
    else {
        NSArray<NSString *> *sources = @[@"none",@"SpringBoard",@"workspace"];
        NSArray<NSString *> *results = @[@"unknown",@"nil",@"explicitSpringBoardHome",@"other/未识别"];
        NSString *lock = !(context & PM_DIAG_BIT(6)) ? @"unknown（getter不可用）" :
            ((context & PM_DIAG_BIT(7)) ? @"锁定或unknown" : @"未锁定");
        [text appendFormat:@"上下文：锁=%@；前台来源=%@ 结果=%@\n前台getter/bundle getter可用=%@/%@；raw Home条件=%@\n"
            "CC getter=%@ presented或unknown=%@ latch=%@ current view可见=%@\n",
            lock,sources[context & 3],results[(context >> 2) & 3],PMDiagnosticYes(context,4),PMDiagnosticYes(context,5),
            PMDiagnosticYes(context,12),PMDiagnosticYes(context,8),PMDiagnosticYes(context,9),PMDiagnosticYes(context,10),PMDiagnosticYes(context,11)];
    }
    [text appendFormat:@"全局hook安装caps（非执行/显示证明）：launch=%@ CCwillPresent=%@ CCdidDismiss=%@ frontChange=%@\n",
        PMDiagnosticYes(caps,48),PMDiagnosticYes(caps,49),PMDiagnosticYes(caps,50),PMDiagnosticYes(caps,51)];
    if (caps & ~UINT64_C(0x000f7f7f7f7f7f7f)) [text appendString:@"caps保留位非零：含未知字段，不推断未注入。\n"];
    for (NSUInteger i = 0; i < PM_DIAG_SCENE_COUNT; ++i) {
        uint64_t state = scenes[i].unsignedLongLongValue;
        unsigned gate = (unsigned)PM_DIAG_SCENE_GATE(state), mount = (unsigned)PM_DIAG_SCENE_MOUNT(state);
        if ((state >> 56) || gate > PMDiagGateControlCover || mount > PMDiagMountWindowSet) {
            [text appendFormat:@"\n%@：scene保留位/gate/mount格式错误；拒绝该场景解码。\n",PMDiagnosticSceneName((unsigned)i)];
            continue;
        }
        [text appendFormat:@"\n%@：开%@ 选%@ fileOK%@\n宿主曾见%@ 聚合host可见%@ eligible%@ mounted%@\n"
            "player%@ playerReady%@ layerReady%@ rate>0%@ failed%@\n"
            "imageDecoded%@ loading%@ audioWinner%@ mountRejected%@ decoderLimited%@ waiting%@ paused%@\n"
            "controllerKnown%@ 生命周期flag(bit20)%@ 聚合Home条件(bit21)%@ lockedOrUnknown%@ controlCover%@\n"
            "gate=%u（%@）；mount=%u（%@）\n文件检查码%llu / errno%llu\n",
            PMDiagnosticSceneName((unsigned)i),PMDiagnosticYes(state,0),PMDiagnosticYes(state,1),PMDiagnosticYes(state,2),
            PMDiagnosticYes(state,3),PMDiagnosticYes(state,4),PMDiagnosticYes(state,5),PMDiagnosticYes(state,6),
            PMDiagnosticYes(state,7),PMDiagnosticYes(state,8),PMDiagnosticYes(state,9),PMDiagnosticYes(state,13),PMDiagnosticYes(state,12),
            PMDiagnosticYes(state,10),PMDiagnosticYes(state,11),PMDiagnosticYes(state,14),PMDiagnosticYes(state,15),PMDiagnosticYes(state,16),
            PMDiagnosticYes(state,17),PMDiagnosticYes(state,18),PMDiagnosticYes(state,19),PMDiagnosticYes(state,20),PMDiagnosticYes(state,21),
            PMDiagnosticYes(state,22),PMDiagnosticYes(state,23),gate,PMDiagnosticGateName(gate),mount,PMDiagnosticMountName(mount),
            (unsigned long long)PM_DIAG_SCENE_ERROR(state),(unsigned long long)PM_DIAG_SCENE_ERRNO(state)];
        if (contextValid) {
            [text appendFormat:@"实际current owner：known%@ visible%@；生命周期%@\n",
                PMDiagnosticYes(context,(unsigned)(32+i)),PMDiagnosticYes(context,(unsigned)(24+i)),
                i < 3 ? @"N/A（卡片无controller）" : PMDiagnosticYes(context,(unsigned)(40+i))];
        }
        unsigned byte = (unsigned)((caps >> (i*8)) & 255);
        if (i < 3 && !byte) [text appendString:@"hook caps=0：N/A（卡片无生命周期controller；不是未注入）\n"];
        else [text appendFormat:@"hook安装caps=0x%02x：class%@ load%@ layout%@ willAppear%@ didAppear%@ willDisappear%@ didDisappear%@（仅安装位）\n",
            byte,PMDiagnosticYes(byte,0),PMDiagnosticYes(byte,1),PMDiagnosticYes(byte,2),PMDiagnosticYes(byte,3),
            PMDiagnosticYes(byte,4),PMDiagnosticYes(byte,5),PMDiagnosticYes(byte,6)];
    }
    [text appendString:@"\n有限实际场景历史（oldest→newest；至多64项，Settings请求不清空；不保证保留全部拒绝）\n"];
    if (!validHistory) [text appendString:@"historymeta格式错误：拒绝解析ring，不推断为空。\n"];
    else {
        [text appendFormat:@"count=%u；metadata fullsequence=%u（32位饱和，仅辅助，不是唯一事件ID）\n",count,sequence];
        if (!count) [text appendString:@"无保留事件；不能据此判断实际场景。\n"];
        for (unsigned n = 0; n < count; ++n) {
            unsigned slot = (start+n) % PM_DIAG_HISTORY_CAPACITY;
            uint64_t word = extras[PM_DIAG_EXTRA_HISTORY_BASE+slot].unsignedLongLongValue;
            unsigned scene = (unsigned)(word & 7), event = (unsigned)((word >> 3) & 31);
            unsigned gate = (unsigned)((word >> 8) & 255), mount = (unsigned)((word >> 16) & 255);
            unsigned seq = (unsigned)((word >> 32) & 65535), seconds = (unsigned)(word >> 48);
            if (!PMDiagnosticEventValid(word)) {
                [text appendFormat:@"#%u slot%u 格式错误/未知：scene%u event%u gate%u mount%u；不作场景结论\n",n+1,slot,scene,event,gate,mount];
                continue;
            }
            NSString *stamp = seconds == 65535 ? @"t≥65535s（饱和，年龄unknown）" : [NSString stringWithFormat:@"t=%us（相对基线，非年龄）",seconds];
            [text appendFormat:@"#%u %@ %@ %@ seq16=%u gate%u:%@ mount%u:%@ owner%@ life%@ visible%@ eligible%@ tried%@ mounted%@ player%@ retired%@\n",
                n+1,PMDiagnosticSceneName(scene),PMDiagnosticEventName(event),stamp,seq,gate,PMDiagnosticGateName(gate),mount,PMDiagnosticMountName(mount),
                PMDiagnosticYes(word,24),PMDiagnosticYes(word,25),PMDiagnosticYes(word,26),PMDiagnosticYes(word,27),
                PMDiagnosticYes(word,28),PMDiagnosticYes(word,29),PMDiagnosticYes(word,30),PMDiagnosticYes(word,31)];
        }
    }
    PMDiagnosticAppendHomeHistory(text,extras);
    [text appendString:@"\n联合上下文说明（适用于所有context）：rawHome是现有前台分类器原结果；nil与explicitSpringBoardHome分别展示，nil=>Home未经过独立验证，不能将rawHome当作真实桌面证明。\n"
        "Home A/B为同一次reconcile末尾的顺序采样（包括gate13等拒绝），不是系统原子快照或每个宿主原子准入。身份只显示布尔/known与class-kind枚举；缺失canonical/current/view时相关比较为unknown，不推断不相等或无宿主。\n"
        "freshReconcile仅表示本次顺序采样；actualFrontEventSincePreviousCapture只表示捕获间观察到实际前台回调，可能缺失、合并、延后或与生命周期重排，不能据此恢复完整系统事件时序。\n"
        "B的高16位仅校验与A的seq16配对；回绕/饱和后不是唯一身份。新旧ring均只按各自物理槽metadata顺序展示，不以seq16/fullsequence/时间排序或跨ring强行拼接。\n"];
    [text appendString:@"\n生命周期行的gate/mount/eligible/player来自上一份reconcile缓存；owner/life/visible是事件时采样。随后reconcile或Safety行才是新计算，不是同一owner的原子准入记录。\n"
        "场景位是多个宿主的聚合OR，可能同时mounted与mountRejected；不能把理由归给每个宿主。启动时保留typed已加载owner的几何可见性接管例外。\n"
        "seq16会回绕；历史顺序只依ring元数据，不以序号或时间排序。时间65535饱和后不能算精确年龄。\n"
        "mount0=未尝试，mount1=结构验证而非像素证明。layerReady不等于屏幕已出帧；出帧也不证明未被其他层遮挡。"
        "目标层序为系统壁纸<插件视频<图标/时间/通知/CC按钮且不挡触控；本诊断不证明已达到或已修复。"
        "仅导出缓存与有限历史，不触发reconcile、宿主发现、媒体读取或播放；不包含路径、文件名、bundleID、地址或私媒体。"];
    return text;
}

// Explicit one-shot request. No persistent polling, file writes or preference mutation.
@interface PMDiagnosticRequest : NSObject {
    int _tokens[PM_DIAG_TOKEN_COUNT];
    uint64_t _nonce;
    BOOL _completed;
}
@property(nonatomic,copy) void (^completion)(NSString *);
- (void)startWithCompletion:(void (^)(NSString *))completion;
- (void)cancel;
@end
@implementation PMDiagnosticRequest
- (instancetype)init {
    if ((self = [super init])) for (NSUInteger i = 0; i < PM_DIAG_TOKEN_COUNT; ++i) _tokens[i] = NOTIFY_TOKEN_INVALID;
    return self;
}
- (void)cancel {
    _completed = YES;
    PMDiagnosticCancelTokens(_tokens);
    self.completion = nil;
}
- (void)dealloc { [self cancel]; }
- (void)finishMessage:(NSString *)message {
    if (_completed) return;
    void (^completion)(NSString *) = self.completion;
    [self cancel];
    if (completion) completion(message);
}
- (void)readResponse {
    if (_completed) return;
    PMDiagnosticSnapshot snapshot = {0};
    int result = PMDiagnosticReadSnapshot(_tokens,_nonce,&snapshot);
    if (result == PMDiagnosticPending) return;
    if (result == PMDiagnosticRuntimeReadFailed) {
        [self finishMessage:@"运行时已响应，但无法读取完整诊断状态；未把失败当成关闭。"]; return;
    }
    if (result == PMDiagnosticSceneReadFailed) {
        [self finishMessage:@"运行时已响应，但场景诊断状态不完整；请稍后手动重试。"]; return;
    }
    if (result == PMDiagnosticExtraReadFailed) {
        [self finishMessage:@"v3扩展诊断状态不完整；197项均为必需，拒绝降级或把缺失解释为关闭。请手动重试。"]; return;
    }
    if (result != PMDiagnosticComplete) {
        [self finishMessage:@"收到不兼容或不完整的运行诊断响应，不能据此判断背景运行状态。"]; return;
    }
    NSMutableArray<NSNumber *> *scenes = [NSMutableArray array];
    NSMutableArray<NSNumber *> *extras = [NSMutableArray array];
    for (NSUInteger i = 0; i < PM_DIAG_SCENE_COUNT; ++i) {
        uint64_t state = snapshot.scenes[i]; [scenes addObject:@(state)];
    }
    for (NSUInteger i = 0; i < PM_DIAG_EXTRA_COUNT; ++i) [extras addObject:@(snapshot.extras[i])];
    [self finishMessage:PMDiagnosticDescription(snapshot.runtime,scenes,extras)];
}
- (void)startWithCompletion:(void (^)(NSString *))completion {
    NSCAssert(NSThread.isMainThread,@"Runtime diagnostics must be requested on main");
    if (_completed || self.completion) return;
    self.completion = completion;
    BOOL registered = PMDiagnosticRegisterChecks(_tokens);
    __weak PMDiagnosticRequest *weakSelf = self;
    if (registered) registered = notify_register_dispatch(PM_DIAG_RESPONSE,&_tokens[8],dispatch_get_main_queue(),^(__unused int token) {
        [weakSelf readResponse];
    }) == NOTIFY_STATUS_OK;
    if (!registered) { [self finishMessage:@"无法建立完整v3运行诊断通知通道（含必需扩展）；拒绝降级，未修改任何素材或设置。"]; return; }
    arc4random_buf(&_nonce,sizeof(_nonce)); if (!_nonce) _nonce = 1;
    if (notify_set_state(_tokens[0],_nonce) != NOTIFY_STATUS_OK || notify_post(PM_DIAG_REQUEST) != NOTIFY_STATUS_OK) {
        [self finishMessage:@"运行诊断请求发送失败，无法判断注入或背景状态。"]; return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1500 * NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        PMDiagnosticRequest *request = weakSelf;
        [request finishMessage:@"1.5秒内未收到本次运行时响应。可能是未注入、未启动、进程忙或通知通道受限，不能仅凭超时确定原因。请确认安装的是同版普通无根/RootHide包并已按安装提示注销；不要清空偏好或重新导入。"];
    });
}
@end

// Private, per-library service: no player, preference/media write, or directory scan.
static const NSUInteger PMThumbnailConcurrency = 2;
static const NSUInteger PMThumbnailPendingLimit = 24;
static const NSUInteger PMThumbnailPixelLimit = 320;
static const NSUInteger PMThumbnailCacheBytes = 8 * 1024 * 1024;

static NSString *PMThumbnailFingerprint(NSString *path) {
    // Reuse the UUID/direct-child/extension and real-ancestor safety gate,
    // including only the exact system /var alias. Never weaken it for images.
    if (![PMStore readable:path]) return nil;
    struct stat st;
    if (lstat(path.fileSystemRepresentation,&st) != 0 || !S_ISREG(st.st_mode) ||
        S_ISLNK(st.st_mode) || st.st_size <= 0) return nil;
    return [NSString stringWithFormat:@"%@|%llu|%llu|%lld|%lld.%ld|%lld.%ld",path,
        (unsigned long long)st.st_dev,(unsigned long long)st.st_ino,(long long)st.st_size,
        (long long)st.st_mtimespec.tv_sec,st.st_mtimespec.tv_nsec,
        (long long)st.st_ctimespec.tv_sec,st.st_ctimespec.tv_nsec];
}

@interface PMThumbnailRequest : NSObject
@property(atomic) BOOL cancelled;
@property(atomic,strong) AVURLAsset *asset;
@property(atomic,strong) AVAssetImageGenerator *generator;
@property(nonatomic,copy) NSString *path;
@property(nonatomic,copy) void (^completion)(UIImage *, BOOL);
@property(nonatomic,strong) dispatch_source_t watchdog;
- (void)cancel;
@end
@implementation PMThumbnailRequest
- (void)cancel {
    self.cancelled = YES;
    [self.asset cancelLoading]; [self.generator cancelAllCGImageGeneration];
    self.completion = nil;
    if (self.watchdog) { dispatch_source_cancel(self.watchdog); self.watchdog = nil; }
}
@end

@interface PMThumbnailService : NSObject
@property(nonatomic,strong) NSMutableArray<PMThumbnailRequest *> *pending;
@property(nonatomic,strong) NSMutableSet<PMThumbnailRequest *> *active;
@property(nonatomic,strong) NSCache<NSString *,id> *cache;
@property(nonatomic,strong) NSMutableArray<NSString *> *cacheKeys;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *cacheCosts;
@property(nonatomic) NSUInteger cacheBytes;
@property(nonatomic,strong) dispatch_queue_t worker;
- (PMThumbnailRequest *)requestPath:(NSString *)path completion:(void (^)(UIImage *, BOOL))completion;
- (void)cancelRequest:(PMThumbnailRequest *)request;
- (void)cancelAll;
@end

@implementation PMThumbnailService
- (instancetype)init {
    if ((self = [super init])) {
        _pending = [NSMutableArray array]; _active = [NSMutableSet set];
        _cache = [[NSCache alloc] init]; _cache.countLimit = 48; _cache.totalCostLimit = PMThumbnailCacheBytes;
        _cacheKeys = [NSMutableArray array]; _cacheCosts = [NSMutableDictionary dictionary];
        _worker = dispatch_queue_create("com.penggg.motionwallpaper.thumbnails",DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}
- (PMThumbnailRequest *)requestPath:(NSString *)path completion:(void (^)(UIImage *, BOOL))completion {
    NSCAssert(NSThread.isMainThread,@"Thumbnail scheduling must run on main");
    if (!path.length || self.pending.count >= PMThumbnailPendingLimit) return nil;
    PMThumbnailRequest *request = [[PMThumbnailRequest alloc] init];
    request.path = path; request.completion = completion;
    [self.pending addObject:request]; [self pump];
    return request;
}
- (void)cancelRequest:(PMThumbnailRequest *)request {
    if (!request) return;
    [request cancel]; [self.pending removeObjectIdenticalTo:request];
    // Hold active slots until actual worker/cancellation callbacks. Rapid
    // scrolling must not create unlimited still-draining generators.
}
- (void)cancelAll {
    NSCAssert(NSThread.isMainThread,@"Thumbnail cancellation must run on main");
    for (PMThumbnailRequest *request in self.pending) [request cancel];
    [self.pending removeAllObjects];
    for (PMThumbnailRequest *request in self.active) [request cancel];
    [self.cache removeAllObjects];
    [self.cacheKeys removeAllObjects]; [self.cacheCosts removeAllObjects]; self.cacheBytes = 0;
}
- (void)cacheImage:(UIImage *)image key:(NSString *)key {
    NSUInteger cost = image ? CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage) : 1;
    if (cost > PMThumbnailCacheBytes) return;
    self.cacheBytes -= [self.cacheCosts[key] unsignedIntegerValue];
    [self.cacheKeys removeObject:key]; [self.cacheCosts removeObjectForKey:key];
    // NSCache limits alone are advisory. This FIFO ledger enforces hard bounds,
    // including negative-cache entries, even if NSCache chooses not to evict.
    while (self.cacheKeys.count && (self.cacheKeys.count >= 48 || self.cacheBytes + cost > PMThumbnailCacheBytes)) {
        NSString *oldest = self.cacheKeys.firstObject;
        self.cacheBytes -= [self.cacheCosts[oldest] unsignedIntegerValue];
        [self.cache removeObjectForKey:oldest]; [self.cacheCosts removeObjectForKey:oldest];
        [self.cacheKeys removeObjectAtIndex:0];
    }
    [self.cacheKeys addObject:key]; self.cacheCosts[key] = @(cost); self.cacheBytes += cost;
    [self.cache setObject:image ?: NSNull.null forKey:key cost:cost];
}
- (void)finish:(PMThumbnailRequest *)request image:(UIImage *)image readable:(BOOL)readable cacheKey:(NSString *)key {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self.active containsObject:request]) return;
        if (request.watchdog) { dispatch_source_cancel(request.watchdog); request.watchdog = nil; }
        [self.active removeObject:request];
        request.asset = nil; request.generator = nil;
        if (!request.cancelled) {
            // Cache failures too, but never a changed/deleted file. A new
            // fingerprint cannot hit an old success or failure.
            if (key) [self cacheImage:image key:key];
            void (^completion)(UIImage *, BOOL) = request.completion;
            request.completion = nil;
            if (completion) completion(image,readable);
        }
        [self pump];
    });
}
- (void)pump {
    while (self.active.count < PMThumbnailConcurrency && self.pending.count) {
        PMThumbnailRequest *request = self.pending.firstObject;
        [self.pending removeObjectAtIndex:0];
        if (request.cancelled) continue;
        [self.active addObject:request];
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
        request.watchdog = timer;
        dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,12 * NSEC_PER_SEC),DISPATCH_TIME_FOREVER,NSEC_PER_SEC / 4);
        __weak PMThumbnailRequest *weakRequest = request;
        dispatch_source_set_event_handler(timer, ^{
            PMThumbnailRequest *timedOut = weakRequest;
            void (^completion)(UIImage *, BOOL) = timedOut.completion;
            [timedOut cancel];
            if (completion) completion(nil,YES);
            // Cancellation is not completion: keep this slot until AVFoundation
            // acknowledges it, even if a corrupt asset never responds.
        });
        dispatch_resume(timer);
        dispatch_async(self.worker, ^{ @autoreleasepool { [self start:request]; } });
    }
}
- (void)start:(PMThumbnailRequest *)request {
    if (request.cancelled) { [self finish:request image:nil readable:NO cacheKey:nil]; return; }
    NSString *key = PMThumbnailFingerprint(request.path);
    if (!key) { [self finish:request image:nil readable:NO cacheKey:nil]; return; }
    id cached = [self.cache objectForKey:key];
    if (cached) { [self finish:request image:cached == NSNull.null ? nil : cached readable:YES cacheKey:nil]; return; }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:request.path]
        options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@NO}];
    request.asset = asset;
    if (request.cancelled) { [asset cancelLoading]; [self finish:request image:nil readable:NO cacheKey:nil]; return; }
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        dispatch_async(self.worker, ^{ @autoreleasepool {
            if (request.cancelled || error || !tracks.count) {
                BOOL unchanged = [PMThumbnailFingerprint(request.path) isEqual:key];
                [self finish:request image:nil readable:unchanged cacheKey:unchanged ? key : nil]; return;
            }
            // duration may perform I/O, hence it is read ONLY on the worker.
            // Stay inside even a sub-second clip; unknown duration uses zero.
            double duration = CMTimeGetSeconds(asset.duration);
            double seconds = isfinite(duration) && duration > 0 ? fmin(1.0,duration * 0.1) : 0;
            AVAssetImageGenerator *generator = [[AVAssetImageGenerator alloc] initWithAsset:asset];
            generator.appliesPreferredTrackTransform = YES;
            generator.maximumSize = CGSizeMake(PMThumbnailPixelLimit,PMThumbnailPixelLimit);
            generator.requestedTimeToleranceBefore = CMTimeMakeWithSeconds(0.5,600);
            generator.requestedTimeToleranceAfter = CMTimeMakeWithSeconds(0.5,600);
            request.generator = generator;
            if (request.cancelled) {
                [generator cancelAllCGImageGeneration]; [self finish:request image:nil readable:NO cacheKey:nil]; return;
            }
            [generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:CMTimeMakeWithSeconds(seconds,600)]]
                completionHandler:^(__unused CMTime requested, CGImageRef image, __unused CMTime actual,
                                    AVAssetImageGeneratorResult result, __unused NSError *imageError) {
                // The callback's CGImage is borrowed; retain across dispatch,
                // then release exactly once. UIKit views are touched only on main.
                CGImageRef retained = image ? CGImageRetain(image) : NULL;
                dispatch_async(self.worker, ^{ @autoreleasepool {
                    UIImage *thumbnail = nil;
                    if (!request.cancelled && result == AVAssetImageGeneratorSucceeded && retained &&
                        CGImageGetWidth(retained) <= PMThumbnailPixelLimit && CGImageGetHeight(retained) <= PMThumbnailPixelLimit)
                        thumbnail = [UIImage imageWithCGImage:retained scale:1 orientation:UIImageOrientationUp];
                    if (retained) CGImageRelease(retained);
                    BOOL unchanged = [PMThumbnailFingerprint(request.path) isEqual:key];
                    [self finish:request image:unchanged ? thumbnail : nil readable:unchanged cacheKey:unchanged ? key : nil];
                } });
            }];
            // Close the check/submit race with page-close cancellation.
            if (request.cancelled) [generator cancelAllCGImageGeneration];
        } });
    }];
    if (request.cancelled) [asset cancelLoading];
}
@end

@interface PMVideoCell : UITableViewCell
@property(nonatomic,strong) UIImageView *thumbnailView;
@property(nonatomic,strong) UILabel *nameLabel;
@property(nonatomic,strong) UILabel *statusLabel;
@property(nonatomic,copy) NSString *representedPath;
@property(nonatomic,strong) NSUUID *binding;
@property(nonatomic,strong) PMThumbnailRequest *thumbnailRequest;
@property(nonatomic,weak) PMThumbnailService *thumbnailService;
- (void)cancelThumbnail;
- (void)showThumbnail:(UIImage *)image readable:(BOOL)readable;
@end
@implementation PMVideoCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        _thumbnailView = [[UIImageView alloc] init]; _thumbnailView.clipsToBounds = YES;
        _thumbnailView.layer.cornerRadius = 8; _thumbnailView.backgroundColor = UIColor.tertiarySystemFillColor;
        _thumbnailView.tintColor = UIColor.secondaryLabelColor;
        _thumbnailView.isAccessibilityElement = NO;
        _nameLabel = [[UILabel alloc] init]; _statusLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _nameLabel.numberOfLines = 2; _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _statusLabel.numberOfLines = 0; _statusLabel.textColor = UIColor.secondaryLabelColor;
        _nameLabel.adjustsFontForContentSizeCategory = YES; _statusLabel.adjustsFontForContentSizeCategory = YES;
        UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[_nameLabel,_statusLabel]];
        labels.axis = UILayoutConstraintAxisVertical; labels.spacing = 4;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_thumbnailView,labels]];
        row.alignment = UIStackViewAlignmentCenter; row.spacing = 12; row.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:row];
        UILayoutGuide *guide = self.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [_thumbnailView.widthAnchor constraintEqualToConstant:88],[_thumbnailView.heightAnchor constraintEqualToConstant:66],
            [row.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],[row.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
            [row.topAnchor constraintEqualToAnchor:guide.topAnchor constant:4],[row.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-4]]];
        [self showThumbnail:nil readable:YES];
    }
    return self;
}
- (void)cancelThumbnail {
    [self.thumbnailService cancelRequest:self.thumbnailRequest];
    self.thumbnailRequest = nil; self.binding = nil;
}
- (void)prepareForReuse {
    [super prepareForReuse]; [self cancelThumbnail];
    self.representedPath = nil; self.nameLabel.text = nil; self.accessoryType = UITableViewCellAccessoryNone;
    [self showThumbnail:nil readable:YES];
}
- (void)showThumbnail:(UIImage *)image readable:(BOOL)readable {
    self.thumbnailView.image = image ?: [UIImage systemImageNamed:readable ? @"video" : @"exclamationmark.triangle"];
    self.thumbnailView.contentMode = image ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
    self.statusLabel.text = !readable ? @"文件丢失或不可读 · 可删除后重新导入" :
        (image ? @"选择 · 预览 · 删除" : @"缩略图暂不可用 · 仍可选择、预览或删除");
}
@end

static void PMAlert(UIViewController *controller, NSString *message) {
    NSCAssert(NSThread.isMainThread, @"UI must run on the main thread");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"鹏的动态壁纸" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [controller presentViewController:alert animated:YES completion:nil];
}
static float PMVolume(NSDictionary *values, NSString *scene) {
    id v = values[PMKey(scene,@"Volume")];
    float f = [v isKindOfClass:NSNumber.class] ? [v floatValue] : 0.5f;
    return isfinite(f) ? fmaxf(0,fminf(1,f)) : 0.5f;
}
static void PMAnchorSheet(UIAlertController *sheet, UITableView *table, NSIndexPath *index) {
    sheet.popoverPresentationController.sourceView = table;
    sheet.popoverPresentationController.sourceRect = [table rectForRowAtIndexPath:index];
}

static NSError *PMUIError(NSString *message) {
    return [NSError errorWithDomain:@"com.penggg.motionwallpaper.preferences" code:3
                          userInfo:@{NSLocalizedDescriptionKey:message}];
}
static BOOL PMCanPresentFeedback(UIViewController *controller) {
    if (!controller.isViewLoaded || !controller.view.window || controller.presentedViewController ||
        controller.isBeingDismissed || controller.isBeingPresented || controller.transitionCoordinator) return NO;
    UIViewController *host = controller;
    while (host.parentViewController && ![host.parentViewController isKindOfClass:UINavigationController.class])
        host = host.parentViewController;
    UINavigationController *navigation = host.navigationController;
    if (navigation && (navigation.topViewController != host || navigation.presentedViewController || navigation.transitionCoordinator)) return NO;
    return !host.presentedViewController && !host.isBeingDismissed && !host.isBeingPresented && !host.transitionCoordinator;
}
@class PMSettingsTable;
@interface PMImportResults : NSObject
@property(nonatomic,strong) NSMutableArray<NSString *> *messages;
@property(nonatomic,weak) PMSettingsTable *settingsHost;
@end
@implementation PMImportResults
- (instancetype)init { if ((self = [super init])) _messages = [NSMutableArray array]; return self; }
@end
static BOOL PMPresentImportResults(PMImportResults *results, UIViewController *controller) {
    if (!results.messages.count || !PMCanPresentFeedback(controller)) return NO;
    NSString *message = [results.messages componentsJoinedByString:@"\n\n"];
    [results.messages removeAllObjects];
    PMAlert(controller,message);
    return YES;
}

@interface PMPreviewController : AVPlayerViewController
@property(nonatomic,strong) AVPlayerItem *watchedItem;
@end
@implementation PMPreviewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.watchedItem = self.player.currentItem;
    [self.watchedItem addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
}
- (void)done { [self.player pause]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.watchedItem.status == AVPlayerItemStatusFailed) PMAlert(self,@"视频无法预览，格式可能不支持或文件已损坏。");
    else [self.player play];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.player pause]; }
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)change; (void)context;
    if (object == self.watchedItem && [keyPath isEqual:@"status"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.watchedItem.status == AVPlayerItemStatusFailed && self.view.window && !self.presentedViewController)
                PMAlert(self,@"视频无法预览，格式可能不支持或文件已损坏。");
        });
    } else [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
- (void)dealloc { [_watchedItem removeObserver:self forKeyPath:@"status"]; }
@end

@interface PMLibraryController : UITableViewController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic,copy) NSString *scene;
@property(nonatomic,copy) NSArray<NSDictionary *> *entries;
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic) BOOL busy;
@property(nonatomic,strong) NSError *readError;
@property(nonatomic) BOOL readErrorNeedsAlert;
@property(nonatomic,strong) PMImportResults *importResults;
@property(nonatomic,weak) UINavigationController *presentationNavigation;
@property(nonatomic,strong) PMThumbnailService *thumbnails;
@property(nonatomic) NSUInteger thumbnailEpoch;
@property(nonatomic) BOOL thumbnailsVisible;
- (instancetype)initWithScene:(NSString *)scene;
- (void)presentPendingFeedback;
@end

@interface PMSettingsTable : UITableViewController
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic,strong) NSError *readError;
@property(nonatomic) BOOL readErrorNeedsAlert;
@property(nonatomic,strong) PMImportResults *importResults;
@property(nonatomic,strong) PMDiagnosticRequest *diagnosticRequest;
- (void)reloadValues;
- (void)presentPendingFeedback;
@end
@implementation PMPrefsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"鹏的动态壁纸";
    PMSettingsTable *table = [[PMSettingsTable alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [self addChildViewController:table];
    table.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:table.view];
    [NSLayoutConstraint activateConstraints:@[
        [table.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [table.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [table.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]]];
    [table didMoveToParentViewController:self];
}
@end
@implementation PMSettingsTable
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.importResults = [[PMImportResults alloc] init];
    self.importResults.settingsHost = self;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadValues];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.diagnosticRequest cancel]; self.diagnosticRequest = nil;
}
- (void)reloadValues {
    NSError *error = nil;
    NSDictionary *stored = [PMStore read:&error];
    if (stored) self.values = stored;
    else if (!self.values) self.values = PMDefaults();
    self.readError = stored ? nil : (error ?: PMUIError(@"设置无法读取，请重新打开此页重试。"));
    self.readErrorNeedsAlert = self.readError != nil;
    [self.tableView reloadData];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator ?: self.navigationController.transitionCoordinator;
    if (transition) [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
        [self presentPendingFeedback];
    }];
    [self presentPendingFeedback];
}
- (void)presentPendingFeedback {
    if (PMPresentImportResults(self.importResults,self)) return;
    if (self.readErrorNeedsAlert && PMCanPresentFeedback(self)) {
        self.readErrorNeedsAlert = NO;
        PMAlert(self,self.readError.localizedDescription);
    }
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 7; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { (void)tableView; return section == 0 ? 2 : 4; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView; return section == 0 ? @"总开关" : PMSceneTitle(PMScenes()[section-1]);
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0 && self.readError) return @"设置暂时无法读取：保留上次显示，不代表已关闭。请返回后重新打开此页重试；未确认前暂停修改。";
    if (section == 0) return @"默认全部关闭且静音。关闭总开关立即停止播放，保留各场景配置。配置会自动保存，不需要重启设置。";
    if (section == 1) return @"消息、选项及清除背景是否呈现，取决于系统通知界面及运行时适配；开启设置不代表所有系统版本均支持。";
    if (section == 6) {
        NSBundle *bundle = [NSBundle bundleForClass:PMPrefsController.class];
        NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"—";
        NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"—";
        return [NSString stringWithFormat:@"鹏gg · %@ build%@ · 诊断实验版（非修复声明）\n独立插件，不读取或迁移其他插件的设置。仅选择所需视频即可，无需授予完整相册权限。播放声音可能影响其他音频。",version,build];
    }
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSString *scene = index.section ? PMScenes()[index.section-1] : nil;
    if (!index.section && index.row == 1) {
        cell.textLabel.text = @"运行诊断";
        cell.detailTextLabel.text = self.diagnosticRequest ? @"正在请求…" : @"只读检查";
        cell.textLabel.textColor = self.view.tintColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.userInteractionEnabled = self.diagnosticRequest == nil;
    } else if (!index.section || index.row == 0 || index.row == 2) {
        NSString *key = !index.section ? @"Enabled" : PMKey(scene,index.row == 0 ? @"Enabled" : @"SoundEnabled");
        cell.textLabel.text = !index.section ? @"启用全局开关" : (index.row == 0 ? @"启用此背景" : @"播放声音");
        UISwitch *toggle = [[UISwitch alloc] init]; toggle.on = [self.values[key] boolValue];
        toggle.enabled = self.readError == nil;
        toggle.accessibilityIdentifier = key; toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    } else if (index.row == 1) {
        cell.textLabel.text = @"视频素材库";
        NSString *active = self.values[PMKey(scene,@"VideoPath")]; NSString *name = @"未选择";
        for (NSDictionary *entry in [PMStore library:self.values scene:scene])
            if ([entry[@"path"] isEqual:active]) name = entry[@"name"];
        if (active.length && ![PMStore readable:active]) name = @"视频丢失 / 不可读";
        cell.detailTextLabel.text = name; cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        UILabel *label = [[UILabel alloc] init];
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; label.adjustsFontForContentSizeCategory = YES;
        label.text = [NSString stringWithFormat:@"音量  %.0f%%",PMVolume(self.values,scene)*100];
        label.tag = 101;
        UISlider *slider = [[UISlider alloc] init]; slider.minimumValue = 0; slider.maximumValue = 1;
        slider.enabled = self.readError == nil;
        slider.value = PMVolume(self.values,scene); slider.accessibilityIdentifier = PMKey(scene,@"Volume");
        slider.accessibilityLabel = [PMSceneTitle(scene) stringByAppendingString:@"音量"];
        slider.accessibilityValue = label.text;
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderFinished:) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[label,slider]];
        stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 4; stack.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:stack];
        UILayoutGuide *guide = cell.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:4],
            [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-4],
            [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],
            [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
            [slider.heightAnchor constraintGreaterThanOrEqualToConstant:32]]];
    }
    return cell;
}
- (void)runDiagnostics {
    if (self.diagnosticRequest || !PMCanPresentFeedback(self)) return;
    PMDiagnosticRequest *request = [[PMDiagnosticRequest alloc] init];
    self.diagnosticRequest = request; [self.tableView reloadData];
    __weak PMSettingsTable *weakSelf = self;
    [request startWithCompletion:^(NSString *message) {
        PMSettingsTable *host = weakSelf;
        if (!host) return;
        host.diagnosticRequest = nil; [host.tableView reloadData];
        if (!PMCanPresentFeedback(host)) return;
        NSBundle *bundle = [NSBundle bundleForClass:PMPrefsController.class];
        NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"—";
        NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"—";
        NSString *report = [NSString stringWithFormat:@"鹏的动态壁纸 %@ build%@\n%@",version,build,message];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"运行诊断" message:report preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"复制诊断" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            UIPasteboard.generalPasteboard.string = report;
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
        [host presentViewController:alert animated:YES completion:nil];
    }];
}
- (BOOL)save:(NSString *)key value:(id)value {
    if (self.readError) { [self.tableView reloadData]; return NO; }
    NSError *error = nil; BOOL ok = [PMStore write:@{key:value} error:&error];
    NSError *readError = nil; NSDictionary *stored = ok ? [PMStore read:&readError] : nil;
    if (ok && stored) {
        self.values = stored; self.readError = nil; self.readErrorNeedsAlert = NO;
    } else {
        self.readError = error ?: readError ?: PMUIError(ok ? @"设置已保存，但回读失败；请重新打开设置确认。" : @"设置保存失败，请重新打开此页确认。" );
        self.readErrorNeedsAlert = YES;
        [self.tableView reloadData];
        [self presentPendingFeedback];
    }
    return ok && stored != nil;
}
- (void)toggleChanged:(UISwitch *)toggle { [self save:toggle.accessibilityIdentifier value:@(toggle.on)]; }
- (void)sliderChanged:(UISlider *)slider {
    UILabel *label = [slider.superview viewWithTag:101];
    label.text = [NSString stringWithFormat:@"音量  %.0f%%",slider.value*100]; slider.accessibilityValue = label.text;
    // VoiceOver changes do not necessarily deliver touch-up events.
    if (!slider.tracking) [self sliderFinished:slider];
}
- (void)sliderFinished:(UISlider *)slider { [self save:slider.accessibilityIdentifier value:@(slider.value)]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (!index.section && index.row == 1) { [self runDiagnostics]; return; }
    if (index.section && index.row == 1) {
        PMLibraryController *library = [[PMLibraryController alloc] initWithScene:PMScenes()[index.section-1]];
        library.importResults = self.importResults;
        library.values = self.values;
        library.entries = [PMStore library:self.values scene:library.scene];
        [self.navigationController pushViewController:library animated:YES];
    }
}
@end

@implementation PMLibraryController
- (instancetype)initWithScene:(NSString *)scene {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { _scene = [scene copy]; _entries = @[]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = [PMSceneTitle(self.scene) stringByAppendingString:@"素材库"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(clearLibrary)];
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 90;
    [self.tableView registerClass:PMVideoCell.class forCellReuseIdentifier:@"PMVideoThumbnail"];
    self.thumbnails = [[PMThumbnailService alloc] init];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; self.thumbnailsVisible = YES;
    self.presentationNavigation = self.navigationController; [self reloadLibrary];
}
- (void)invalidateThumbnails {
    self.thumbnailEpoch++;
    [self.thumbnails cancelAll];
    for (UITableViewCell *cell in self.tableView.visibleCells) if ([cell isKindOfClass:PMVideoCell.class]) {
        PMVideoCell *video = (PMVideoCell *)cell;
        [video cancelThumbnail]; [video showThumbnail:nil readable:YES];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated]; self.thumbnailsVisible = NO; [self invalidateThumbnails];
}
- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Drop decoded images and pending work, without immediately decoding again.
    [self invalidateThumbnails];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator ?: self.navigationController.transitionCoordinator;
    if (transition) [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
        [self presentPendingFeedback];
    }];
    [self presentPendingFeedback];
}
- (void)presentPendingFeedback {
    if (PMPresentImportResults(self.importResults,self)) return;
    if (self.readErrorNeedsAlert && PMCanPresentFeedback(self)) {
        self.readErrorNeedsAlert = NO;
        PMAlert(self,self.readError.localizedDescription);
    }
}
- (void)reloadLibrary {
    [self invalidateThumbnails];
    NSError *error = nil; NSDictionary *stored = [PMStore read:&error];
    if (stored) {
        self.values = stored;
        self.entries = [PMStore library:stored scene:self.scene];
    }
    self.readError = stored ? nil : (error ?: PMUIError(@"素材库设置无法读取，请返回后重新打开此页重试。"));
    self.readErrorNeedsAlert = self.readError != nil;
    self.navigationItem.rightBarButtonItem.enabled = !self.busy && !self.readError && self.entries.count > 0;
    [self.tableView reloadData];
}
- (void)setImportBusy:(BOOL)busy {
    self.busy = busy;
    self.navigationItem.prompt = busy ? @"正在复制并验证视频，请稍候…" : nil;
    self.navigationItem.rightBarButtonItem.enabled = !busy && !self.readError && self.entries.count > 0;
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; return section == 0 ? 2 : (section == 1 ? MAX((NSInteger)self.entries.count,1) : 1);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView; return @[@"导入视频",@"已导入的视频",@"当前选择"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0 && self.readError) return @"素材库暂时无法读取或保存：保留上次显示，并暂停导入、选择和删除。请返回后重新打开此页确认。";
    if (section == 0) return @"从相册或文件导入最大 1 GB 的视频；会复制到本插件专用目录。导入成功自动选中，不会自动打开任何开关。iCloud 文件可能需要先下载。";
    if (section == 1) return @"轻点视频可选择、预览或删除，也可左滑删除。删除只移除此场景的引用；其他场景仍在使用的视频不会从磁盘删除。预览遵循此场景的声音开关和音量。缩略图仅表示设置内可解码，不代表系统背景进程可读或场景已生效。";
    return @"取消选择保留素材库和场景开关。清空素材库需点右上角垃圾桶并确认。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    if (index.section == 1 && self.entries.count && index.row < (NSInteger)self.entries.count) {
        NSDictionary *entry = self.entries[index.row];
        PMVideoCell *video = [tableView dequeueReusableCellWithIdentifier:@"PMVideoThumbnail" forIndexPath:index];
        [video cancelThumbnail]; video.thumbnailService = self.thumbnails;
        video.representedPath = entry[@"path"]; video.nameLabel.text = entry[@"name"];
        [video showThumbnail:nil readable:[PMStore readable:entry[@"path"]]];
        video.accessoryType = [entry[@"path"] isEqual:self.values[PMKey(self.scene,@"VideoPath")]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        video.userInteractionEnabled = !self.busy && !self.readError;
        return video;
    }
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (index.section == 0) {
        cell.textLabel.text = index.row == 0 ? @"从相册导入视频" : @"从文件导入视频";
        cell.imageView.image = [UIImage systemImageNamed:index.row == 0 ? @"photo.on.rectangle" : @"folder"];
        cell.textLabel.textColor = (self.busy || self.readError) ? UIColor.secondaryLabelColor : self.view.tintColor;
    } else if (index.section == 1) {
        cell.textLabel.text = @"暂无视频"; cell.detailTextLabel.text = @"请先从相册或文件导入。";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"取消选择当前视频";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    cell.userInteractionEnabled = !self.busy && !self.readError;
    return cell;
}
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    if (!self.thumbnailsVisible || ![cell isKindOfClass:PMVideoCell.class] || index.section != 1 ||
        index.row >= (NSInteger)self.entries.count) return;
    PMVideoCell *video = (PMVideoCell *)cell;
    NSString *path = self.entries[index.row][@"path"];
    if (![video.representedPath isEqual:path]) return;
    [video cancelThumbnail];
    NSUUID *binding = NSUUID.UUID; video.binding = binding;
    NSUInteger epoch = self.thumbnailEpoch;
    __weak PMVideoCell *weakVideo = video;
    __weak PMLibraryController *weakSelf = self;
    video.thumbnailRequest = [self.thumbnails requestPath:path completion:^(UIImage *image, BOOL readable) {
        PMLibraryController *host = weakSelf; PMVideoCell *target = weakVideo;
        // Path alone is insufficient after A -> B -> A reuse. Binding + epoch
        // reject reordered callbacks, deleted entries and previous page visits.
        if (!host || !target || !host.thumbnailsVisible || host.thumbnailEpoch != epoch ||
            target.binding != binding || ![target.representedPath isEqual:path]) return;
        [target showThumbnail:image readable:readable];
    }];
    if (video.thumbnailRequest) video.statusLabel.text = @"正在生成缩略图 · 选择 / 预览 / 删除";
}
- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)index {
    (void)index;
    if ([cell isKindOfClass:PMVideoCell.class] && ![tableView.visibleCells containsObject:cell])
        [(PMVideoCell *)cell cancelThumbnail];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES]; if (self.busy || self.readError) return;
    if (index.section == 0) { if (index.row == 0) [self choosePhotos]; else [self chooseFiles]; return; }
    if (index.section == 2) {
        NSError *error = nil;
        if (![PMStore write:@{PMKey(self.scene,@"VideoPath"):@""} error:&error]) PMAlert(self,error.localizedDescription);
        [self reloadLibrary]; return;
    }
    if (!self.entries.count) return;
    NSDictionary *entry = self.entries[index.row];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry[@"name"] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"使用此视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (![PMStore select:entry[@"path"] scene:self.scene error:&error]) PMAlert(self,error.localizedDescription);
        [self reloadLibrary];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"预览视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [self preview:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"删除视频" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [self confirmRemove:[NSSet setWithObject:entry[@"path"]] all:NO];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    PMAnchorSheet(sheet,tableView,index); [self presentViewController:sheet animated:YES completion:nil];
}
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView; return !self.busy && !self.readError && index.section == 1 && self.entries.count > 0;
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)index {
    (void)tableView;
    if (self.busy || self.readError) return;
    if (style == UITableViewCellEditingStyleDelete && index.row < (NSInteger)self.entries.count)
        [self confirmRemove:[NSSet setWithObject:self.entries[index.row][@"path"]] all:NO];
}
- (void)clearLibrary {
    if (self.busy || self.readError || !self.entries.count) return;
    [self confirmRemove:[NSSet setWithArray:[self.entries valueForKey:@"path"]] all:YES];
}
- (void)confirmRemove:(NSSet<NSString *> *)paths all:(BOOL)all {
    if (self.busy || self.readError) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:all ? @"清空此场景素材库？" : @"删除此视频？"
        message:@"此场景的当前选择也会被移除（如适用）。其他场景仍在引用的文件会保留。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:all ? @"清空" : @"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSError *error = nil;
        if (![PMStore removePaths:paths scene:self.scene error:&error]) PMAlert(self,error.localizedDescription ?: @"删除失败。");
        [self reloadLibrary];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)preview:(NSDictionary *)entry {
    if (![PMStore readable:entry[@"path"]]) { PMAlert(self,@"视频已丢失或无法读取，请重新导入。"); return; }
    PMPreviewController *preview = [[PMPreviewController alloc] init];
    preview.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:entry[@"path"]]];
    NSDictionary *values = [PMStore read:NULL] ?: PMDefaults();
    preview.player.muted = ![values[PMKey(self.scene,@"SoundEnabled")] boolValue];
    preview.player.volume = PMVolume(values,self.scene); preview.title = entry[@"name"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:preview];
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)choosePhotos {
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.videosFilter; configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!results.count) return;
        NSItemProvider *provider = results.firstObject.itemProvider;
        if (![provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) { [self finishImport:PMUIError(@"选择的项目没有提供视频文件。")]; return; }
        [self setImportBusy:YES];
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            // Provider URLs expire when this callback returns. Copy inside it, not later.
            if (!url || error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self finishImport:error ?: PMUIError(@"无法读取相册视频，请检查 iCloud 下载状态后重试。")];
                }); return;
            }
            [PMStore importURL:url name:provider.suggestedName ?: url.lastPathComponent scene:self.scene completion:^(NSError *importError) {
                [self finishImport:importError];
            }];
        }];
    }];
}
- (void)chooseFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeMovie] asCopy:YES];
    picker.delegate = self; picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *url = urls.firstObject;
    [self setImportBusy:YES];
    [controller dismissViewControllerAnimated:YES completion:^{ [self presentPendingFeedback]; }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL access = [url startAccessingSecurityScopedResource];
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        NSError *coordinationError = nil; __block BOOL invoked = NO;
        [coordinator coordinateReadingItemAtURL:url options:0 error:&coordinationError byAccessor:^(NSURL *newURL) {
            invoked = YES;
            [PMStore importURL:newURL name:url.lastPathComponent scene:self.scene completion:^(NSError *error) { [self finishImport:error]; }];
        }];
        if (access) [url stopAccessingSecurityScopedResource];
        if (!invoked) dispatch_async(dispatch_get_main_queue(), ^{
            [self finishImport:coordinationError ?: [NSError errorWithDomain:@"com.penggg.motionwallpaper.preferences" code:2 userInfo:@{NSLocalizedDescriptionKey:@"文件未能下载或协调读取，请先在文件 App 中下载后重试。"}]];
        });
    });
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { (void)controller; }
- (void)finishImport:(NSError *)error {
    NSCAssert(NSThread.isMainThread,@"Import completion must arrive on main");
    [self setImportBusy:NO]; [self reloadLibrary];
    PMSettingsTable *settings = self.importResults.settingsHost;
    [settings reloadValues];
    // Store the result BEFORE checking visibility. The original settings host
    // retains the same queue even if this library was popped during copying.
    if (!self.importResults) self.importResults = [[PMImportResults alloc] init];
    NSString *message = error.localizedDescription ?: self.readError.localizedDescription;
    if (!message.length) message = @"已导入并选中视频。全局、场景和声音开关保持原状。";
    [self.importResults.messages addObject:[NSString stringWithFormat:@"%@：%@",PMSceneTitle(self.scene),message]];
    [self presentPendingFeedback];
    [settings presentPendingFeedback];
}
@end
