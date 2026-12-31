#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Minimal bridge to Apple's private MenuBarClientCore framework (macOS 27+),
/// which can restrict the menu bar to an allow-list of apps — the mechanism
/// behind assessment (exam) mode. Resolved entirely at runtime; if the
/// framework or classes are absent, +isAvailable returns NO and MenuTuck
/// falls back to the legacy separator behaviour.
@interface MTMenuBarShim : NSObject

+ (BOOL)isAvailable;

/// Activates a restriction showing only the given bundle identifiers and
/// system item ids. Returns a token to keep and later invalidate, or nil.
/// Both arguments must be NSArray (an NSSet raises inside the framework).
+ (nullable id)activateWithAllowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                  allowedSystemItems:(NSArray<NSNumber *> *)systemItems
                                          completion:(void (^)(NSError *_Nullable))completion;

+ (void)invalidate:(nullable id)token;

@end

NS_ASSUME_NONNULL_END
