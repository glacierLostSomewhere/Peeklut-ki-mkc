#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSArray *Products(void) {
    static NSArray *p; static dispatch_once_t t;
    dispatch_once(&t, ^{
        p = @[@"pro.peek.year", @"pro.peek.monthly", @"pro.peek.week",
              @"pro.peek.monthly.1", @"pro.peek.week.1"];
    });
    return p;
}

static NSString *const FUTURE = @"2099-01-01T00:00:00Z";
static NSString *const NOWD   = @"2026-01-01T00:00:00Z";
static int gHooks = 0;
static int gRC = 0;

static NSString *LogPath(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/peekplus.log"];
}

static void Log(NSString *fmt, ...) {
    va_list a; va_start(a, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:a];
    va_end(a);
    NSString *p = LogPath();
    NSString *line = [s stringByAppendingString:@"\n"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!fh) [[NSFileManager defaultManager] createFileAtPath:p
        contents:[line dataUsingEncoding:NSUTF8StringEncoding] attributes:nil];
    else { [fh seekToEndOfFile]; [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; [fh closeFile]; }
}

static id Forge(id obj) {
    if (![obj isKindOfClass:[NSDictionary class]]) return obj;
    NSMutableDictionary *root = [obj mutableCopy];
    id sub = root[@"subscriber"];
    if (![sub isKindOfClass:[NSDictionary class]]) return obj;
    NSMutableDictionary *s = [sub mutableCopy];
    NSMutableDictionary *ents = [s[@"entitlements"] isKindOfClass:[NSDictionary class]]
        ? [s[@"entitlements"] mutableCopy] : [NSMutableDictionary dictionary];
    NSMutableDictionary *subs = [s[@"subscriptions"] isKindOfClass:[NSDictionary class]]
        ? [s[@"subscriptions"] mutableCopy] : [NSMutableDictionary dictionary];
    for (NSString *pid in Products())
        subs[pid] = @{ @"expires_date": FUTURE, @"purchase_date": NOWD,
                       @"original_purchase_date": NOWD, @"store": @"app_store",
                       @"period_type": @"normal", @"ownership_type": @"PURCHASED",
                       @"is_sandbox": @NO, @"unsubscribe_detected_at": [NSNull null],
                       @"billing_issues_detected_at": [NSNull null],
                       @"grace_period_expires_date": [NSNull null],
                       @"refunded_at": [NSNull null] };
    for (NSString *k in @[@"pro", @"premium", @"plus", @"peek", @"peek+", @"Peek+", @"pro_tools"])
        ents[k] = @{ @"expires_date": FUTURE, @"purchase_date": NOWD,
                     @"product_identifier": @"pro.peek.year", @"store": @"app_store",
                     @"ownership_type": @"PURCHASED", @"period_type": @"normal" };
    s[@"subscriptions"] = subs;
    s[@"entitlements"] = ents;
    if (!s[@"original_app_user_id"]) s[@"original_app_user_id"] = @"peekplus-local";
    root[@"subscriber"] = s;
    return root;
}

static NSData *ForgeData(NSData *d) {
    if (!d.length) return d;
    id o = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
    if (!o) return d;
    id out = Forge(o);
    if (out == o) return d;
    NSData *re = [NSJSONSerialization dataWithJSONObject:out options:0 error:NULL];
    return re ?: d;
}

typedef void (^Handler)(NSData *, NSURLResponse *, NSError *);
static NSURLSessionDataTask *(*o_taskReq)(id, SEL, NSURLRequest *, Handler);

static NSURLSessionDataTask *h_taskReq(id self, SEL _cmd, NSURLRequest *req, Handler cb) {
    if (!cb) return o_taskReq(self, _cmd, req, cb);
    Handler w = ^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *u = req.URL.absoluteString ?: @"?";
        Log(@"REQ %@", u);
        if (d.length) Log(@"BODY %@", [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"<bin>");
        NSData *out = [u containsString:@"revenuecat.com"] ? ForgeData(d) : d;
        cb(out, r, e);
    };
    return o_taskReq(self, _cmd, req, w);
}

static BOOL (*o_sendAction)(id, SEL, SEL, id, id, UIEvent *);
static BOOL h_sendAction(id self, SEL _cmd, SEL action, id target, id sender, UIEvent *e) {
    Log(@"TAP %@ -> %@", NSStringFromSelector(action), NSStringFromClass([target class]));
    return o_sendAction(self, _cmd, action, target, sender, e);
}

static void Hook(Class c, const char *sel, IMP imp, IMP *orig) {
    if (!c) return;
    Method m = class_getInstanceMethod(c, sel_registerName(sel));
    if (!m) return;
    if (orig) *orig = method_getImplementation(m);
    method_setImplementation(m, imp);
    gHooks++;
}

__attribute__((constructor)) static void pp_init(void) {
    Log(@"=== loaded ===");
    Hook(objc_getClass("NSURLSession"), "dataTaskWithRequest:completionHandler:", (IMP)h_taskReq, (IMP *)&o_taskReq);
    Hook(objc_getClass("UIApplication"), "sendAction:to:from:forEvent:", (IMP)h_sendAction, (IMP *)&o_sendAction);
    if (objc_getClass("RCPurchases")) gRC = 1;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NSString *msg = [NSString stringWithFormat:
            @"Loaded.\nHooks installed: %d\nRevenueCat classes: %d\nLog: %@",
            gHooks, gRC,
            [[NSFileManager defaultManager] fileExistsAtPath:LogPath()] ? @"written to Documents" : @"NOT written"];
        UIViewController *vc = UIApplication.sharedApplication.keyWindow.rootViewController;
        while (vc.presentedViewController) vc = vc.presentedViewController;
        if (!vc) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"PeekPlus"
            message:msg preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    });
}
