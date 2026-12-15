#ifndef PS_TRANSITION_INTENT_H
#define PS_TRANSITION_INTENT_H

/* Per-control provenance for one coalesced UISwitch state read. Pure C so the
   exact production state machine is host-testable and includable from .m/.xm. */
typedef struct {
    unsigned int generation;
    unsigned char pendingUser;
    unsigned char pendingTurns;
    unsigned char trackingDepth;
    unsigned char graceTurns;
} PSTransitionIntent;

static inline void PSIntentInit(PSTransitionIntent *s) {
    s->generation=0; s->pendingUser=0; s->pendingTurns=0;
    s->trackingDepth=0; s->graceTurns=0;
}
static inline void PSIntentClear(PSTransitionIntent *s) {
    s->generation++; s->pendingUser=0; s->pendingTurns=0; s->graceTurns=0;
}
static inline void PSIntentBeginTracking(PSTransitionIntent *s) {
    if (!s->trackingDepth) PSIntentClear(s); // Supersede a previous queued touch.
    if (s->trackingDepth<255) s->trackingDepth++;
}
static inline void PSIntentEndTracking(PSTransitionIntent *s) {
    if (!s->trackingDepth) return;
    s->trackingDepth--;
    if (!s->trackingDepth) s->graceTurns=2;
}
static inline void PSIntentCancelTracking(PSTransitionIntent *s) {
    s->trackingDepth=0; PSIntentClear(s);
}
static inline int PSIntentIsUserGesture(const PSTransitionIntent *s) {
    return s->trackingDepth || s->graceTurns;
}
static inline void PSIntentRecordUser(PSTransitionIntent *s) {
    s->generation++; s->pendingUser=1; s->pendingTurns=2;
}
static inline int PSIntentRecordUserEvent(PSTransitionIntent *s) {
    if (!PSIntentIsUserGesture(s)) return 0;
    PSIntentRecordUser(s); return 1;
}
static inline void PSIntentRecordObservedChange(PSTransitionIntent *s,int before,int after) {
    if (before!=after && s->trackingDepth) PSIntentRecordUser(s);
}
/* Returns nonzero while either the bounded coalescing window or the post-touch
   event grace remains; callers schedule at most one next main-queue turn. */
static inline int PSIntentAdvanceTurn(PSTransitionIntent *s) {
    if (s->pendingUser && s->pendingTurns) s->pendingTurns--;
    if (s->graceTurns) s->graceTurns--;
    return (s->pendingUser && s->pendingTurns) || s->graceTurns;
}
static inline int PSIntentTake(PSTransitionIntent *s) {
    int value=s->pendingUser;
    s->pendingUser=0; s->pendingTurns=0;
    return value;
}
static inline int PSIntentTakeForState(PSTransitionIntent *s,int changed,int eligible) {
    int had=PSIntentTake(s);
    return had && changed && eligible;
}
static inline void PSIntentProgrammaticSetter(PSTransitionIntent *s) {
    PSIntentClear(s);
}
static inline int PSIntentDeferStaticRefresh(const PSTransitionIntent *s,int eligible) {
    return s->pendingUser && eligible;
}
/* Preserve UIKit's native drag presentation for themes that do not explicitly
   retain custom appearance; configuration may still be refreshed underneath. */
static inline int PSIntentHideRootForTracking(const PSTransitionIntent *s,int keepsCustomAppearance) {
    return s->trackingDepth && !keepsCustomAppearance;
}
/* A static refresh is always applied. While an eligible user transition is
   pending, keep its last rendered state so configuration/geometry can refresh
   without prematurely consuming the state change that may animate at settle. */
static inline int PSIntentStaticRefreshState(const PSTransitionIntent *s,
                                             int currentState,int lastRenderedState,
                                             int hasLastRenderedState,int eligible) {
    return PSIntentDeferStaticRefresh(s,eligible) && hasLastRenderedState
        ? lastRenderedState : currentState;
}
#endif
