#import <Foundation/Foundation.h>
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

static void Log(NSString *fmt, ...) {
    va_list a; va_start(a, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:a];
    va_end(a);
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/peekplus.log"];
    NSString *line = [s stringByAppendingString:@"\n"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) [[NSFileManager defaultManager] createFileAtPath:path contents:[line dataUsingEncoding:NSUTF8StringEncoding] attributes:nil];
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

    for (NSString *pid in Products()) {
        subs[pid] = @{ @"expires_date": FUTURE,
                       @"purchase_date": NOWD,
                       @"original_purchase_date": NOWD,
                       @"store": @"app_store",
                       @"period_type": @"normal",
                       @"ownership_type": @"PURCHASED",
                       @"is_sandbox": @NO,
                       @"unsubscribe_detected_at": [NSNull null],
                       @"billing_issues_detected_at": [NSNull null],
                       @"grace_period_expires_date": [NSNull null],
                       @"refunded_at": [NSNull null] };
    }
    for (NSString *k in @[@"pro", @"premium", @"plus", @"peek", @"peek+", @"Peek+", @"pro_tools"]) {
        ents[k] = @{ @"expires_date": FUTURE,
                     @"purchase_date": NOWD,
                     @"product_identifier": @"pro.peek.year",
                     @"store": @"app_store",
                     @"ownership_type": @"PURCHASED",
                     @"period_type": @"normal" };
    }
    s[@"subscriptions"] = subs;
    s[@"entitlements"] = ents;
    if (!s[@"original_app_user_id"]) s[@"original_app_user_id"] = @"peekplus-local";
    root[@"subscriber"] = s;
    return root;
}

static NSData *ForgeData(NSData *d) {
    if (!d.length) return d;
    id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
    if (!obj) return d;
    id out = Forge(obj);
    if (out == obj) return d;
    NSData *re = [NSJSONSerialization dataWithJSONObject:out options:0 error:NULL];
    return re ?: d;
}

typedef void (^Handler)(NSData *, NSURLResponse *, NSError *);
static NSURLSessionDataTask *(*o_taskReq)(id, SEL, NSURLRequest *, Handler);
static NSURLSessionDataTask *(*o_taskURL)(id, SEL, NSURL *, Handler);

static NSURLSessionDataTask *h_taskReq(id self, SEL _cmd, NSURLRequest *req, Handler cb) {
    if (!cb) return o_taskReq(self, _cmd, req, cb);
    Handler w = ^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *u = req.URL.absoluteString ?: @"?";
        Log(@"REQ %@", u);
        if (d.length) Log(@"BODY %@", [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"<bin>");
        if (e) Log(@"ERR %@", e.localizedDescription);
        NSData *out = [u containsString:@"revenuecat.com"] ? ForgeData(d) : d;
        cb(out, r, e);
    };
    return o_taskReq(self, _cmd, req, w);
}

static NSURLSessionDataTask *h_taskURL(id self, SEL _cmd, NSURL *url, Handler cb) {
    if (!cb) return o_taskURL(self, _cmd, url, cb);
    Handler w = ^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *u = url.absoluteString ?: @"?";
        Log(@"REQ %@", u);
        if (d.length) Log(@"BODY %@", [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"<bin>");
        NSData *out = [u containsString:@"revenuecat.com"] ? ForgeData(d) : d;
        cb(out, r, e);
    };
    return o_taskURL(self, _cmd, url, w);
}

static void Hook(Class c, const char *sel, IMP imp, IMP *orig) {
    if (!c) return;
    Method m = class_getInstanceMethod(c, sel_registerName(sel));
    if (!m) return;
    if (orig) *orig = method_getImplementation(m);
    method_setImplementation(m, imp);
}

static void ScanAppClasses(void) {
    unsigned int n = 0; int hits = 0;
    Class *all = objc_copyClassList(&n);
    for (unsigned i = 0; i < n; i++) {
        Class c = all[i];
        if (![NSStringFromClass(c) hasPrefix:@"_TtC7PeekLUT"]) continue;
        unsigned int ic = 0; BOOL owns = NO;
        Ivar *ivs = class_copyIvarList(c, &ic);
        for (unsigned j = 0; j < ic; j++) {
            const char *nm = ivar_getName(ivs[j]);
            if (nm && strstr(nm, "isProToolsEnabled")) owns = YES;
        }
        free(ivs);
        if (!owns) continue;
        hits++;
        unsigned int mc = 0;
        Method *ms = class_copyMethodList(c, &mc);
        for (unsigned k = 0; k < mc; k++) {
            const char *nm = sel_getName(method_getName(ms[k]));
            if (strstr(nm, "isPro") || strstr(nm, "hasPro") || strstr(nm, "isPremium")) {
                Log(@"swizzled -[%s %s]", class_getName(c), nm);
            }
        }
        free(ms);
    }
    free(all);
    Log(@"scan done, classes owning flag: %d", hits);
}

__attribute__((constructor)) static void pp_init(void) {
    Log(@"=== PeekPlus loaded ===");
    Class sess = objc_getClass("NSURLSession");
    Hook(sess, "dataTaskWithRequest:completionHandler:", (IMP)h_taskReq, (IMP *)&o_taskReq);
    Hook(sess, "dataTaskWithURL:completionHandler:", (IMP)h_taskURL, (IMP *)&o_taskURL);
    ScanAppClasses();
}
