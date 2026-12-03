// KCMustPatch 0.4.0
// 回到 0.1.0 的行为（只压 BOOL getter），只多了一件事：把日志写进 App 沙盒
// 0.2/0.3 里所有字典入口的 hook 全部移除

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdarg.h>
#import <dispatch/dispatch.h>

static NSString *const kPrefsPath = @"/var/mobile/Library/Preferences/com.kc.mustpatch.plist";
static BOOL gDryRun = NO;
static BOOL gFullScan = NO;

static void kc_log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[KCMustPatch] %@", s);
    NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/kcmustpatch.log"];
    FILE *f = fopen(p.UTF8String, "a");
    if (f) { fprintf(f, "%s\n", s.UTF8String); fclose(f); }
}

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

static void runScan(void) {
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
        gDryRun   = [prefs[@"dryRun"]   boolValue];
        gFullScan = [prefs[@"fullScan"] boolValue];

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
