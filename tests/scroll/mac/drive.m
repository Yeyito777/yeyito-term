// Turns the wheel, presses keys and swipes in the C st's own window, from inside:
// its view's scrollWheel: and keyDown: are called as macOS calls them. Nothing
// goes through the system, so no other window can get any of it. In cbang's
// window it swipes and turns the wheel, through the program's own queue of events.
//   clang -dynamiclib -fobjc-arc -framework AppKit drive.m -o drive.dylib
//   DYLD_INSERT_LIBRARIES=drive.dylib DRIVE=FILE st ...
// FILE: "MS what" a line, what being up, down, pgup, pgdn or a trackpad's
// pad POINTS PHASE MOMENTUM (the phases of CGEvent), MS after FILE.go is there.
// FILE.given gets when each was given, on CLOCK_MONOTONIC in ms, and the line.
#import <AppKit/AppKit.h>
#include <mach/mach_time.h>
static NSView *view(NSView *v) {
	if ([v isKindOfClass:NSClassFromString(@"MTKView")]) return v;
	for (NSView *s in v.subviews) { NSView *f = view(s); if (f) return f; }
	return nil;
}
static void swipe(NSArray<NSString *> *p, NSWindow *w, NSView *v) {
	BOOL pad = p.count == 5;
	CGEventRef c = pad ? CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, p[2].intValue)
	    : CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, [p[1] isEqual:@"up"] ? 1 : -1);
	CGEventSetIntegerValueField(c, 51, w.windowNumber);	// which window it is for
	CGEventSetIntegerValueField(c, 91, w.windowNumber);
	CGEventSetIntegerValueField(c, 92, w.windowNumber);
	if (pad) {
		CGEventSetIntegerValueField(c, kCGScrollWheelEventIsContinuous, 1);
		CGEventSetIntegerValueField(c, kCGScrollWheelEventScrollPhase, p[3].intValue);
		CGEventSetIntegerValueField(c, kCGScrollWheelEventMomentumPhase, p[4].intValue);
	}
	NSEvent *e = [NSEvent eventWithCGEvent:c];
	if (v) [v scrollWheel:e]; else [NSApp postEvent:e atStart:NO];
	CFRelease(c);
}
static void act(NSArray<NSString *> *p) {
	NSString *what = p[1];
	for (NSWindow *w in NSApp.windows) {
		NSView *v = view(w.contentView);
		BOOL sdl = !v && [NSStringFromClass(w.class) hasPrefix:@"SDL"];
		if (sdl ? ![what hasPrefix:@"pg"] : v && p.count == 5) { swipe(p, w, v); return; }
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
	unsetenv("DYLD_INSERT_LIBRARIES");	// not for the program in the terminal
	unsetenv("DRIVE");
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
		for (int i = 0; i < 6000 && access([file stringByAppendingString:@".go"].fileSystemRepresentation, F_OK); i++) usleep(10000);
		mach_timebase_info_data_t b;
		mach_timebase_info(&b);
		uint64_t t0 = mach_absolute_time();
		FILE *given = fopen([file stringByAppendingString:@".given"].fileSystemRepresentation, "w");
		for (NSString *l in [[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"]) {
			NSArray *p = [l componentsSeparatedByString:@" "];
			if (p.count < 2) continue;
			mach_wait_until(t0 + (uint64_t)([p[0] doubleValue] * 1e6 * b.denom / b.numer));	// dispatch_after() may be a tenth late
			dispatch_async(dispatch_get_main_queue(), ^{
				if (given) fprintf(given, "%.3f %s\n", clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e6, l.UTF8String);
				if (given) fflush(given);
				act(p);
			});
		}
	});
}
