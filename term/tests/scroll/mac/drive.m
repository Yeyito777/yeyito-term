// Turns the wheel and presses keys in the C st's own window, from inside: its
// view's scrollWheel: and keyDown: are called as macOS calls them. Nothing
// goes through the system, so no other window can get any of it.
//   clang -dynamiclib -fobjc-arc -framework AppKit drive.m -o drive.dylib
//   DYLD_INSERT_LIBRARIES=drive.dylib DRIVE=FILE st ...
// FILE: "MS what" a line, what being up, down, pgup or pgdn, MS after FILE.go is there.
#import <AppKit/AppKit.h>
static NSView *view(NSView *v) {
	if ([v isKindOfClass:NSClassFromString(@"MTKView")]) return v;
	for (NSView *s in v.subviews) { NSView *f = view(s); if (f) return f; }
	return nil;
}
static void act(NSString *what) {
	for (NSWindow *w in NSApp.windows) {
		NSView *v = view(w.contentView);
		if (!v) continue;
		if ([what hasPrefix:@"pg"]) {
			BOOL up = [what isEqual:@"pgup"];
			unichar c = up ? NSPageUpFunctionKey : NSPageDownFunctionKey;
			NSString *s = [NSString stringWithCharacters:&c length:1];
			for (int t = 0; t < 2; t++) {
				NSEvent *e = [NSEvent keyEventWithType:t ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint
				    modifierFlags:NSEventModifierFlagShift | NSEventModifierFlagFunction timestamp:NSProcessInfo.processInfo.systemUptime
				    windowNumber:w.windowNumber context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:up ? 116 : 121];
				t ? [v keyUp:e] : [v keyDown:e];
			}
		} else {
			CGEventRef c = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, [what isEqual:@"up"] ? 1 : -1);
			[v scrollWheel:[NSEvent eventWithCGEvent:c]];
			CFRelease(c);
		}
		return;
	}
}
__attribute__((constructor)) static void begin(void) {
	const char *f = getenv("DRIVE");
	if (!f) return;
	NSString *file = @(f);
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
		for (int i = 0; i < 6000 && access([file stringByAppendingString:@".go"].fileSystemRepresentation, F_OK); i++) usleep(10000);
		dispatch_time_t t0 = dispatch_time(DISPATCH_TIME_NOW, 0);
		for (NSString *l in [[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"]) {
			NSArray *p = [l componentsSeparatedByString:@" "];
			if (p.count == 2) dispatch_after(dispatch_time(t0, [p[0] doubleValue] * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ act(p[1]); });
		}
	});
}
