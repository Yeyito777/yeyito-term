// Gives a terminal's own window macOS events from inside, as the system would.
// Nothing goes through the system, so no other window can get any, and nothing
// needs the focus. The pasteboard is one of the test's own.
//   clang -dynamiclib -fobjc-arc -framework AppKit drive.m -o drive.dylib
//   DYLD_INSERT_LIBRARIES=drive.dylib DRIVE=SOCKET TERMINAL ...
// The socket brings one command a line, answered with a line when it is done:
//   key CODE FLAGS TYPE         TYPE 1 down, 2 up, 3 down again as a repeat
//   mod CODE FLAGS              a modifier went down or up
//   mouse TYPE X Y FLAGS CLICKS TYPE as NSEventType; X Y in points from the top left
//   wheel LINES X Y FLAGS       a wheel that clicks
//   pad POINTS PHASE MOMENTUM X Y FLAGS
//   post POINTS PHASE MOMENTUM X Y FLAGS   the same, by way of the system, to this process only
//   copy HEX                    put a text on the pasteboard
//   put UTI HEX                 the same with something of another type, beside what is there
//   copied                      the text on it, in hex
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <sys/socket.h>
#include <sys/un.h>

static NSPasteboard *board;
static id testboard(id self, SEL sel) { (void)self; (void)sel; return board; }

// Events made here lack what the system's have: the right button's number, and
// where a wheel's pointer is.
static NSPoint spot;
static NSInteger (*oldnumber)(id, SEL);
static NSPoint (*oldplace)(id, SEL);
static NSInteger number(id self, SEL sel) {
	NSEventType t = ((NSEvent *)self).type;
	return t == NSEventTypeRightMouseDown || t == NSEventTypeRightMouseUp || t == NSEventTypeRightMouseDragged ? 1 : oldnumber(self, sel);
}
static NSPoint place(id self, SEL sel) { return ((NSEvent *)self).type == NSEventTypeScrollWheel ? spot : oldplace(self, sel); }

static NSView *metal(NSView *v) {
	if ([v isKindOfClass:NSClassFromString(@"MTKView")]) return v;
	for (NSView *s in v.subviews) { NSView *f = metal(s); if (f) return f; }
	return nil;
}

static NSWindow *window(NSView **view) {
	for (NSWindow *w in NSApp.windows) {
		*view = metal(w.contentView);
		if (*view || [NSStringFromClass(w.class) hasPrefix:@"SDL"]) return w;
	}
	return nil;
}

// The C's view gets its events directly, cbang's window through the queue. The
// mouse is given to both directly: a window without the keyboard would take the
// first click for itself.
static void give(NSEvent *e, NSView *v, SEL sel) {
	if (!v) { [NSApp postEvent:e atStart:NO]; return; }
	((void (*)(id, SEL, id))[v methodForSelector:sel])(v, sel, e);
}

