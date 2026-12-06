#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSArray<NSString *> *PMScenes(void);
FOUNDATION_EXPORT NSString *PMSceneTitle(NSString *scene);
FOUNDATION_EXPORT NSString *PMKey(NSString *scene, NSString *suffix);
FOUNDATION_EXPORT NSString * const PMMediaDirectory;
FOUNDATION_EXPORT NSDictionary *PMDefaults(void);

@interface PMStore : NSObject
+ (nullable NSDictionary *)read:(NSError **)error;
+ (BOOL)write:(NSDictionary *)changes error:(NSError **)error;
+ (NSArray<NSDictionary *> *)library:(NSDictionary *)values scene:(NSString *)scene;
+ (BOOL)select:(NSString *)path scene:(NSString *)scene error:(NSError **)error;
// Commit references first. Only unreferenced, app-owned regular files may be removed.
+ (BOOL)removePaths:(NSSet<NSString *> *)paths scene:(NSString *)scene error:(NSError **)error;
+ (BOOL)readable:(NSString *)path;
// Call within the provider callback; completion is always on main. Copies synchronously
// before returning, so Photos' temporary file lifetime is respected. Invoke off-main.
+ (void)importURL:(NSURL *)url name:(NSString *)name scene:(NSString *)scene
      completion:(void (^)(NSError * _Nullable error))completion;
@end
NS_ASSUME_NONNULL_END
