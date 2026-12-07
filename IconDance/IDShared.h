#pragma once
// Shared contract: CFPreferences/Darwin names; no UIKit or installation paths.
#define ID_PREFS_DOMAIN CFSTR("com.penggg.icondance")
#define ID_PREFS_CHANGED CFSTR("com.penggg.icondance/preferences.changed")
#define ID_START_NOTIFICATION CFSTR("com.penggg.icondance/start")
#define ID_STOP_NOTIFICATION CFSTR("com.penggg.icondance/stop")
#define ID_KEY_ENABLED CFSTR("Enabled")
#define ID_KEY_SPEED CFSTR("Speed")
#define ID_KEY_SCALE CFSTR("Scale")
#define ID_KEY_AUTOSTART CFSTR("AutoStart")
#define ID_DEFAULT_ENABLED NO
#define ID_DEFAULT_AUTOSTART NO
#define ID_DEFAULT_SPEED 1.0
#define ID_DEFAULT_SCALE 1.0
#define ID_MIN_SPEED 0.25
#define ID_MAX_SPEED 2.0
#define ID_MIN_SCALE 0.6
#define ID_MAX_SCALE 1.4
