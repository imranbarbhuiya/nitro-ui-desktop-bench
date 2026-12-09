#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <time.h>

// Same in-process capture as apps/gpui: keep the last CAMetalDrawable the window acquired, with
// framebufferOnly off so its texture can be read back. Installed only in BENCH_MODE=screenshot.
static id<CAMetalDrawable> g_lastDrawable = nil;
static IMP g_origNextDrawable = NULL;

static id<CAMetalDrawable> swizzled_nextDrawable(CAMetalLayer *self, SEL _cmd) {
    self.framebufferOnly = NO;
    id<CAMetalDrawable> (*fn)(id, SEL) = (id<CAMetalDrawable> (*)(id, SEL))g_origNextDrawable;
    id<CAMetalDrawable> drawable = fn(self, _cmd);
    if (drawable != nil) {
        g_lastDrawable = drawable;
    }
    return drawable;
}

uint64_t bench_monotonic_now_ns(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
}

void bench_force_light_appearance(void) {
    NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    for (NSWindow *win in NSApp.windows) {
        win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    }
}

void bench_order_windows_front_no_activate(void) {
    for (NSWindow *win in NSApp.windows) {
        [win orderFrontRegardless];
    }
}

int bench_is_any_window_occluded(void) {
    NSArray<NSWindow *> *wins = NSApp.windows;
    if (wins.count == 0) return 1;
    for (NSWindow *win in wins) {
        if ((win.occlusionState & NSWindowOcclusionStateVisible) != 0) {
            return 0;
        }
    }
    return 1;
}

void bench_install_metal_capture_hook(void) {
    if (g_origNextDrawable != NULL) return;
    Method m = class_getInstanceMethod([CAMetalLayer class], @selector(nextDrawable));
    if (!m) return;
    g_origNextDrawable = method_setImplementation(m, (IMP)swizzled_nextDrawable);
}

int bench_save_last_metal_drawable_png(const char *path_utf8, int *out_w, int *out_h) {
    if (!path_utf8 || g_lastDrawable == nil) return 0;
    id<MTLTexture> src = g_lastDrawable.texture;
    if (!src) return 0;
    NSUInteger w = src.width;
    NSUInteger h = src.height;
    if (w == 0 || h == 0) return 0;

    BOOL bgra;
    switch (src.pixelFormat) {
        case MTLPixelFormatBGRA8Unorm:
        case MTLPixelFormatBGRA8Unorm_sRGB:
            bgra = YES;
            break;
        case MTLPixelFormatRGBA8Unorm:
        case MTLPixelFormatRGBA8Unorm_sRGB:
            bgra = NO;
            break;
        default:
            fprintf(stderr, "bench: unsupported drawable pixel format %lu\n", (unsigned long)src.pixelFormat);
            return 0;
    }

    id<MTLDevice> device = src.device;
    id<MTLTexture> readable = src;
    if (src.storageMode == MTLStorageModePrivate) {
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:src.pixelFormat
                                                                                        width:w
                                                                                       height:h
                                                                                    mipmapped:NO];
        desc.storageMode = MTLStorageModeShared;
        desc.usage = MTLTextureUsageShaderRead;
        readable = [device newTextureWithDescriptor:desc];
        id<MTLCommandQueue> queue = [device newCommandQueue];
        id<MTLCommandBuffer> cmd = [queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
        [blit copyFromTexture:src
                  sourceSlice:0
                  sourceLevel:0
                 sourceOrigin:MTLOriginMake(0, 0, 0)
                   sourceSize:MTLSizeMake(w, h, 1)
                    toTexture:readable
             destinationSlice:0
             destinationLevel:0
            destinationOrigin:MTLOriginMake(0, 0, 0)];
        [blit endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
    }

    NSUInteger bpr = w * 4;
    NSMutableData *pixels = [NSMutableData dataWithLength:bpr * h];
    [readable getBytes:pixels.mutableBytes
           bytesPerRow:bpr
            fromRegion:MTLRegionMake2D(0, 0, w, h)
           mipmapLevel:0];

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:(NSInteger)w
                      pixelsHigh:(NSInteger)h
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:(NSInteger)bpr
                    bitsPerPixel:32];
    if (!rep) return 0;

    const uint8_t *inPx = (const uint8_t *)pixels.bytes;
    uint8_t *outPx = rep.bitmapData;
    NSUInteger count = w * h;
    for (NSUInteger i = 0; i < count; i++) {
        NSUInteger off = i * 4;
        outPx[off + 0] = inPx[off + (bgra ? 2 : 0)]; // R
        outPx[off + 1] = inPx[off + 1];              // G
        outPx[off + 2] = inPx[off + (bgra ? 0 : 2)]; // B
        outPx[off + 3] = 255;                        // opaque window
    }

    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!png) return 0;
    NSString *path = [NSString stringWithUTF8String:path_utf8];
    NSString *dir = [path stringByDeletingLastPathComponent];
    if (dir.length > 0) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
    BOOL ok = [png writeToFile:path atomically:YES];
    if (ok) {
        if (out_w) *out_w = (int)w;
        if (out_h) *out_h = (int)h;
    }
    g_lastDrawable = nil;
    return ok ? 1 : 0;
}
