#include "PSTransitionIntent.h"
#include <cassert>
#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>

struct HostRenderer {
    std::string configuration;
    int state=0;
    bool visible=false;
    unsigned int refreshes=0;
    unsigned int animatedSubmissions=0;

    void apply(const std::string &nextConfiguration,int nextState,bool nextVisible,bool animated) {
        configuration=nextConfiguration;
        state=nextState;
        visible=nextVisible;
        ++refreshes;
        if (animated) ++animatedSubmissions;
    }
};

static void staticRefresh(HostRenderer &renderer,const PSTransitionIntent &intent,
                          const std::string &configuration,int currentState,
                          bool eligible=true,bool visible=true) {
    const int renderState=PSIntentStaticRefreshState(&intent,currentState,renderer.state,1,eligible);
    renderer.apply(configuration,renderState,visible,false);
}

static bool finalRefresh(HostRenderer &renderer,PSTransitionIntent &intent,
                         const std::string &configuration,int currentState,
                         bool eligible=true) {
    const bool token=PSIntentTake(&intent)!=0;
    const bool animate=token && currentState!=renderer.state && eligible;
    renderer.apply(configuration,currentState,true,animate);
    return animate;
}

static void drainTwoTurns(PSTransitionIntent &intent) {
    while (PSIntentAdvanceTurn(&intent)) { }
}

static void trackingPreferenceRefresh(const char *newConfiguration) {
    PSTransitionIntent intent; PSIntentInit(&intent);
    HostRenderer renderer{"legacy",0,true};

    PSIntentBeginTracking(&intent);
    PSIntentRecordObservedChange(&intent,0,1);
    // Review counterexample: configuration changes under a live tracking
    // gesture. Refresh must install the new renderer before keeping root visible,
    // while preserving the old visual state until the final user transition.
    const unsigned int before=renderer.refreshes;
    staticRefresh(renderer,intent,newConfiguration,1);
    assert(renderer.refreshes==before+1);
    assert(renderer.configuration==newConfiguration);
    assert(renderer.visible);
    assert(renderer.state==0);

    PSIntentEndTracking(&intent);
    staticRefresh(renderer,intent,newConfiguration,1);
    drainTwoTurns(intent);
    assert(finalRefresh(renderer,intent,newConfiguration,1));
    assert(renderer.state==1);
    assert(renderer.animatedSubmissions==1);
    assert(!finalRefresh(renderer,intent,newConfiguration,1));
    assert(renderer.animatedSubmissions==1);
}

static void trackingVisibilityCompatibility() {
    PSTransitionIntent intent; PSIntentInit(&intent);
    assert(!PSIntentHideRootForTracking(&intent,0));
    PSIntentBeginTracking(&intent);
    assert(PSIntentHideRootForTracking(&intent,0)); // non-custom theme uses UIKit drag appearance
    assert(!PSIntentHideRootForTracking(&intent,1)); // custom-preserving theme may keep overlay

    HostRenderer renderer{"standard",0,true};
    PSIntentRecordObservedChange(&intent,0,1);
    const bool hideDuringTracking=PSIntentHideRootForTracking(&intent,0);
    staticRefresh(renderer,intent,"standard:geometry",1,true,!hideDuringTracking);
    assert(renderer.configuration=="standard:geometry");
    assert(!renderer.visible && renderer.state==0); // config updates underneath, no frozen overlay
    PSIntentEndTracking(&intent);
    const bool hideAfterTracking=PSIntentHideRootForTracking(&intent,0);
    assert(!hideAfterTracking); // state machine has settled even if UIKit reports late
    staticRefresh(renderer,intent,"standard:geometry",1,true,!hideAfterTracking);
    assert(renderer.visible && renderer.state==0);
    drainTwoTurns(intent);
    assert(finalRefresh(renderer,intent,"standard:geometry",1));
    assert(renderer.visible && renderer.state==1 && renderer.animatedSubmissions==1);

    PSTransitionIntent cancelled; PSIntentInit(&cancelled);
    PSIntentBeginTracking(&cancelled); assert(PSIntentHideRootForTracking(&cancelled,0));
    PSIntentCancelTracking(&cancelled);
    assert(!PSIntentHideRootForTracking(&cancelled,0));

    std::ifstream input("Tweak.xm"); assert(input.good());
    std::ostringstream text; text<<input.rdbuf(); const std::string source=text.str();
    assert(source.find("PSIntentHideRootForTracking(&decoration->psIntent,keepCustom)")!=std::string::npos);
    assert(source.find("active:renderActive")!=std::string::npos);
    assert(source.find("root.hidden=shouldHide || trackingHide;")!=std::string::npos);
}

