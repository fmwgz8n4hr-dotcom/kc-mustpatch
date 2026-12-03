// KCMustPatch 0.3.0
// 0.2.1 的 NSObject KVC hook 误伤 UIKit，已删除。
// 现在只动：BOOL getter + 模型类上的 MJExtension/YYModel 字典入模型

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdarg.h>
#import <dispatch/dispatch.h>

static NSString *const kPrefsPath = @"/var/mobile/Library/Preferences/com.kc.mustpatch.plist";
static BOOL gDryRun = NO;
static BOOL gFullScan = NO;
static NSArray<NSString *> *gTargetClasses = nil;

static void kc_log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[KCMustPatch] %@", s);
    NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/kcmustpatch.log"];
    FILE *f = fopen(p.UTF8String, "a");
    if (f) { fprintf(f, "%s\n", s.UTF8String); fclose(f); }
}

static BOOL keyLooksMust(NSString *k) {
    if (![k isKindOfClass:NSString.class]) return NO;
    NSString *l = k.lowercaseString;
    return ([l containsString:@"must"] || [l containsString:@"require"]);
}

// 只管业务模型类，绝不碰 NSObject / UIKit
static BOOL classIsModel(id obj) {
    if (!obj) return NO;
    Class c = object_getClass(obj);
    if (!c) return NO;
    const char *cn = class_getName(c);
    if (!cn) return NO;
    for (NSString *t in gTargetClasses) {
        if (strcmp(cn, t.UTF8String) == 0) return YES;
    }
    static const char *keys[] = { "Order", "Level", "Car", "Receive",
                                  "Setting", "Dispatch", "Grab", NULL };
    for (int i = 0; keys[i]; i++) {
        if (strstr(cn, keys[i])) return YES;
    }
    return NO;
}

static id sanitizeDict(id v, id owner) {
    if (![v isKindOfClass:NSDictionary.class]) return v;
    if (!classIsModel(owner)) return v;
    NSDictionary *d = (NSDictionary *)v;
    NSMutableDictionary *m = [d mutableCopy];
    for (id k in d.allKeys) {
        if (!keyLooksMust(k)) continue;
        id val = d[k];
        if (![val isKindOfClass:NSNumber.class]) continue;   // 只改数字，字符串不动
        kc_log(@"dict[%@] %@ -> 0  owner=%@", k, val, NSStringFromClass(object_getClass(owner)));
        if (!gDryRun) m[k] = @(0);
    }
    return gDryRun ? v : m;
}

#pragma mark - BOOL getter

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
        kc_log(@"BOOL -[%s %s]", cn, sel);
        (*logged)++;
        if (gDryRun) continue;
        IMP no = imp_implementationWithBlock(^BOOL(id _s){ return NO; });
        method_setImplementation(ms[i], no);
        (*patched)++;
    }
    free(ms);
}

#pragma mark - 字典入模型

static void (*orig_mj_setKeyValues)(id, SEL, id);
static void kc_mj_setKeyValues(id self, SEL _cmd, id value) {
    orig_mj_setKeyValues(self, _cmd, sanitizeDict(value, self));
}
static void (*orig_yy_modelSetWithDictionary)(id, SEL, id);
static void kc_yy_modelSetWithDictionary(id self, SEL _cmd, id value) {
    orig_yy_modelSetWithDictionary(self, _cmd, sanitizeDict(value, self));
}

static void hookIfExists(Class cls, const char *selName, IMP newImp, void **orig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel_registerName(selName));
    if (!m) return;
    *orig = (void *)method_getImplementation(m);
    method_setImplementation(m, newImp);
    kc_log(@"hooked -[%s %s]", class_getName(cls), selName);
}

static void runScan(void) {
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
        gDryRun   = [prefs[@"dryRun"]   boolValue];
        gFullScan = [prefs[@"fullScan"] boolValue];
        NSArray *tc = prefs[@"targetClasses"];
        gTargetClasses = [tc isKindOfClass:NSArray.class] ? tc : @[];

        if (!orig_mj_setKeyValues) {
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
