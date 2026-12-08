#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString * const PVWPreferencesDomain;
FOUNDATION_EXPORT NSString * const PVWPreferencesChangedNotification;
FOUNDATION_EXPORT NSString * const PVWLibraryChangedNotification;
FOUNDATION_EXPORT NSString * const PVWErrorDomain;
FOUNDATION_EXPORT NSUInteger const PVWMaximumEntries;
FOUNDATION_EXPORT unsigned long long const PVWMaximumVideoBytes;
FOUNDATION_EXPORT unsigned long long const PVWMaximumLibraryBytes;
FOUNDATION_EXPORT NSTimeInterval const PVWMinimumDuration;
FOUNDATION_EXPORT NSTimeInterval const PVWMaximumDuration;
FOUNDATION_EXPORT NSUInteger const PVWMaximumDimension;
FOUNDATION_EXPORT NSDictionary *PVWReadPreferences(void);
FOUNDATION_EXPORT BOOL PVWWritePreferences(NSDictionary *changes, NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL PVWIsValidVideoID(NSString * _Nullable identifier);
FOUNDATION_EXPORT NSString *PVWLibraryRoot(void);
FOUNDATION_EXPORT NSURL * _Nullable PVWVideoURLForID(NSString * _Nullable identifier);
FOUNDATION_EXPORT NSURL * _Nullable PVWPosterURLForID(NSString * _Nullable identifier);
// Store helpers: validated schema, bounded no-follow reads, no arbitrary paths.
FOUNDATION_EXPORT NSArray<NSDictionary *> * _Nullable PVWValidatedEntries(NSArray *entries, NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSArray<NSDictionary *> * _Nullable PVWReadLibraryEntries(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL PVWEnsureLibraryDirectories(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL PVWLibraryDirectoriesAreSafe(void);
FOUNDATION_EXPORT NSError *PVWError(NSInteger code, NSString *message);
NS_ASSUME_NONNULL_END
