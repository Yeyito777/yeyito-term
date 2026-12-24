// the C st's pasteboard code beside cbang's paste_mac.m, on a pasteboard of our own
#include "macos/pasteboard5522.m"
NSData *mac_paste(NSPasteboard *pb, const char *mime);
void macos_pty_resume_paste(void (^b)(void)) { }
int clip5522_base64(const unsigned char *p, size_t n, char **o) { return 0; }
void clip5522_status(Clip5522Write w, void *c, const char *s, int p, const char *pw) { }
void clip5522_data(Clip5522Write w, void *c, const char *m, const unsigned char *d, size_t n, const char *pw) { }
static int bad, cases;
static void check(const char *name, NSPasteboard *pb) {
    STPasteboard5522 *st = [[STPasteboard5522 alloc] initWithPasteboard:pb writer:NULL context:NULL];
    NSArray *want = [st availableMIMETypes];
    NSMutableArray *got = [NSMutableArray array];
    NSString *list = [[NSString alloc] initWithData:mac_paste(pb, "") encoding:NSUTF8StringEncoding];
    for (NSString *t in [list componentsSeparatedByString:@"\n"])
        if ([@[@"image/png",@"image/jpeg",@"image/gif",@"image/webp",@"text/plain"] containsObject:t]) [got addObject:t];
    printf("%-22s C: %s | ours: %s", name, [want componentsJoinedByString:@" "].UTF8String, [list stringByReplacingOccurrencesOfString:@"\n" withString:@" "].UTF8String);
    cases++;
    if (![[NSSet setWithArray:want] isEqualToSet:[NSSet setWithArray:got]]) { bad++; printf("  <<< LIST DIFFERS"); }
    for (NSString *t in @[@"image/png",@"image/jpeg",@"image/gif",@"image/webp",@"text/plain"]) {
        STPastePayload p = [st payloadForMIME:t file:[st fileImage]];
        NSData *a = p ? p() : nil, *b = mac_paste(pb, t.UTF8String);
        if (a.length || b.length) printf(" %s:%zu/%zu", t.UTF8String, (size_t)a.length, (size_t)b.length);
        if ((a.length || b.length) && ![a isEqualToData:b]) { bad++; printf(" <<< BYTES DIFFER"); }
    }
    printf("\n");
}
static NSData *picture(int w, int h, NSString *uti, int alpha, int turned, int noisy) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, alpha ? kCGImageAlphaPremultipliedLast : kCGImageAlphaNoneSkipLast);
    if (noisy) { unsigned char *p = CGBitmapContextGetData(c); size_t n = CGBitmapContextGetBytesPerRow(c) * h; for (size_t i = 0; i < n; i++) p[i] = alpha && i % 4 == 3 ? 255 : arc4random_uniform(alpha ? 256 : 256); }
    else { CGContextSetRGBFillColor(c, 1, .5, 0, alpha ? .5 : 1); CGContextFillRect(c, CGRectMake(w/4, h/4, w/2, h/3)); }
    CGImageRef i = CGBitmapContextCreateImage(c);
    NSMutableData *d = [NSMutableData data];
    CGImageDestinationRef to = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)d, (__bridge CFStringRef)uti, 1, NULL);
    CGImageDestinationAddImage(to, i, (__bridge CFDictionaryRef)@{ (__bridge NSString *)kCGImagePropertyOrientation: @(turned) });
    if (!CGImageDestinationFinalize(to)) d = nil;
    return d;
}
int main(void) { @autoreleasepool {
    NSPasteboard *pb = [NSPasteboard pasteboardWithName:@"cbang-paste-test"];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cbang-paste"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    #define PUT(uti, d) [pb setData:(d) forType:(uti)]
    [pb clearContents]; check("empty", pb);
    [pb clearContents]; [pb setString:@"héllo ✓" forType:NSPasteboardTypeString]; check("text", pb);
    [pb clearContents]; PUT(@"public.png", picture(40, 30, @"public.png", 1, 1, 0)); check("png", pb);
    [pb clearContents]; PUT(@"public.tiff", picture(40, 30, @"public.tiff", 1, 1, 0)); check("tiff alone", pb);
    [pb clearContents]; PUT(@"public.jpeg", picture(40, 30, @"public.jpeg", 0, 1, 0)); check("jpeg", pb);
    [pb clearContents]; PUT(@"com.compuserve.gif", picture(40, 30, @"com.compuserve.gif", 0, 1, 0)); [pb setString:@"alt" forType:NSPasteboardTypeString]; check("gif and text", pb);
    [pb clearContents]; PUT(@"public.webp", [@"RIFFxxxxWEBP" dataUsingEncoding:4]); check("public.webp", pb);
    [pb clearContents]; PUT(@"org.webmproject.webp", [@"RIFFyyyyWEBP" dataUsingEncoding:4]); check("webmproject.webp", pb);
    struct { const char *name; NSString *uti; int w, h, alpha, turned, noisy; } f[] = {
        { "small.png", @"public.png", 200, 100, 1, 1, 0 }, { "small.jpg", @"public.jpeg", 200, 100, 0, 1, 0 }, { "turned.jpg", @"public.jpeg", 300, 100, 0, 6, 0 },
        { "wide.png", @"public.png", 9000, 20, 0, 1, 0 }, { "noise.png", @"public.png", 1600, 1200, 0, 1, 1 }, { "noise-alpha.png", @"public.png", 1600, 1200, 1, 1, 1 },
        { "photo.heic", @"public.heic", 800, 600, 0, 1, 0 }, { "scan.tiff", @"public.tiff", 500, 700, 0, 1, 0 }, { "move.gif", @"com.compuserve.gif", 50, 50, 0, 1, 0 },
        { "lies.png", @"public.jpeg", 60, 60, 0, 1, 0 },
    };
    NSMutableArray *urls = [NSMutableArray array];
    for (int i = 0; i < 10; i++) {
        NSString *path = [dir stringByAppendingPathComponent:@(f[i].name)];
        NSData *d = picture(f[i].w, f[i].h, f[i].uti, f[i].alpha, f[i].turned, f[i].noisy);
        if (!d) { printf("cannot make %s\n", f[i].name); continue; }
        [d writeToFile:path atomically:YES];
        NSURL *u = [NSURL fileURLWithPath:path]; [urls addObject:u];
        [pb clearContents]; [pb writeObjects:@[u]]; check(f[i].name, pb);
    }
    NSString *t = [dir stringByAppendingPathComponent:@"note.txt"], *b = [dir stringByAppendingPathComponent:@"broken.png"];
    [@"words" writeToFile:t atomically:YES encoding:4 error:NULL]; [@"not a png" writeToFile:b atomically:YES encoding:4 error:NULL];
    [pb clearContents]; [pb writeObjects:@[[NSURL fileURLWithPath:t]]]; check("text file", pb);
    [pb clearContents]; [pb writeObjects:@[[NSURL fileURLWithPath:b]]]; check("broken.png", pb);
    [pb clearContents]; [pb writeObjects:@[urls[0], urls[1]]]; check("two pictures", pb);
    [pb clearContents]; [pb writeObjects:@[[NSURL fileURLWithPath:t], [NSURL fileURLWithPath:b]]]; check("text and broken", pb);
    [pb clearContents]; [pb writeObjects:@[[NSURL fileURLWithPath:t], [NSURL fileURLWithPath:t]]]; check("two texts", pb);
    [pb releaseGlobally];
    printf("%d cases, %d bad\n", cases, bad);
    return bad != 0;
} }