static NSString *act(NSArray<NSString *> *p) {
	NSView *v = nil;
	NSWindow *w = window(&v);
	if (!w) return @"no window";
	NSString *what = p[0];
	static BOOL told;
	if (!v && !told) {		// SDL gives text only to a window that has the keyboard: this one believes it has
		told = YES;
		[(id<NSWindowDelegate>)w.delegate windowDidBecomeKey:[NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:w]];
	}
	double now = NSProcessInfo.processInfo.systemUptime, high = w.contentView.bounds.size.height;
	if ([what isEqual:@"key"]) {
		int type = p[3].intValue;
		CGEventRef c = CGEventCreateKeyboardEvent(NULL, p[1].intValue, type != 2);
		CGEventSetFlags(c, p[2].longLongValue);
		CGEventSetIntegerValueField(c, kCGKeyboardEventAutorepeat, type == 3);
		for (int f = 0; f < 3; f++) CGEventSetIntegerValueField(c, (int[]){51, 91, 92}[f], w.windowNumber);	// which window it is for
		NSEvent *e = [NSEvent eventWithCGEvent:c];
		if (v) e = [NSEvent keyEventWithType:type == 2 ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint modifierFlags:e.modifierFlags
		    timestamp:now windowNumber:w.windowNumber context:nil characters:e.characters
		    charactersIgnoringModifiers:e.charactersIgnoringModifiers isARepeat:type == 3 keyCode:e.keyCode];
		CFRelease(c);
		if (v && p[1].intValue == 0 && (e.modifierFlags & NSEventModifierFlagCommand)) {	// the C has it in its menu
			if (type == 1) [NSApp sendAction:@selector(selectAll:) to:v from:nil];
		} else give(e, v, type == 2 ? @selector(keyUp:) : @selector(keyDown:));
	} else if ([what isEqual:@"mod"]) {
		give([NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:p[2].longLongValue timestamp:now
		    windowNumber:w.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:p[1].intValue],
		    v, @selector(flagsChanged:));
	} else if ([what isEqual:@"mouse"]) {
		NSEventType t = p[1].intValue;
		NSEvent *e = [NSEvent mouseEventWithType:t location:NSMakePoint(p[2].doubleValue, high - p[3].doubleValue) modifierFlags:p[4].longLongValue
		    timestamp:now windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:p[5].intValue pressure:1];
		SEL s = t == NSEventTypeLeftMouseDown ? @selector(mouseDown:) : t == NSEventTypeLeftMouseUp ? @selector(mouseUp:) :
		    t == NSEventTypeRightMouseDown ? @selector(rightMouseDown:) : t == NSEventTypeRightMouseUp ? @selector(rightMouseUp:) :
		    t == NSEventTypeLeftMouseDragged ? @selector(mouseDragged:) : t == NSEventTypeRightMouseDragged ? @selector(rightMouseDragged:) :
		    @selector(mouseMoved:);
		give(e, v ?: w.contentView, s);
	} else if ([what isEqual:@"wheel"] || [what isEqual:@"pad"] || [what isEqual:@"post"]) {
		BOOL pad = ![what isEqual:@"wheel"];
		int k = pad ? 4 : 2;
		CGEventRef c = CGEventCreateScrollWheelEvent(NULL, pad ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine, 1, p[1].intValue);
		spot = NSMakePoint(p[k].doubleValue, high - p[k + 1].doubleValue);
		NSPoint at = [w convertPointToScreen:spot];
		CGEventSetLocation(c, CGPointMake(at.x, NSMaxY(NSScreen.screens[0].frame) - at.y));
		CGEventSetFlags(c, p[k + 2].longLongValue);
		CGEventSetIntegerValueField(c, 51, w.windowNumber);	// which window it is for
		CGEventSetIntegerValueField(c, 91, w.windowNumber);
		CGEventSetIntegerValueField(c, 92, w.windowNumber);
		if (pad) {
			CGEventSetIntegerValueField(c, kCGScrollWheelEventIsContinuous, 1);
			CGEventSetIntegerValueField(c, kCGScrollWheelEventScrollPhase, p[2].intValue);
			CGEventSetIntegerValueField(c, kCGScrollWheelEventMomentumPhase, p[3].intValue);
		}
		NSEvent *e = [NSEvent eventWithCGEvent:c];
		if ([what isEqual:@"post"]) CGEventPostToPid(getpid(), c);
		else give(e, v, @selector(scrollWheel:));
		CFRelease(c);
		return [NSString stringWithFormat:@"%.2f precise %d phase %lu momentum %lu window %d at %.0f,%.0f", e.scrollingDeltaY, e.hasPreciseScrollingDeltas,
		    (unsigned long)e.phase, (unsigned long)e.momentumPhase, e.window == w, e.locationInWindow.x, high - e.locationInWindow.y];
	} else if ([what isEqual:@"copy"] || [what isEqual:@"put"]) {
		BOOL put = [what isEqual:@"put"];
		const char *hex = p[put ? 2 : 1].UTF8String;
		NSMutableData *d = [NSMutableData data];
		for (; hex[0] && hex[1]; hex += 2) {
			unsigned v = 0;
			sscanf(hex, "%2x", &v);
			unsigned char b = v;
			[d appendBytes:&b length:1];
		}
		if (!put) [board clearContents];
		[board setData:d forType:put ? p[1] : NSPasteboardTypeString];
	} else if ([what isEqual:@"copied"]) {
		NSData *d = [[board stringForType:NSPasteboardTypeString] ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
		NSMutableString *s = [NSMutableString string];
		for (NSUInteger i = 0; i < d.length; i++) [s appendFormat:@"%02x", ((const unsigned char *)d.bytes)[i]];
		return s;
	} else return @"what?";
	return @"done";
}

__attribute__((constructor)) static void begin(void) {
	const char *path = getenv("DRIVE");
	if (!path) return;
	struct sockaddr_un a = { .sun_family = AF_UNIX };
	strlcpy(a.sun_path, path, sizeof a.sun_path);
	int s = socket(AF_UNIX, SOCK_STREAM, 0);
	if (connect(s, (struct sockaddr *)&a, sizeof a) < 0) return;
	unsetenv("DYLD_INSERT_LIBRARIES");			// not for the program in the terminal
	unsetenv("DRIVE");
	dispatch_async(dispatch_get_main_queue(), ^{
		board = [NSPasteboard pasteboardWithName:[NSString stringWithFormat:@"st-app-test-%d", getpid()]];
		oldnumber = (void *)method_setImplementation(class_getInstanceMethod(NSEvent.class, @selector(buttonNumber)), (IMP)number);
		oldplace = (void *)method_setImplementation(class_getInstanceMethod(NSEvent.class, @selector(locationInWindow)), (IMP)place);
		if (getenv("DRIVE_LOG")) [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskScrollWheel handler:^(NSEvent *e) {
			fprintf(stderr, "DRIVE %.1f phase %lu momentum %lu window %s of %lu\n", e.scrollingDeltaY, (unsigned long)e.phase,
			    (unsigned long)e.momentumPhase, e.window ? NSStringFromClass(e.window.class).UTF8String : "none", (unsigned long)NSApp.windows.count);
			return e;
		}];
		method_setImplementation(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)), (IMP)testboard);
	});
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
		FILE *in = fdopen(s, "r");
		static char line[1 << 20];
		while (fgets(line, sizeof line, in)) {
			line[strcspn(line, "\n")] = 0;
			NSArray *p = [@(line) componentsSeparatedByString:@" "];
			__block NSString *r;
			dispatch_sync(dispatch_get_main_queue(), ^{ r = act(p); });
			r = [r stringByAppendingString:@"\n"];
			write(s, r.UTF8String, [r lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
		}
	});
}
