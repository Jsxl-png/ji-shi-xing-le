// Sixth scene: CONTROL CENTER. This did not exist in the uploaded 2.6.1.
// Known getters are declared in cached iOS15.5 CC headers; exact iOS16.3
// composition remains a device-verification requirement. Unknown layout stays native.
static UIView *gCCView;
static NSString *gCCPath;
static BOOL LSBGHomeEvidenceVisible(void) {
    return gHomePresented && gHomeController && LSBGViewVisible(gHomeController.viewIfLoaded);
}
static void LSBGApplyControl(void) {
    @try {
        NSString *path = gCC.enabled ? LSBGLocationPath(&gCC) : nil;
        if (!path || !gCCPresented || gScreenBlanked || !gCCController) {
            if ([gCCView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gCCView setActive:NO];
            [gCCView removeFromSuperview];
            if (!path) { LSBGRetireView(gCCView); gCCView=nil; gCCPath=nil; }
            return;
        }
        UIView *owner=gCCController.viewIfLoaded;
        UIView *background=LSBGViewGetter(gCCController,@"overlayBackgroundView");
        UIView *foreground=LSBGViewGetter(gCCController,@"overlayContainerView");
        if (!LSBGViewVisible(owner)) {
            if ([gCCView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gCCView setActive:NO];
            [gCCView removeFromSuperview]; return;
        }
        if (gCCView && ![gCCPath isEqualToString:path]) { LSBGRetireView(gCCView); gCCView=nil; }
        if (!gCCView) { gCCView=LSBGMakeLockBackground(path,gCC.sound,1); gCCPath=[path copy]; }
        if (!LSBGMountBracket(gCCView,owner,background,foreground)) {
            if ([gCCView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gCCView setActive:NO];
            [gCCView removeFromSuperview];
            LSBGHB(@{@"controlStage":@"native-layout-not-validated"}); return;
        }
        if ([gCCView isKindOfClass:LSBGVideoView.class]) {
            [(LSBGVideoView *)gCCView updateSound:gCC.sound volume:1];
            [(LSBGVideoView *)gCCView setActive:YES];
        }
        LSBGHB(@{@"controlStage":@"mounted-structure-only-not-pixel-proof"});
    } @catch (__unused NSException *e) {
        if ([gCCView isKindOfClass:LSBGVideoView.class]) [(LSBGVideoView *)gCCView setActive:NO];
        [gCCView removeFromSuperview];
    }
}
static void lsbg_sceneAppear(id object, SEL cmd, BOOL animated) {
    if (![object isKindOfClass:UIViewController.class]) return;
    if (gCCVCClass && [object isKindOfClass:gCCVCClass]) {
        gCCController=object; gCCPresented=YES; LSBGApplyControl();
    }
    if (gHomeVCClass && [object isKindOfClass:gHomeVCClass]) {
        gHomeController=object; gHomePresented=YES;
    }
    LSBGApplyHome(NO);
}
static void lsbg_sceneDisappear(id object, SEL cmd, BOOL animated) {
    if (object==gCCController) { gCCPresented=NO; LSBGApplyControl(); }
    if (object==gHomeController) gHomePresented=NO;
    LSBGApplyHome(NO);
}
static void lsbg_sceneLayout(id object, SEL cmd) {
    if (object==gCCController) LSBGApplyControl();
    if (object==gHomeController) LSBGApplyHome(NO);
}
// All six scenes share ONE sound-session decision, based on live visible players.
// No scene can deactivate another scene's requested audio session.
static void LSBGReconcileMediaActivity(void) {
    LSBGRefreshBackgroundActivity();
    BOOL wantAudio=NO;
    for (LSBGVideoView *video in gVideoViews.allObjects) {
        if (!LSBGViewVisible(video) || gScreenBlanked) [video setActive:NO];
        if (video.wantsActive && video.soundOn && !gInterrupted) wantAudio=YES;
    }
    if (wantAudio) LSBGRestoreAudioSession(); else LSBGKillAudioSession();
    for (LSBGVideoView *video in gVideoViews.allObjects) [video updateSound:video.soundOn volume:video.volume];
}
