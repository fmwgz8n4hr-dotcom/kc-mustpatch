// KCMustPatch 0.2.0 —— 把「必接」类字段在客户端压成 false
// 新增：KVC / MJExtension / YYModel 三条字典→模型通路的拦截 + 文件日志

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdarg.h>
#import <dispatch/dispatch.h>

static NSString *const kPrefsPath = @"/var/mobile/Library/Preferences/com.kc.mustpatch.plist";
static NSString *const kLogName   = @"kcmustpatch.log";
static BOOL gDryRun = NO;
static BOOL gFullScan = NO;

static void kc_log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[KCMustPatch] %@", s);
    NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:
                   [@"Documents" stringByAppendingPathComponent:kLogName]];
    FILE *f = fopen(p.UTF8String, "a");
    if (f) { fprintf(f, "%s\n", s.UTF8String); fclose(f); }
}

static BOOL keyLooksMust(NSString *k) {
    if (![k isKindOfClass:NSString.class]) return NO;
    NSString *l = k.lowercaseString;
    return ([l containsString:@"must"] || [l containsString:@"require"]
            || [l isEqualToString:@"force"] || [l hasSuffix:@"_force"]);
}

static id sanitizeDict(id v) {
    if (![v isKindOfClass:NSDictionary.class]) return v;
    NSMutableDictionary *m = [v mutableCopy];
    for (id k in v.allKeys) {
        if (keyLooksMust(k)) {
            kc_log(@"dict[%@] %@ -> 0", k, v[k]);
            if (!gDryRun) m[k] = @(0);
        }
    }
    return gDryRun ? v : m;
}

#pragma mark - 1. BOOL getter

static BOOL selShouldPatch(const char *sel) {
    if (!sel) return NO;
    if (strcmp(sel, "isMustType") == 0) return YES;
    static const char *keys[] = { "Must", "must", "Require", "require",
                                  "Force", "force", "Compulsory", NULL };
    for (int i = 0; keys[i]; i++) if (strstr(sel, keys[i])) return YES;
    return NO;
}
static BOOL isBoolGetter(const char *sel, const char *types) {
    if (!sel || !types) return NO;
    if (strncmp(sel, "set", 3) == 0) return NO;
    if (sel[0] == '_') return NO;
    return (types[0] == 'B' || types[0] == 'c');
}
static BOOL classLooksRelevant(const char *n) {
    if (gFullScan) return YES;
    static const char *keys[] = { "Order", "Setting", "Receive", "Level",
                                  "Dispatch", "Car", "Driver", "Grab", NULL };
    for (int i = 0; keys[i]; i++) if (strstr(n, keys[i])) return YES;
    return NO;
}
static void patchOneClass(Class cls, int *patched, int *logged) {
    unsigned int count = 0;
    Method *ms = class_copyMethodList(cls, &count);
    if (!ms) return;
    const char *cn = class_getName(cls);
    for (unsigned i = 0; i < count; i++) {
        const char *sel = sel_getName(method_getName(ms[i]));
        const char *t   = method_getTypeEncoding(ms[i]);
        if (!selShouldPatch(sel) || !isBoolGetter(sel, t)) continue;
        kc_log(@"BOOL -[%s %s] %s", cn, sel, t);
        (*logged)++;
        if (gDryRun) continue;
        IMP no = imp_implementationWithBlock(^BOOL(id _s){ return NO; });
        method_setImplementation(ms[i], no);
        (*patched)++;
    }
    free(ms);
}

#pragma mark - 2. KVC

static void (*orig_setValue_forKey)(id, SEL, id, NSString *);
static void kc_setValue_forKey(id self, SEL _cmd, id value, NSString *key) {
    if (keyLooksMust(key)) {
        kc_log(@"KVC %@.%@ = %@ -> 0", object_getClass(self), key, value);
        if (!gDryRun) value = @(NO);
    }
    orig_setValue_forKey(self, _cmd, value, key);
}

static void (*orig_setValuesForKeysWithDictionary)(id, SEL, NSDictionary *);
static void kc_setValuesForKeysWithDictionary(id self, SEL _cmd, NSDictionary *dict) {
    orig_setValuesForKeysWithDictionary(self, _cmd, sanitizeDict(dict));
}

#pragma mark - 3. MJExtension / YYModel

static void (*orig_mj_setKeyValues)(id, SEL, id);
static void kc_mj_setKeyValues(id self, SEL _cmd, id value) {
    orig_mj_setKeyValues(self, _cmd, sanitizeDict(value));
}

static void (*orig_yy_modelSetWithDictionary)(id, SEL, id);
static void kc_yy_modelSetWithDictionary(id self, SEL _cmd, id value) {
    orig_yy_modelSetWithDictionary(self, _cmd, sanitizeDict(value));
}

static void hookIfExists(Class cls, const char *selName, IMP newImp, void **orig) {
    if (!cls) return;
    SEL s = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, s);
    if (!m) return;
    *orig = (void *)method_getImplementation(m);
    method_setImplementation(m, newImp);
    kc_log(@"hooked -[%s %s]", class_getName(cls), selName);
}

#pragma mark - 入口

static void runScan(void) {
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
        gDryRun   = [prefs[@"dryRun"]   boolValue];
        gFullScan = [prefs[@"fullScan"] boolValue];

        if (!orig_setValue_forKey) {
            hookIfExists(objc_getClass("NSObject"), "setValue:forKey:",
                         (IMP)kc_setValue_forKey, (void **)&orig_setValue_forKey);
            hookIfExists(objc_getClass("NSObject"), "setValuesForKeysWithDictionary:",
                         (IMP)kc_setValuesForKeysWithDictionary,
                         (void **)&orig_setValuesForKeysWithDictionary);
            hookIfExists(objc_getClass("NSObject"), "mj_setKeyValues:",
                         (IMP)kc_mj_setKeyValues, (void **)&orig_mj_setKeyValues);
            hookIfExists(objc_getClass("NSObject"), "yy_modelSetWithDictionary:",
                         (IMP)kc_yy_modelSetWithDictionary,
                         (void **)&orig_yy_modelSetWithDictionary);
        }

        unsigned int total = 0;
        Class *cs = objc_copyClassList(&total);
        int scanned = 0, patched = 0, logged = 0;
        for (unsigned i = 0; i < total; i++) {
            const char *cn = class_getName(cs[i]);
            if (!cn || !classLooksRelevant(cn)) continue;
            scanned++;
            patchOneClass(cs[i], &patched, &logged);
        }
        free(cs);
        kc_log(@"scan classes=%u scanned=%d hits=%d patched=%d dryRun=%d",
               total, scanned, logged, patched, gDryRun);
    }
}

__attribute__((constructor))
static void kc_init(void) {
    @autoreleasepool {
        kc_log(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
        static const double d[] = { 1.5, 6.0, 15.0 };
        for (int i = 0; i < 3; i++) {
            double v = d[i];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(v * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ runScan(); });
        }
    }
}
