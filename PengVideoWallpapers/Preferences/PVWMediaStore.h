#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface PVWMediaStore : NSObject
+ (instancetype)sharedStore;
- (void)refreshWithCompletion:(void (^)(NSArray<NSDictionary *> *entries, NSError * _Nullable error))completion;
// Snapshots provider URL before returning; invoke off-main for large Files imports.
- (void)importVideoAtURL:(NSURL *)url suggestedName:(nullable NSString *)name completion:(void (^)(NSDictionary * _Nullable entry, NSError * _Nullable error))completion;
- (void)deleteVideoWithID:(NSString *)identifier completion:(void (^)(BOOL success, NSError * _Nullable error))completion;
- (void)updatePosterForVideoID:(NSString *)identifier atTime:(NSTimeInterval)time completion:(void (^)(BOOL success, NSError * _Nullable error))completion;
- (nullable NSURL *)videoURLForEntry:(NSDictionary *)entry;
- (nullable NSURL *)posterURLForEntry:(NSDictionary *)entry;
@end
NS_ASSUME_NONNULL_END
