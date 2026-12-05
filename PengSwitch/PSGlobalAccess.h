#pragma once
#import <Foundation/Foundation.h>
#import <libSandy.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// These are user-data paths, NOT jailbreak payload paths: do not prepend /var/jb.
static NSString * const PSPreferencesPath = @"/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist";
static NSString * const PSResourceDirectory = @"/var/mobile/Library/Application Support/PengSwitch";
static CFStringRef const PSPreferencesNotification = CFSTR("com.penggg.dynamicswitch/changed");

// Required package profile: Library/libSandy/PengSwitch_ReadOnly.plist.
// Only request extensions after an actual read is denied. Do not treat libSandy's
// return code as proof of access: upstream reports success for ANY returned token
// and does not propagate sandbox_extension_consume failures. Always retry open().
// Failed startup authorization is throttled, never dispatch_once-cached forever.
static inline void PSRequestGlobalReadAccess(void) {
    // Never perform synchronous XPC from UISwitch layout or an animation callback.
    // Runtime configuration loading preflights both paths on its serial I/O queue;
    // transient failures are retried on later configuration/foreground refreshes.
    if (NSThread.isMainThread) return;
    static NSObject *lock; static dispatch_once_t once;
    static NSTimeInterval nextAttempt = 0;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (now < nextAttempt) return;
        nextAttempt = now + 2.0;
        (void)libSandy_applyProfile("PengSwitch_ReadOnly");
    }
}
static inline BOOL PSReadWasDenied(int error) {
    return error == EACCES || error == EPERM;
}
static inline int PSOpenGlobalReadOnly(NSString *path, BOOL directory) {
    // Callers pass ONLY the two fixed paths above, never a preference value.
    int flags = O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK;
    if (directory) flags |= O_DIRECTORY;
    int fd = open(path.fileSystemRepresentation, flags);
    if (fd < 0 && PSReadWasDenied(errno)) {
        PSRequestGlobalReadAccess();
        fd = open(path.fileSystemRepresentation, flags);
    }
    return fd;
}
static inline NSDictionary *PSReadGlobalPreferences(void) {
    int fd = PSOpenGlobalReadOnly(PSPreferencesPath, NO);
    if (fd < 0) return nil; // nil lets runtime retry; {} would cache failure.
    struct stat st;
    NSMutableData *data = nil;
    if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 0 && st.st_size <= 256 * 1024) {
        data = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
        size_t offset = 0;
        while (offset < data.length) {
            ssize_t n = read(fd, (uint8_t *)data.mutableBytes + offset, data.length - offset);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            offset += (size_t)n;
        }
        if (offset != data.length) data = nil;
    }
    close(fd);
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    return [plist isKindOfClass:NSDictionary.class] ? plist : nil;
}
