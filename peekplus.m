#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>

static NSArray *Products(void) {
    static NSArray *p; static dispatch_once_t t;
    dispatch_once(&t, ^{
        p = @[@"pro.peek.year", @"pro.peek.monthly", @"pro.peek.week",
              @"pro.peek.monthly.1", @"pro.peek.week.1"];
    });
    return p;
}

static id FakeEntitlement(void) {
    static id inst; static dispatch_once_t t;
    dispatch_once(&t, ^{
        Class c = objc_getClass("RCEntitlementInfo");
        if (c) inst = class_createInstance(c, 0);
    });
    return inst;
}

@interface PPDict : NSDictionary @end
@implementation PPDict
- (NSUInteger)count { return 1; }
- (id)objectForKey:(id)k { return FakeEntitlement(); }
- (id)objectForKeyedSubscript:(id)k { return FakeEntitlement(); }
- (NSArray *)allKeys { return @[@"pro"]; }
- (NSEnumerator *)keyEnumerator { return [@[@"pro"] objectEnumerator]; }
@end

static PPDict *Dict(void) {
    static PPDict *d; static dispatch_once_t t;
    dispatch_once(&t, ^{ d = [PPDict new]; });
    return d;
}

static void Hook(Class c, const char *sel, IMP imp) {
    if (!c) return;
    Method m = class_getInstanceMethod(c, sel_registerName(sel));
    if (m) method_setImplementation(m, imp);
}

static BOOL h_yes(id s, SEL c) { return YES; }
static BOOL h_no(id s, SEL c) { return NO; }
static id h_nil(id s, SEL c) { return nil; }
static id h_dict(id s, SEL c) { return Dict(); }
static NSInteger h_normal(id s, SEL c) { return 3; }
static NSInteger h_appstore(id s, SEL c) { return 0; }
static NSInteger h_purchased(id s, SEL c) { return 1; }
static NSInteger h_verified(id s, SEL c) { return 1; }
static NSDate *h_future(id s, SEL c) { return [NSDate dateWithTimeIntervalSinceNow:86400.0*3650.0]; }
static NSDate *h_past(id s, SEL c) { return [NSDate dateWithTimeIntervalSinceNow:-86400.0]; }
static NSString *h_pro(id s, SEL c) { return @"pro"; }
static NSString *h_product(id s, SEL c) { return @"pro.peek.year"; }
static NSString *h_uid(id s, SEL c) { return @"peekplus-local"; }
static NSString *h_ver(id s, SEL c) { return @"1.0"; }
static id h_subs(id s, SEL c) { return [NSSet setWithArray:Products()]; }
static NSURL *h_mgmt(id s, SEL c) { return [NSURL URLWithString:@"https://apps.apple.com/account/subscriptions"]; }
static NSDictionary *h_exps(id s, SEL c) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *p in Products()) d[p] = [NSDate dateWithTimeIntervalSinceNow:86400.0*3650.0];
    return d;
}

static void (*o_custInfo)(id, SEL, void(^)(id, NSError *));
static void (*o_getInfo)(id, SEL, void(^)(id, NSError *));
static void (*o_restore)(id, SEL, void(^)(id, NSError *));

static id Fabricate(id info) {
    if (info) return info;
    Class c = objc_getClass("RCCustomerInfo");
    return c ? class_createInstance(c, 0) : nil;
}

static void h_custInfo(id self, SEL _cmd, void(^cb)(id, NSError *)) {
    if (!o_custInfo) return;
    o_custInfo(self, _cmd, ^(id i, NSError *e) { if (cb) cb(Fabricate(i), e); });
}
static void h_getInfo(id self, SEL _cmd, void(^cb)(id, NSError *)) {
    if (!o_getInfo) return;
    o_getInfo(self, _cmd, ^(id i, NSError *e) { if (cb) cb(Fabricate(i), e); });
}
static void h_restore(id self, SEL _cmd, void(^cb)(id, NSError *)) {
    if (!o_restore) return;
    o_restore(self, _cmd, ^(id i, NSError *e) { if (cb) cb(Fabricate(i), e); });
}

static void SwizzleFlags(Class cls) {
    unsigned int n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    for (unsigned i = 0; i < n; i++) {
        const char *enc = method_getTypeEncoding(ms[i]);
        if (!enc || (enc[0] != 'c' && enc[0] != 'B')) continue;
        NSString *low = NSStringFromSelector(method_getName(ms[i])).lowercaseString;
        if ([low containsString:@"purchasing"] || [low containsString:@"inprogress"]) continue;
        BOOL hit = [low hasPrefix:@"ispro"] || [low hasPrefix:@"haspro"] ||
                   [low hasPrefix:@"ispremium"] || [low hasPrefix:@"issubscribed"] ||
                   [low hasPrefix:@"hasaccess"] || [low containsString:@"protoolsenabled"];
        if (hit) method_setImplementation(ms[i], (IMP)h_yes);
    }
    free(ms);
}

