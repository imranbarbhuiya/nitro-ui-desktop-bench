#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

static WKWebView *findWKWebView(NSView *root) {
    if ([root isKindOfClass:[WKWebView class]]) {
        return (WKWebView *)root;
    }
    for (NSView *sub in root.subviews) {
        WKWebView *found = findWKWebView(sub);
        if (found) return found;
    }
    return nil;
}

int eb_capture_front_wkwebview(const char *path_utf8, int *out_w, int *out_h) {
    if (!path_utf8) return 0;
    NSString *path = [NSString stringWithUTF8String:path_utf8];
    __block int ok = 0;
    __block int w = 0;
    __block int h = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    dispatch_async(dispatch_get_main_queue(), ^{
        WKWebView *wv = nil;
        for (NSWindow *win in NSApp.windows) {
            if (win.contentView) {
                wv = findWKWebView(win.contentView);
                if (wv) break;
            }
        }
        if (!wv) {
            dispatch_semaphore_signal(sem);
            return;
        }
        WKSnapshotConfiguration *cfg = [[WKSnapshotConfiguration alloc] init];
        cfg.rect = NSMakeRect(0, 0, 1100, 700);
        cfg.snapshotWidth = @(1100);
        cfg.afterScreenUpdates = YES;
        [wv takeSnapshotWithConfiguration:cfg completionHandler:^(NSImage * _Nullable img, NSError * _Nullable err) {
            if (!err && img) {
                NSData *tiff = [img TIFFRepresentation];
                NSBitmapImageRep *rep = tiff ? [NSBitmapImageRep imageRepWithData:tiff] : nil;
                NSData *png = rep ? [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] : nil;
                if (png) {
                    NSString *dir = [path stringByDeletingLastPathComponent];
                    if (dir.length > 0) {
                        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                                  withIntermediateDirectories:YES
                                                                   attributes:nil
                                                                        error:nil];
                    }
                    if ([png writeToFile:path atomically:YES]) {
                        ok = 1;
                        w = (int)rep.pixelsWide;
                        h = (int)rep.pixelsHigh;
                    }
                }
            }
            dispatch_semaphore_signal(sem);
        }];
    });

    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)));
    if (ok) {
        if (out_w) *out_w = w;
        if (out_h) *out_h = h;
    }
    return ok;
}
