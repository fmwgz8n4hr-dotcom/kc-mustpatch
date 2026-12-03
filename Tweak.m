// KCMustPatch —— 曹操司机；纯 ObjC，不依赖 Logos

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdbool.h>
#import <dispatch/dispatch.h>

#define LOG(fmt, ...) NSLog(@"[KCMustPatch] " fmt, ##__VA_ARGS__)

static NSString *const kPrefsPath = @"/var/mobile/Library/Preferences/com.kc.mustpatch.plist";
static BOOL gDryRun = NO;
static BOOL gFullScan = NO;

static const double kDelays[] = { 1.5, 6.0, 15.0 };

static BOOL selShouldPatch(const char *sel) {
    if (!sel) return NO;
    if (strcmp(sel, "isMustType") == 0) return YES;
    static const char *keys[] = { "Must", "must", "Require", "require",
                                  "Force", "force", "Compulsory", "compulsory", NULL };
    for (int i = 0; keys[i]; i++) if (strstr(sel, keys[i])) return YES;
    return NO;
}

static BOOL isBoolGetter(const char *sel, const char *types) {
    if (!sel || !types) return NO;
    if (strncmp(sel, "set", 3) == 0) return NO;
    if (sel[0] == '_') return NO;
    return (types[0] == 'B' || types[0] == 'c');
}

static BOOL classLooksRelevant(const char *name) {
    if (gFullScan) return YES;
    static const char *keys[] = { "Order", "Setting", "Receive", "Level",
                                  "Dispatch", "Car", "Driver", "Grab", NULL };
    for (int i = 0; keys[i]; i++) if (strstr(name, keys[i])) return YES;
    return NO;
}

static void patchOneClass(Class cls, int *patched, int *logged) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (!methods) return;
    const char *clsName = class_getName(cls);
    for (unsigned i = 0; i < count; i++) {
        const char *sel  = sel_getName(method_getName(methods[i]));
        const char *type = method_getTypeEncoding(methods[i]);
        if (!selShouldPatch(sel)) continue;
        if (!isBoolGetter(sel, type)) continue;
        LOG(@"hit  -[%s %s]  types=%s", clsName, sel, type);
        (*logged)++;
        if (gDryRun) continue;
        IMP noIMP = imp_implementationWithBlock(^BOOL(id _self) { return NO; });
        method_setImplementation(methods[i], noIMP);
        (*patched)++;
    }
    free(methods);
}

static void runScan(NSString *tag) {
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
        gDryRun   = [prefs[@"dryRun"]   boolValue];
        gFullScan = [prefs[@"fullScan"] boolValue];

        unsigned int total = 0;
        Class *classes = objc_copyClassList(&total);
        int scanned = 0, patched = 0, logged = 0;
        for (unsigned i = 0; i < total; i++) {
            const char *cn = class_getName(classes[i]);
            if (!cn || !classLooksRelevant(cn)) continue;
            scanned++;
            patchOneClass(classes[i], &patched, &logged);
        }
        free(classes);
        LOG(@"scan[%@] classes=%u scanned=%d hits=%d patched=%d dryRun=%d fullScan=%d",
            tag, total, scanned, logged, patched, gDryRun, gFullScan);
    }
}

__attribute__((constructor))
static void kc_init(void) {
    @autoreleasepool {
        LOG(@"loaded into %@", [[NSBundle mainBundle] bundleIdentifier]);
        for (int i = 0; i < 3; i++) {
            double d = kDelays[i];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                runScan([NSString stringWithFormat:@"t=%.1fs", d]);
            });
        }
    }
}