int main() {
    trackingVisibilityCompatibility();
    PSTransitionIntent s; PSIntentInit(&s);
    assert(!PSIntentRecordUserEvent(&s));
    assert(!PSIntentTake(&s));

    // Legacy -> sharingan3 and legacy -> v_mintflow while tracking: both static
    // preference refreshes are applied, visible, and do not commit the pending
    // isOn transition before the final coalesced user-toggle animation.
    trackingPreferenceRefresh("sharingan3");
    trackingPreferenceRefresh("v_mintflow");

    // A public setOn:NO-style static write supersedes a touch token. Under a
    // custom theme, the static refresh still updates configuration immediately.
    PSIntentInit(&s);
    HostRenderer custom{"custom:original",0,true};
    PSIntentBeginTracking(&s); PSIntentRecordUserEvent(&s);
    PSIntentProgrammaticSetter(&s); // outer public setter invalidates user intent
    staticRefresh(custom,s,"custom:updated",0);
    assert(custom.configuration=="custom:updated");
    assert(custom.visible && custom.state==0);
    assert(custom.animatedSubmissions==0);
    assert(!PSIntentTake(&s));

    // End without an animation token still schedules a final static reread; a
    // late authoritative state is applied even though no user event was seen.
    PSIntentInit(&s);
    HostRenderer noToken{"legacy",0,true};
    PSIntentBeginTracking(&s);
    PSIntentEndTracking(&s);
    staticRefresh(noToken,s,"legacy",0);
    drainTwoTurns(s);
    assert(!finalRefresh(noToken,s,"legacy",1));
    assert(noToken.state==1 && noToken.visible);
    assert(noToken.animatedSubmissions==0);

    // Cancel clears pending motion and restores a static renderer from UIKit's
    // post-cancel isOn value; no stale visible theme/state may survive.
    PSIntentInit(&s);
    HostRenderer cancelled{"legacy",0,true};
    PSIntentBeginTracking(&s);
    PSIntentRecordObservedChange(&s,0,1);
    staticRefresh(cancelled,s,"v_mintflow",1);
    PSIntentCancelTracking(&s);
    staticRefresh(cancelled,s,"v_mintflow",0);
    assert(cancelled.configuration=="v_mintflow");
    assert(cancelled.visible && cancelled.state==0);
    assert(!PSIntentTake(&s));
    assert(cancelled.animatedSubmissions==0);

    // Continue/geometry refreshes remain static and preserve the pending visual
    // state; end then animates one changed, eligible final state only.
    PSIntentInit(&s);
    HostRenderer continued{"v_mintflow",0,true};
    PSIntentBeginTracking(&s);
    PSIntentRecordObservedChange(&s,0,1);
    staticRefresh(continued,s,"v_mintflow:geometry-2",1);
    assert(continued.visible && continued.state==0);
    PSIntentEndTracking(&s);
    drainTwoTurns(s);
    assert(finalRefresh(continued,s,"v_mintflow:geometry-2",1));
    assert(continued.animatedSubmissions==1);

    // Standard user toggle intent is finite: one eligible changed final state
    // animates once; unchanged/rejected or ineligible state settles statically.
    PSIntentInit(&s);
    HostRenderer standard{"standard",0,true};
    PSIntentBeginTracking(&s);
    assert(PSIntentRecordUserEvent(&s));
    PSIntentEndTracking(&s);
    drainTwoTurns(s);
    assert(finalRefresh(standard,s,"standard",1));
    assert(standard.animatedSubmissions==1);
    assert(!finalRefresh(standard,s,"standard",1));
    assert(standard.animatedSubmissions==1);

    PSIntentBeginTracking(&s); PSIntentRecordUserEvent(&s); PSIntentEndTracking(&s);
    drainTwoTurns(s);
    assert(!finalRefresh(standard,s,"standard",1)); // veto/reversal to source
    assert(standard.animatedSubmissions==1);

    PSIntentBeginTracking(&s); PSIntentRecordUserEvent(&s); PSIntentEndTracking(&s);
    drainTwoTurns(s);
    assert(!finalRefresh(standard,s,"standard",0,false)); // disabled/ineligible
    assert(standard.animatedSubmissions==1);

    // Rejection or early termination followed by a late end must not grant
    // a fresh post-gesture grace window or hide the next decoration.
    PSIntentInit(&s);
    PSIntentBeginTracking(&s); PSIntentRecordUserEvent(&s);
    PSIntentCancelTracking(&s); PSIntentEndTracking(&s);
    assert(!PSIntentRecordUserEvent(&s) && !PSIntentTake(&s));
    assert(!PSIntentHideRootForTracking(&s,0));
    // Rapid gestures: new tracking supersedes the first queued token, but a
    // nested begin/end pair must not clear the current drag's own token.
    PSIntentBeginTracking(&s); PSIntentRecordUserEvent(&s); PSIntentEndTracking(&s);
    assert(s.pendingUser && s.graceTurns);
    PSIntentBeginTracking(&s);
    assert(!s.pendingUser && !s.graceTurns);
    PSIntentRecordObservedChange(&s,1,0); PSIntentBeginTracking(&s);
    PSIntentEndTracking(&s); assert(s.trackingDepth==1 && s.pendingUser);
    PSIntentEndTracking(&s); assert(s.trackingDepth==0 && s.pendingUser);
    assert(PSIntentAdvanceTurn(&s) && !PSIntentAdvanceTurn(&s));
    assert(PSIntentTake(&s) && !PSIntentTake(&s));
    std::puts("PASS: production transition-intent static-refresh, interruption and settle cases");
}
