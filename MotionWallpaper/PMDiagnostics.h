#pragma once
// Public, non-sensitive read-only runtime diagnostic protocol v1.
// No paths, file names, notification content or media identifiers are carried.
#include <stdint.h>
#define PM_DIAG_VERSION UINT64_C(1)
#define PM_DIAG_REQUEST "com.penggg.motionwallpaper/diagnostics.request"
#define PM_DIAG_RESPONSE "com.penggg.motionwallpaper/diagnostics.response"
#define PM_DIAG_RUNTIME "com.penggg.motionwallpaper/diagnostics.runtime"
#define PM_DIAG_SCENE_PREFIX "com.penggg.motionwallpaper/diagnostics.scene."
#define PM_DIAG_SCENE_COUNT 6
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
// controllerVisible,homeFrontmost,lockedOrUnknown,controlCover.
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
