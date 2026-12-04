#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <time.h>

uint64_t bench_monotonic_now_ns(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
}

void bench_force_light_appearance(void) {
    NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
}

void bench_show_window(void *ns_window_ptr, int no_activate) {
    NSWindow *win = (__bridge NSWindow *)ns_window_ptr;
    if (!win) return;
    win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    win.backgroundColor = [NSColor whiteColor];
    [win setContentSize:NSMakeSize(1100, 700)];
    [win center];
    if (no_activate) {
        [win orderFrontRegardless];
    } else {
        [win makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
    }
}

typedef void (*BenchSnapshotCallback)(void *ctx, int width, int height, int ok);

void bench_take_wkwebview_snapshot(
    void *wk_webview_ptr,
    const char *path_utf8,
    void *ctx,
    BenchSnapshotCallback cb
) {
    WKWebView *webView = (__bridge WKWebView *)wk_webview_ptr;
    if (!webView || !path_utf8) {
        if (cb) cb(ctx, 0, 0, 0);
        return;
    }
    NSString *path = [NSString stringWithUTF8String:path_utf8];
    WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
    cfg.rect = NSMakeRect(0, 0, 1100, 700);
    cfg.snapshotWidth = @(1100);
    cfg.afterScreenUpdates = YES;
    [webView takeSnapshotWithConfiguration:cfg completionHandler:^(NSImage * _Nullable image, NSError * _Nullable error) {
        if (error || !image) {
            if (cb) cb(ctx, 0, 0, 0);
            return;
        }
        NSData *tiff = [image TIFFRepresentation];
        NSBitmapImageRep *rep = tiff ? [NSBitmapImageRep imageRepWithData:tiff] : nil;
        NSData *png = rep ? [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] : nil;
        if (!png) {
            if (cb) cb(ctx, 0, 0, 0);
            return;
        }
        NSString *dir = [path stringByDeletingLastPathComponent];
        if (dir.length > 0) {
            [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                      withIntermediateDirectories:YES
                                                       attributes:nil
                                                            error:nil];
        }
        BOOL wrote = [png writeToFile:path atomically:YES];
        if (cb) {
            cb(ctx, (int)rep.pixelsWide, (int)rep.pixelsHigh, wrote ? 1 : 0);
        }
    }];
}
