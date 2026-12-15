#pragma once

// A committed ON/OFF change gets its theme transition when the caller authorizes
// motion, independent of the app's setOn:animated: preference. Lifecycle gates remain.
static inline int PSShouldAnimateCommittedSwitchChange(
    int animationAllowed, int configured, int onChanged, int reconfigured,
    int geometryChanged, int customReload, int lastActive, int active,
    int lastEnabled, int enabled, int reduceMotion) {
    return configured && onChanged && animationAllowed && !reconfigured &&
        !geometryChanged && !customReload && lastActive && active &&
        lastEnabled && enabled && !reduceMotion;
}
