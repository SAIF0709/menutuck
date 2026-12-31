#import "MenuBarShim.h"
#import <dlfcn.h>
#import <objc/message.h>

@implementation MTMenuBarShim

+ (BOOL)loadFramework {
    static BOOL loaded = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        loaded = dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore",
                        RTLD_NOW) != NULL;
    });
    return loaded;
}

+ (BOOL)isAvailable {
    return [self loadFramework]
        && NSClassFromString(@"MBAssessmentModeConfiguration") != nil
        && NSClassFromString(@"MBAssessmentModeAssertion") != nil;
}

+ (nullable id)activateWithAllowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                  allowedSystemItems:(NSArray<NSNumber *> *)systemItems
                                          completion:(void (^)(NSError *_Nullable))completion {
    if (![self isAvailable]) { return nil; }

    Class configClass = NSClassFromString(@"MBAssessmentModeConfiguration");
    Class assertionClass = NSClassFromString(@"MBAssessmentModeAssertion");

    SEL initSel = NSSelectorFromString(@"initWithAllowedSystemItems:allowedBundleIdentifiers:");
    if (![configClass instancesRespondToSelector:initSel]) { return nil; }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id config = [[configClass alloc] performSelector:initSel
                                          withObject:systemItems
                                          withObject:bundleIdentifiers];
#pragma clang diagnostic pop
    if (config == nil) { return nil; }

    id assertion = [[assertionClass alloc] init];
    SEL activateSel = NSSelectorFromString(@"activateWithConfiguration:completionHandler:");
    if (![assertion respondsToSelector:activateSel]) { return nil; }

    NSMethodSignature *sig = [assertion methodSignatureForSelector:activateSel];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = assertion;
    inv.selector = activateSel;
    [inv setArgument:&config atIndex:2];
    id handler = [completion copy];
    [inv setArgument:&handler atIndex:3];
    [inv invoke];

    return assertion;
}

+ (void)invalidate:(nullable id)token {
    if (token == nil) { return; }
    SEL sel = NSSelectorFromString(@"invalidate");
    if ([token respondsToSelector:sel]) {
        ((void (*)(id, SEL))objc_msgSend)(token, sel);
    }
}

@end
