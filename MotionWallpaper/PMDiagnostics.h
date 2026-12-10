#pragma once
// Public, non-sensitive read-only runtime diagnostic protocol v3.
// No paths, file names, notification content or media identifiers are carried.
#include <stdint.h>
#define PM_DIAG_VERSION UINT64_C(3)
#define PM_DIAG_REQUEST "com.penggg.motionwallpaper/diagnostics.request"
#define PM_DIAG_RESPONSE "com.penggg.motionwallpaper/diagnostics.response"
#define PM_DIAG_RUNTIME "com.penggg.motionwallpaper/diagnostics.runtime"
#define PM_DIAG_SCENE_PREFIX "com.penggg.motionwallpaper/diagnostics.scene."
#define PM_DIAG_SCENE_COUNT 6
// Preserve old token indices 0=request,1=runtime,2..7=scenes,8=response.
// v3 keeps extras0..67 at the same indices and meanings, with a NEW prefix.
// Extra i uses token9+i; all197 extras and all206 tokens are mandatory.
#define PM_DIAG_EXTRA_PREFIX "com.penggg.motionwallpaper/diagnostics.v3.extra."
#define PM_DIAG_EXTRA_CONTEXT 0
#define PM_DIAG_EXTRA_HISTORY_META 1
#define PM_DIAG_EXTRA_AGE 2
#define PM_DIAG_EXTRA_CAPABILITIES 3
#define PM_DIAG_EXTRA_HISTORY_BASE 4
#define PM_DIAG_HISTORY_CAPACITY 64
#define PM_DIAG_HOME_HISTORY_CAPACITY 64
#define PM_DIAG_EXTRA_HOME_A_BASE 68
#define PM_DIAG_EXTRA_HOME_B_BASE 132
#define PM_DIAG_EXTRA_HOME_META 196
#define PM_DIAG_EXTRA_COUNT 197
#define PM_DIAG_TOKEN_COUNT (9 + PM_DIAG_EXTRA_COUNT)
#define PM_DIAG_HOME_CONTEXT_MASK UINT64_C(0x0000ffffffffffff)
#define PM_DIAG_HOME_CONTEXT_RESERVED_MASK UINT64_C(0x0000ffc000000000)
#define PM_DIAG_HISTORY_META_RESERVED_MASK UINT64_C(0xffff00000000c080)
#define PM_DIAG_HOME_PAIR_SEQUENCE(a) (((a) >> 32) & UINT64_C(65535))
#define PM_DIAG_HOME_CONTEXT_SEQUENCE(b) (((b) >> 48) & UINT64_C(65535))
#define PM_DIAG_HOME_CURRENT_KIND(b) (((b) >> 32) & UINT64_C(3))
#define PM_DIAG_HOME_CANONICAL_KIND(b) (((b) >> 34) & UINT64_C(3))
#define PM_DIAG_SCENE_GATE(v) (((v) >> 40) & UINT64_C(255))
#define PM_DIAG_SCENE_MOUNT(v) (((v) >> 48) & UINT64_C(255))
// Scene56..63 remain zero. Gate is the first applicable admission rejection;
// mount0 is NOT ATTEMPTED, mount1 is structurally validated (not pixel proof).
enum PMDiagnosticGate {
    PMDiagGateAccepted=0, PMDiagGateNotReady=1, PMDiagGateGlobalOff=2,
    PMDiagGateScreenUnknown=3, PMDiagGateScreenOff=4, PMDiagGateInterrupted=5,
    PMDiagGateSceneOff=6, PMDiagGateNoSelection=7, PMDiagGateFileUnchecked=8,
    PMDiagGateNoHost=9, PMDiagGateHostInvisible=10, PMDiagGateNoController=11,
    PMDiagGateWrongOwner=12, PMDiagGateLifecycleInactive=13,
    PMDiagGateLockedOrUnknown=14, PMDiagGateFrontNotHome=15,
    PMDiagGateLockCover=16, PMDiagGateControlCover=17
};
enum PMDiagnosticMount {
    PMDiagMountNotAttempted=0, PMDiagMountValidated=1,
    PMDiagMountOwnerMismatch=2, PMDiagMountUnsupported=3,
    PMDiagMountBackgroundGetter=4, PMDiagMountForegroundGetter=5,
    PMDiagMountNoParent=6, PMDiagMountBackgroundOutside=7,
    PMDiagMountBackgroundInvisible=8, PMDiagMountBackgroundUnsafe=9,
    PMDiagMountBranchOrder=10, PMDiagMountCoverage=11,
    PMDiagMountSiblingUnsafe=12, PMDiagMountZPlane=13,
    PMDiagMountWallpaperController=14, PMDiagMountWallpaperWindow=15,
    PMDiagMountSceneInactive=16, PMDiagMountSceneMismatch=17,
    PMDiagMountWindowOrder=18, PMDiagMountInterveningWindow=19,
    PMDiagMountOpaqueHomeAncestry=20, PMDiagMountPresentedForeground=21,
    PMDiagMountBackgroundBranch=22, PMDiagMountOwnerInvisible=23,
    PMDiagMountSurfaceDetached=24, PMDiagMountSurfaceBranchChanged=25,
    PMDiagMountSurfaceZChanged=26, PMDiagMountSurfaceOrderChanged=27,
    PMDiagMountOutsideOwner=28, PMDiagMountNonfiniteGeometry=29,
    PMDiagMountScreenMismatch=30, PMDiagMountSafetyNoSurface=31,
    PMDiagMountCardContract=32, PMDiagMountWindowSet=33
};
enum PMDiagnosticEvent {
    PMDiagEventNone=0, PMDiagEventReconcile=1, PMDiagEventLoad=2,
    PMDiagEventLayout=3, PMDiagEventWillAppear=4, PMDiagEventDidAppear=5,
    PMDiagEventWillDisappear=6, PMDiagEventDidDisappear=7,
    PMDiagEventFrontChanged=8, PMDiagEventLockState=9,
    PMDiagEventScreenState=10, PMDiagEventCCWillPresent=11,
    PMDiagEventCCDidPresent=12, PMDiagEventCCWillDismiss=13,
    PMDiagEventCCDidDismiss=14, PMDiagEventSceneActivate=15,
    PMDiagEventSceneDeactivate=16, PMDiagEventReload=17,
    PMDiagEventSafety=18, PMDiagEventMemory=19,
    PMDiagEventAudioInterruption=20, PMDiagEventStartupAdopt=21,
    PMDiagEventTransitionCancelled=22, PMDiagEventWallpaperInvalidated=23,
    PMDiagEventNoncurrentIgnored=24
};
// Extra0 context: source bits0..1 (0=none,1=SpringBoard,2=workspace);
// result2..3 (0=unknown,1=nil,2=SpringBoard,3=other/unrecognized);
// bit4=front getter available,5=bundle getter available,6=lock getter available,
// 7=locked-or-unknown,8=CC isPresented getter available,9=presented-or-unknown,
// 10=CC latch,11=current CC view visible,12=raw Home-frontmost result.
// Per-scene bits24..29=current controller actual visible,32..37=known,
// 40..45=lifecycle flag (only lock/home/control have lifecycle controllers).
// Extra1 history metadata: count0..6 (0..64), next8..13 (0..63),
// total-event sequence16..47 (uint32 saturating); other bits zero.
// Extra2: low32=last reconcile seconds,high32=request seconds, relative to
// first runtime monotonic-clock baseline, each uint32 saturating. Zero history
// and no ready bit means no reconcile; request reads clock/cache only.
// Extra3: scene i has byte i*8: class supported bit0, installed load/layout/
// willAppear/didAppear/willDisappear/didDisappear bits1..6. Notifications may
// report zero (not applicable). Global48=launch hook,49=CC willPresent hook,
// 50=CC didDismiss hook,51=frontDisplayDidChange hook. Other bits zero.
// Extras4..67 are a fixed physical ring; start=(next+64-count)%64, then count
// entries. Each record: scene0..2 (6=global),event3..7,gate8..15,mount16..23,
// flags24..31 (current owner,lifecycle flag,actual visible,eligible,
// mount attempted,mounted,player,safety retired respectively),
// sequence low16 in32..47 (wraps; order comes from ring metadata),
// seconds48..63 (saturates65535; do not claim exact age after saturation).
// Record only relevant existing real events or changes in cached gate/mount
// state, with deduplication; no new polling, filesystem reads or playback.
// v3 all197 extra states are mandatory and covered by response invalidation,
// the non-evicting consumed-nonce registry, and before/after nonce checks.
// A diagnostic request must only export caches + monotonic time, never invoke
// reconcile/adopt/discovery/mount/file checks/players. No paths, identifiers,
// object addresses, media hashes, view text or screenshots in any field.
//
// Dedicated Home joint-context physical ring: extra68..131=A,132..195=B,
// extra196=meta; independent of the unchanged generic ring4..67/meta1.
// A has EXACTLY the generic record layout above (scene=4, event=1 or18).
// Meta has the SAME count/next/saturating full32 layout; reserved bits zero.
// Walk (next+64-count)%64 then count slots, NEVER sort by sequence/time.
// B low48 is context; high16 MUST equal A sequence16, including wrap/saturation.
// B0..12 = extra0 low13 from THIS real reconcile (no second classifier).
// B13 = selected SBIconController singleton getter is typed/available;
// B14 = canonical homeScreenViewController returned a UIViewController;
// B15 = current Home UIViewController known; B16 = both known AND identical;
// B17 = current viewIfLoaded nonnil; B18 = that view registered as Home owner;
// B19 = current view visible; B20 = existing Home lifecycle latch;
// B21 = current view windowScene known; B22 = that scene foregroundActive;
// B23 = known scene equals Home inactive-scene reference;
// B24 = screen known; B25 = screen on; B26 = existing controlCover;
// B27 = existing lockCover; B28 = existing aggregate Home condition;
// B29 = scene enabled; B30 = lexical selection; B31 = cached fileOK.
// B32..33=current kind,34..35=canonical kind: 0=unknown,1=SBHomeScreenVC,
// 2=SBIconController,3=other UIViewController. B36=fresh reconcile context=1;
// B37=actual front callback observed since previous captured sample;
// B38..47 reserved ZERO. Unknown canonical does NOT imply unequal/no-host.
// B13 alone does not promise a nonnil singleton or downstream home getter;
// canonical knowledge requires a typed home getter AND a UIViewController result.
// A flags describe the CURRENT Home controller and FINAL cached scene aggregate;
// no gate filters sampling, including gate13. Main-thread reads are sequential in
// ONE existing reconcile, NOT a system-atomic observation. Event callbacks can be
// missing/reordered; B37 means observed since capture, NOT causal association.
// Dedup compares A low32 (ignoring reconcile/safety event distinction) AND B low48;
// thus changed front/canonical/scene context survives even with unchanged gate13.
// Front marker clears only after capture, never on requests; observed actual
// front callbacks force capture even if consecutive contexts match. A subsequent
// zero marker may produce one more sample. Identical safety observations dedup.
// Client must reject malformed meta/A/B, reserved bits or pair-tag mismatch as
// INVALID, not an empty ring. Runtime version MUST be3: never mix v2 snapshots.
// Scene order: notification, notificationOptions, notificationClear, lock, home, control.
#define PM_DIAG_BIT(n) (UINT64_C(1) << (n))
#define PM_DIAG_INJECTED PM_DIAG_BIT(8)
#define PM_DIAG_HOOK_INSTALLED PM_DIAG_BIT(9)
#define PM_DIAG_CALLBACK_SEEN PM_DIAG_BIT(10)
#define PM_DIAG_READY PM_DIAG_BIT(11)
#define PM_DIAG_SYNC_OK PM_DIAG_BIT(12)
#define PM_DIAG_COPY_OK PM_DIAG_BIT(13)
#define PM_DIAG_ENABLED PM_DIAG_BIT(14)
#define PM_DIAG_EMPTY_DOMAIN PM_DIAG_BIT(15)
#define PM_DIAG_SCREEN_KNOWN PM_DIAG_BIT(16)
#define PM_DIAG_SCREEN_ON PM_DIAG_BIT(17)
#define PM_DIAG_SCREEN_DIM PM_DIAG_BIT(18)
#define PM_DIAG_DIGITIZER_OFF PM_DIAG_BIT(19)
#define PM_DIAG_BLANKED PM_DIAG_BIT(20)
#define PM_DIAG_INTERRUPTED PM_DIAG_BIT(21)
#define PM_DIAG_SANDBOX_OK PM_DIAG_BIT(22)
#define PM_DIAG_MOBILE_UID PM_DIAG_BIT(23)
#define PM_DIAG_ATTEMPT(v) (((v) >> 24) & UINT64_C(15))
#define PM_DIAG_PREFS_ERROR(v) (((v) >> 28) & UINT64_C(15))
#define PM_DIAG_SCENE_ERROR(v) (((v) >> 24) & UINT64_C(255))
#define PM_DIAG_SCENE_ERRNO(v) (((v) >> 32) & UINT64_C(255))
// Runtime bits32..37=scene enabled,40..45=lexical selection,46..51=file checked.
// Bits52/53/54=screen getter/display notify/blank notify available;
// bit55=getter raw on, bit56=display notify non-boolean (>1).
// Scene bits0..23 respectively:
// enabled,selected,fileOK,hostSeen,hostVisible,eligible,mounted,player,
// playerReady,layerReady,imageDecoded,loading,failed,ratePositive,
// audioWinner,mountRejected,decoderLimited,waiting,paused,controllerKnown,
// lifecycleFlag,aggregateHomeCondition,lockedOrUnknown,controlCover.
// bit4 hostVisible is an OR over registered hosts, not current-owner visibility.
// bit20 is the lifecycle latch (with typed startup-adoption exception), not
// geometric visibility. bit21 is the complete Home arbitration expression.
// In lifecycle records, gate/mount/eligible/player come from the PREVIOUS
// reconcile cache; current/lifecycle/visible are sampled at the event. A later
// Reconcile/Safety record contains the newly computed scene aggregate. These
// are not a per-owner atomic admission record; scene OR fields may coexist.
// File rejection reason (bits24..31): 0=none,1=lexical,2=mobile account,
// 3=root realpath,4=redirected root,5=file realpath,6=canonical mismatch,
// 7=directory stat/type,8=directory owner,9=world writable,10=open,
// 11=fstat,12=not regular,13=file owner,14=invalid size.
// Request: register fixed names and subscribe response; set a fresh nonzero nonce
// on request state, then post request. The sole serialized runtime writer MUST
// invalidate response state to zero before changing ANY snapshot state. It writes
// all cached runtime/scene states, then echoes the nonce and posts response ONLY
// if every required state write succeeds. Invalidation failure changes no snapshot;
// later state-write failure leaves response zero. Within one runtime process lifetime,
// each nonzero nonce is consumed before its first state-write attempt (failures too).
// Duplicate consumed nonces NEVER write states or repost a response, even if caches
// changed. The fixed 1024-entry registry NEVER evicts; once full, new requests time
// out until process restart. This bounds diagnostic memory/work only; playback and
// cache reconciliation continue. A manual retry must use a fresh nonzero nonce.
// Accept matching nonce before AND after snapshot reads; no writer may mutate a
// snapshot under an unchanged valid nonce. This is not process authentication, nor
// a generation/identity guarantee across process restart or external state writers.
// Timeout never proves absence/injection failure.
