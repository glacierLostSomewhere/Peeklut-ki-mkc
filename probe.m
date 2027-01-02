#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSMutableDictionary<NSString *, NSString *> *gSeen;
static NSLock *gLock;
static IMP gBoolGet, gObjGet, gIntGet, gBoolSet, gObjSet;

static void note(NSString *key, NSString *val) {
    if (![key isKindOfClass:[NSString class]]) return;
    @try {
        [gLock lock];
        gSeen[key] = val ?: @"(nil)";
        [gLock unlock];
    } @catch (NSException *e) {}
}

static void swap(Class cls, SEL sel, IMP imp, IMP *store) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *store = method_getImplementation(m);
    method_setImplementation(m, imp);
}

static BOOL my_boolGet(id s, SEL c, NSString *k) {
    BOOL v = ((BOOL(*)(id,SEL,id))gBoolGet)(s, c, k);
    note(k, v ? @"YES" : @"NO");
    return v;
}
static id my_objGet(id s, SEL c, NSString *k) {
    id v = ((id(*)(id,SEL,id))gObjGet)(s, c, k);
    note(k, [v description]);
    return v;
}
static NSInteger my_intGet(id s, SEL c, NSString *k) {
    NSInteger v = ((NSInteger(*)(id,SEL,id))gIntGet)(s, c, k);
    note(k, [NSString stringWithFormat:@"INT %ld", (long)v]);
    return v;
}
static void my_boolSet(id s, SEL c, BOOL v, NSString *k) {
    note([NSString stringWithFormat:@"SET %@", k ?: @"?"], v ? @"YES" : @"NO");
    ((void(*)(id,SEL,BOOL,id))gBoolSet)(s, c, v, k);
}
static void my_objSet(id s, SEL c, id o, NSString *k) {
    note([NSString stringWithFormat:@"SET %@", k ?: @"?"], [o description]);
    ((void(*)(id,SEL,id,id))gObjSet)(s, c, o, k);
}

static void dump(void) {
    @try {
        NSMutableString *t = [NSMutableString stringWithString:@"=== LogCam probe ===\n-- existing --\n"];
        NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
        for (NSString *k in [[all allKeys] sortedArrayUsingSelector:@selector(compare:)])
            [t appendFormat:@"%@ = %@\n", k, all[k]];

        [t appendString:@"\n-- at runtime --\n"];
        [gLock lock];
        for (NSString *k in [[gSeen allKeys] sortedArrayUsingSelector:@selector(compare:)])
            [t appendFormat:@"%@ -> %@\n", k, gSeen[k]];
        [gLock unlock];

        NSLog(@"\n%@", t);
        [UIPasteboard generalPasteboard].string = t;

        UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
        while (vc.presentedViewController) vc = vc.presentedViewController;
        if (!vc) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Probe copied"
            message:@"Paste into Notes and send" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    } @catch (NSException *e) {}
}

__attribute__((constructor)) static void go(void) {
    gSeen = [NSMutableDictionary dictionary];
    gLock = [NSLock new];
    Class ud = [NSUserDefaults class];
    swap(ud, @selector(boolForKey:), (IMP)my_boolGet, &gBoolGet);
    swap(ud, @selector(objectForKey:), (IMP)my_objGet, &gObjGet);
    swap(ud, @selector(integerForKey:), (IMP)my_intGet, &gIntGet);
    swap(ud, @selector(setBool:forKey:), (IMP)my_boolSet, &gBoolSet);
    swap(ud, @selector(setObject:forKey:), (IMP)my_objSet, &gObjSet);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{ dump(); });
}