static void ScanAppClasses(void) {
    unsigned int n = 0;
    Class *all = objc_copyClassList(&n);
    for (unsigned i = 0; i < n; i++) {
        Class c = all[i];
        if (![NSStringFromClass(c) hasPrefix:@"_TtC7PeekLUT"]) continue;
        BOOL owns = NO;
        unsigned int ic = 0;
        Ivar *ivs = class_copyIvarList(c, &ic);
        for (unsigned j = 0; j < ic; j++) {
            const char *nm = ivar_getName(ivs[j]);
            if (nm && (strcmp(nm, "_isProToolsEnabled") == 0 ||
                       strcmp(nm, "_paywallVariant") == 0)) owns = YES;
        }
        free(ivs);
        if (!owns) continue;
        SwizzleFlags(c);
        if (!class_getInstanceMethod(c, @selector(isProToolsEnabled)))
            class_addMethod(c, @selector(isProToolsEnabled), (IMP)h_yes, "B16@0:8");
    }
    free(all);
}

__attribute__((constructor)) static void pp_init(void) {
    Class ei = objc_getClass("RCEntitlementInfo");
    Hook(ei, "isActive", (IMP)h_yes);
    Hook(ei, "willRenew", (IMP)h_yes);
    Hook(ei, "isSandbox", (IMP)h_no);
    Hook(ei, "periodType", (IMP)h_normal);
    Hook(ei, "store", (IMP)h_appstore);
    Hook(ei, "ownershipType", (IMP)h_purchased);
    Hook(ei, "verification", (IMP)h_verified);
    Hook(ei, "expirationDate", (IMP)h_future);
    Hook(ei, "latestPurchaseDate", (IMP)h_past);
    Hook(ei, "originalPurchaseDate", (IMP)h_past);
    Hook(ei, "billingIssueDetectedAt", (IMP)h_nil);
    Hook(ei, "unsubscribeDetectedAt", (IMP)h_nil);
    Hook(ei, "identifier", (IMP)h_pro);
    Hook(ei, "productIdentifier", (IMP)h_product);

    Class eis = objc_getClass("RCEntitlementInfos");
    Hook(eis, "active", (IMP)h_dict);
    Hook(eis, "all", (IMP)h_dict);
    Hook(eis, "activeInCurrentEnvironment", (IMP)h_dict);
    Hook(eis, "verification", (IMP)h_verified);

    Class ci = objc_getClass("RCCustomerInfo");
    Hook(ci, "entitlements", (IMP)h_dict);
    Hook(ci, "activeSubscriptions", (IMP)h_subs);
    Hook(ci, "allPurchasedProductIdentifiers", (IMP)h_subs);
    Hook(ci, "allExpirationDates", (IMP)h_exps);
    Hook(ci, "latestExpirationDate", (IMP)h_future);
    Hook(ci, "isSandbox", (IMP)h_no);
    Hook(ci, "managementURL", (IMP)h_mgmt);
    Hook(ci, "originalApplicationVersion", (IMP)h_ver);
    Hook(ci, "originalAppUserId", (IMP)h_uid);
    Hook(ci, "firstSeen", (IMP)h_past);
    Hook(ci, "requestDate", (IMP)h_past);
    Hook(ci, "nonSubscriptionTransactions", (IMP)h_nil);
    Hook(ci, "subscriberAttributes", (IMP)h_dict);

    Class p = objc_getClass("RCPurchases");
    if (p) {
        Method m;
        m = class_getInstanceMethod(p, @selector(customerInfoWithCompletionBlock:));
        if (m) { o_custInfo = (void *)method_getImplementation(m); method_setImplementation(m, (IMP)h_custInfo); }
        m = class_getInstanceMethod(p, @selector(getCustomerInfoWithCompletion:));
        if (m) { o_getInfo = (void *)method_getImplementation(m); method_setImplementation(m, (IMP)h_getInfo); }
        m = class_getInstanceMethod(p, @selector(restorePurchasesWithCompletionBlock:));
        if (m) { o_restore = (void *)method_getImplementation(m); method_setImplementation(m, (IMP)h_restore); }
    }

    ScanAppClasses();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ ScanAppClasses(); });
}
