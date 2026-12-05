#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>

#include <uicomponents/widgets.h>

#include <string.h>

@class FormView;

@interface FormElement : NSAccessibilityElement
@property(nonatomic, weak) FormView *host;
@property(nonatomic) UicId control;
@end

@interface FormGroupElement : FormElement
@end

@interface FormPressElement : FormElement
@end

@interface FormView : NSView
- (instancetype)initWithFrame:(NSRect)frame japanese:(BOOL)japanese;
- (BOOL)widget:(UicId)control info:(UicWidgetInfo *)info;
- (id)elementFor:(UicId)control;
- (NSArray *)elementsInGroup:(UicId)group;
- (NSArray *)selectedElementsInGroup:(UicId)group;
- (BOOL)hasControlFocus:(UicId)control;
- (void)focusControl:(UicId)control;
- (BOOL)pressControl:(UicId)control;
- (void)didNotify:(UicEvent)event;
@end

static NSRect AppRect(UicRect rect)
{
    return NSMakeRect(rect.x, rect.y, rect.width, rect.height);
}

static NSColor *AppColor(uint32_t color)
{
    return [NSColor colorWithSRGBRed:((color >> 16) & 255) / 255.0
                              green:((color >> 8) & 255) / 255.0
                               blue:(color & 255) / 255.0
                              alpha:(color >> 24) / 255.0];
}

static void DrawCommand(void *data, const UicDrawCommand *command)
{
    CGContextRef context = data;
    const CGRect bounds = NSRectToCGRect(AppRect(command->bounds));
    NSColor *color = AppColor(command->color);
    CGContextSaveGState(context);
    CGContextClipToRect(context, NSRectToCGRect(AppRect(command->clip)));
    CGContextSetFillColorWithColor(context, color.CGColor);
    CGContextSetStrokeColorWithColor(context, color.CGColor);
    CGContextSetLineWidth(context, command->line_width);
    switch (command->kind) {
        case UIC_FILL_RECT: CGContextFillRect(context, bounds); break;
        case UIC_STROKE_RECT: CGContextStrokeRect(context, bounds); break;
        case UIC_FILL_ELLIPSE: CGContextFillEllipseInRect(context, bounds); break;
        case UIC_STROKE_ELLIPSE: CGContextStrokeEllipseInRect(context, bounds); break;
        case UIC_LINE:
            CGContextSetLineCap(context, kCGLineCapRound);
            CGContextMoveToPoint(context, command->bounds.x, command->bounds.y);
            CGContextAddLineToPoint(context, command->bounds.x + command->bounds.width,
                                    command->bounds.y + command->bounds.height);
            CGContextStrokePath(context);
            break;
        case UIC_STROKE_POLYLINE:
            CGContextSetLineCap(context, kCGLineCapButt);
            CGContextSetLineJoin(context, kCGLineJoinMiter);
            CGContextSetMiterLimit(context, 4);
            CGContextBeginPath(context);
            CGContextMoveToPoint(context, command->points[0].x, command->points[0].y);
            for (size_t i = 1; i < command->point_count; ++i)
                CGContextAddLineToPoint(context, command->points[i].x, command->points[i].y);
            CGContextStrokePath(context);
            break;
        case UIC_TEXT: {
            NSString *label = [NSString stringWithUTF8String:command->text];
            NSFont *font = command->font_family
                ? [NSFont fontWithName:[NSString stringWithUTF8String:command->font_family]
                                 size:command->font_size] : nil;
            if (!font) font = [NSFont systemFontOfSize:command->font_size];
            NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
            style.alignment = command->centered ? NSTextAlignmentCenter : NSTextAlignmentLeft;
            style.lineBreakMode = NSLineBreakByTruncatingTail;
            NSDictionary *attributes = @{NSFontAttributeName:font, NSForegroundColorAttributeName:color,
                                         NSParagraphStyleAttributeName:style};
            NSRect line = AppRect(command->bounds);
            const CGFloat height = [label sizeWithAttributes:attributes].height;
            line.origin.y += (line.size.height - height) / 2;
            line.size.height = height;
            [label drawInRect:line withAttributes:attributes];
            break;
        }
    }
    CGContextRestoreGState(context);
}

@implementation FormElement
- (BOOL)isAccessibilityElement
{
    UicWidgetInfo info;
    return self.host.window && [self.host widget:self.control info:&info];
}

- (NSRect)accessibilityFrame
{
    UicWidgetInfo info;
    FormView *host = self.host;
    if (!host.window || ![host widget:self.control info:&info]) return NSZeroRect;
    return NSAccessibilityFrameInView(host, AppRect(info.entry.clip));
}

- (NSString *)accessibilityLabel
{
    UicWidgetInfo info;
    return [self.host widget:self.control info:&info] && info.entry.label
        ? [NSString stringWithUTF8String:info.entry.label] : nil;
}

- (BOOL)isAccessibilityEnabled
{
    UicWidgetInfo info;
    return [self.host widget:self.control info:&info] && info.entry.enabled;
}

- (id)accessibilityParent
{
    UicWidgetInfo info;
    FormView *host = self.host;
    if (![host widget:self.control info:&info]) return nil;
    return info.entry.parent ? [host elementFor:info.entry.parent] : host;
}
@end

@implementation FormGroupElement
- (NSArray *)accessibilityChildren { return [self.host elementsInGroup:self.control]; }
- (NSArray *)accessibilitySelectedChildren { return [self.host selectedElementsInGroup:self.control]; }
@end

@implementation FormPressElement
- (BOOL)isAccessibilityFocused { return [self.host hasControlFocus:self.control]; }

- (void)setAccessibilityFocused:(BOOL)focused
{
    if (focused) [self.host focusControl:self.control];
}

- (id)accessibilityValue
{
    UicWidgetInfo info;
    if (![self.host widget:self.control info:&info] || info.role == UIC_BUTTON) return nil;
    return @(info.checked ? 1 : 0);
}

- (BOOL)accessibilityPerformPress { return [self.host pressControl:self.control]; }

- (BOOL)isAccessibilitySelectorAllowed:(SEL)selector
{
    if (selector == @selector(accessibilityPerformPress)
        || selector == @selector(setAccessibilityFocused:)) return self.isAccessibilityEnabled;
    return [super isAccessibilitySelectorAllowed:selector];
}
@end

static void Notify(UicContext *ui, UicEvent event, void *data)
{
    (void)ui;
    [(__bridge FormView *)data didNotify:event];
}

static UicWidgetSpec Spec(UicId parent, const char *label)
{
    return (UicWidgetSpec){.parent = parent, .label = label};
}

@implementation FormView {
    UicContext *_ui;
    UicId _checkbox, _group, _summary, _full, _archived, _apply, _previousSelection;
    UicTheme _theme;
    NSDictionary<NSNumber *, FormElement *> *_elements;
    NSAccessibilityElement *_status;
    NSTrackingArea *_tracking;
    NSUInteger _applications;
    BOOL _japanese;
}

- (instancetype)initWithFrame:(NSRect)frame japanese:(BOOL)japanese
{
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _japanese = japanese;
    _ui = uic_create(frame.size.width, frame.size.height);
    if (!_ui) return nil;
    _theme = uic_default_theme();
    _checkbox = uic_checkbox(_ui, Spec(0, japanese ? "詳細を含める" : "Include details"), false,
                             Notify, (__bridge void *)self);
    _group = uic_radio_group(_ui, Spec(0, japanese ? "出力形式" : "Output format"), Notify, (__bridge void *)self);
    _summary = uic_radio_option(_ui, Spec(_group, japanese ? "要約" : "Summary"));
    _full = uic_radio_option(_ui, Spec(_group, japanese ? "詳細レポート" : "Full report"));
    _archived = uic_radio_option(_ui, Spec(_group, japanese ? "アーカイブ" : "Archived"));
    _apply = uic_button(_ui, Spec(0, japanese ? "適用" : "Apply"), Notify, (__bridge void *)self);
    if (!_checkbox || !_group || !_summary || !_full || !_archived || !_apply) return nil;
    uic_set_enabled(_ui, _archived, false);
    uic_radio_select(_ui, _group, _summary);
    _previousSelection = _summary;

    _elements = @{
        @(_checkbox):[self element:_checkbox role:NSAccessibilityCheckBoxRole],
        @(_group):[self element:_group role:NSAccessibilityRadioGroupRole],
        @(_summary):[self element:_summary role:NSAccessibilityRadioButtonRole],
        @(_full):[self element:_full role:NSAccessibilityRadioButtonRole],
        @(_archived):[self element:_archived role:NSAccessibilityRadioButtonRole],
        @(_apply):[self element:_apply role:NSAccessibilityButtonRole]
    };
    _status = [NSAccessibilityElement accessibilityElementWithRole:NSAccessibilityStaticTextRole
        frame:NSZeroRect label:nil parent:self];
    _status.accessibilityValue = japanese ? @"適用待ち" : @"Ready to apply";
    [self layoutControls];
    return self;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    uic_destroy(_ui);
}
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

- (FormElement *)element:(UicId)control role:(NSAccessibilityRole)role
{
    FormElement *element = [role isEqualToString:NSAccessibilityRadioGroupRole]
        ? [FormGroupElement new] : [FormPressElement new];
    element.host = self;
    element.control = control;
    element.accessibilityRole = role;
    return element;
}

- (NSRect)statusBounds { return NSMakeRect(34, 242, MAX(0, NSWidth(self.bounds) - 68), 32); }

- (void)layoutControls
{
    const float width = MAX(0, NSWidth(self.bounds) - 48);
    uic_resize(_ui, NSWidth(self.bounds), NSHeight(self.bounds));
    uic_set_bounds(_ui, _checkbox, (UicRect){24, 21, width, 30});
    uic_set_bounds(_ui, _group, (UicRect){24, 60, width, 118});
    uic_set_bounds(_ui, _summary, (UicRect){0, 28, width, 28});
    uic_set_bounds(_ui, _full, (UicRect){0, 58, width, 28});
    uic_set_bounds(_ui, _archived, (UicRect){0, 88, width, 28});
    uic_set_bounds(_ui, _apply, (UicRect){34, 192, 124, 34});
    if (self.window) _status.accessibilityFrame = NSAccessibilityFrameInView(self, self.statusBounds);
    self.needsDisplay = YES;
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    if (_ui) [self layoutControls];
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
    if (self.window) [NSNotificationCenter.defaultCenter removeObserver:self name:nil object:self.window];
    [super viewWillMoveToWindow:newWindow];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    NSWindow *window = self.window;
    if (!window) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(windowBlurred:) name:NSWindowDidResignKeyNotification object:window];
    [center addObserver:self selector:@selector(windowFocused:) name:NSWindowDidBecomeKeyNotification object:window];
    [center addObserver:self selector:@selector(windowGeometryChanged:) name:NSWindowDidMoveNotification object:window];
    [self layoutControls];
}

- (void)windowGeometryChanged:(NSNotification *)note
{
    (void)note;
    _status.accessibilityFrame = NSAccessibilityFrameInView(self, self.statusBounds);
}

- (void)windowBlurred:(NSNotification *)note
{
    (void)note;
    uic_cancel_input(_ui);
    self.needsDisplay = YES;
}

- (void)windowFocused:(NSNotification *)note
{
    (void)note;
    self.needsDisplay = YES;
}

- (BOOL)resignFirstResponder
{
    uic_cancel_input(_ui);
    self.needsDisplay = YES;
    return [super resignFirstResponder];
}

- (void)drawRect:(NSRect)dirtyRect
{
    [AppColor(0xfff5f7fb) setFill];
    NSRectFill(dirtyRect);
    CGContextRef context = NSGraphicsContext.currentContext.CGContext;
    const UicPainter painter = {context, DrawCommand};
    UicTheme theme = _theme;
    if (!self.window.isKeyWindow || self.window.firstResponder != self) theme.focus = 0;
    uic_widgets_paint(_ui, &theme, &painter);

    [AppColor(0xffdbe2ee) setFill];
    NSRectFill(NSMakeRect(34, 239, NSWidth(self.statusBounds), 1));
    const NSRect status = self.statusBounds;
    DrawCommand(context, &(UicDrawCommand){
        .kind = UIC_TEXT, .bounds = {status.origin.x, status.origin.y, status.size.width, status.size.height},
        .clip = {0, 0, NSWidth(self.bounds), NSHeight(self.bounds)}, .color = 0xff40516e,
        .text = [_status.accessibilityValue UTF8String], .font_size = 13
    });
}

- (void)updateTrackingAreas
{
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow | NSTrackingMouseMoved |
                NSTrackingMouseEnteredAndExited | NSTrackingEnabledDuringMouseDrag owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)finishInputFrom:(UicId)previous
{
    self.needsDisplay = YES;
    const UicId focus = uic_focus(_ui);
    if (focus != previous && self.window.isKeyWindow) {
        id target = [self elementFor:focus];
        NSAccessibilityPostNotification(target ? target : self, NSAccessibilityFocusedUIElementChangedNotification);
    }
}

- (void)pointer:(UicPointer)kind event:(NSEvent *)event
{
    const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    const UicId previous = uic_focus(_ui);
    uic_pointer(_ui, kind, point.x, point.y);
    [self finishInputFrom:previous];
}

- (void)mouseDown:(NSEvent *)event
{
    [self.window makeFirstResponder:self];
    [self pointer:UIC_POINTER_DOWN event:event];
}
- (void)mouseUp:(NSEvent *)event { [self pointer:UIC_POINTER_UP event:event]; }
- (void)mouseDragged:(NSEvent *)event { [self pointer:UIC_POINTER_MOVE event:event]; }
- (void)mouseMoved:(NSEvent *)event { [self pointer:UIC_POINTER_MOVE event:event]; }
- (void)mouseEntered:(NSEvent *)event { [self pointer:UIC_POINTER_MOVE event:event]; }
- (void)mouseExited:(NSEvent *)event { [self pointer:UIC_POINTER_LEAVE event:event]; }

- (BOOL)key:(NSEvent *)event down:(BOOL)down
{
    UicKey key;
    switch (event.keyCode) {
        case 48: key = (event.modifierFlags & NSEventModifierFlagShift) ? UIC_KEY_BACK_TAB : UIC_KEY_TAB; break;
        case 49: key = UIC_KEY_SPACE; break;
        case 36: case 76: key = UIC_KEY_ENTER; break;
        case 53: key = UIC_KEY_ESCAPE; break;
        case 123: key = UIC_KEY_LEFT; break;
        case 124: key = UIC_KEY_RIGHT; break;
        case 125: key = UIC_KEY_DOWN; break;
        case 126: key = UIC_KEY_UP; break;
        default: return NO;
    }
    const BOOL modified = (event.modifierFlags &
        (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)) != 0;
    if (down && modified) return NO;
    const UicId previous = uic_focus(_ui);
    const BOOL handled = uic_key(_ui, key, down, event.isARepeat);
    [self finishInputFrom:previous];
    return handled || !modified;
}
- (void)keyDown:(NSEvent *)event { if (![self key:event down:YES]) [super keyDown:event]; }
- (void)keyUp:(NSEvent *)event { if (![self key:event down:NO]) [super keyUp:event]; }

- (BOOL)widget:(UicId)control info:(UicWidgetInfo *)info { return uic_widget_info(_ui, control, info); }
- (id)elementFor:(UicId)control { return _elements[@(control)]; }
- (NSArray *)elementsInGroup:(UicId)group
{
    NSMutableArray *elements = [NSMutableArray array];
    for (UicId id = uic_first_child(_ui, group); id; id = uic_next_sibling(_ui, id)) {
        FormElement *element = [self elementFor:id];
        if (element.isAccessibilityElement) [elements addObject:element];
    }
    return elements;
}

- (NSArray *)selectedElementsInGroup:(UicId)group
{
    FormElement *element = [self elementFor:uic_radio_selected(_ui, group)];
    return element.isAccessibilityElement ? @[element] : @[];
}

- (BOOL)hasControlFocus:(UicId)control
{
    return control && self.window.isKeyWindow && self.window.firstResponder == self && uic_focus(_ui) == control;
}

- (void)focusControl:(UicId)control
{
    const UicId previous = uic_focus(_ui);
    if (!uic_set_focus(_ui, control)) return;
    [self.window makeFirstResponder:self];
    [self finishInputFrom:previous];
}

- (BOOL)pressControl:(UicId)control
{
    const BOOL handled = uic_activate(_ui, control);
    if (handled) self.needsDisplay = YES;
    return handled;
}

- (void)didNotify:(UicEvent)event
{
    switch (event.kind) {
        case UIC_BUTTON_INVOKED: {
            BOOL summary = uic_radio_selected(_ui, _group) == _summary;
            bool details = false;
            uic_checkbox_get(_ui, _checkbox, &details);
            ++_applications;
            if (_japanese) {
                _status.accessibilityValue = [NSString stringWithFormat:@"%@／詳細%@（%lu回適用）",
                    summary ? @"要約" : @"詳細レポート", details ? @"あり" : @"なし", (unsigned long)_applications];
            } else {
                _status.accessibilityValue = [NSString stringWithFormat:@"%@ · %@ (%lu)",
                    summary ? @"Summary" : @"Full report", details ? @"Details on" : @"Details off",
                    (unsigned long)_applications];
            }
            NSAccessibilityPostNotification(_status, NSAccessibilityValueChangedNotification);
            break;
        }
        case UIC_CHECKBOX_CHANGED:
            NSAccessibilityPostNotification([self elementFor:event.control], NSAccessibilityValueChangedNotification);
            break;
        case UIC_RADIO_CHANGED:
            NSAccessibilityPostNotification([self elementFor:_previousSelection], NSAccessibilityValueChangedNotification);
            NSAccessibilityPostNotification([self elementFor:event.selected], NSAccessibilityValueChangedNotification);
            NSAccessibilityPostNotification([self elementFor:event.control], NSAccessibilitySelectedChildrenChangedNotification);
            _previousSelection = event.selected;
            break;
    }
}

- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSArray *)accessibilityChildren
{
    return @[[self elementFor:_checkbox], [self elementFor:_group], [self elementFor:_apply], _status];
}
- (id)accessibilityFocusedUIElement
{
    UicId focus = uic_focus(_ui);
    id element = [self hasControlFocus:focus] ? [self elementFor:focus] : nil;
    return element ? element : self;
}

- (id)accessibilityHitTest:(NSPoint)point
{
    const NSPoint local = [self convertPoint:[self.window convertPointFromScreen:point] fromView:nil];
    const UicId hit = uic_hit(_ui, local.x, local.y);
    if (hit) return [self elementFor:hit];
    if (NSPointInRect(local, self.statusBounds)) return _status;
    UicWidgetInfo group;
    if (uic_widget_info(_ui, _group, &group) && uic_contains(group.entry.clip, local.x, local.y))
        return [self elementFor:_group];
    return self;
}
@end

@interface DemoDelegate : NSObject <NSApplicationDelegate>
@property(nonatomic) BOOL japanese;
@property(nonatomic, strong) NSWindow *window;
@end

@implementation DemoDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    const NSRect bounds = NSMakeRect(0, 0, 420, 294);
    self.window = [[NSWindow alloc] initWithContentRect:bounds
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title = self.japanese ? @"UI 部品の試作" : @"UI Components";
    self.window.contentMinSize = NSMakeSize(260, bounds.size.height);
    FormView *view = [[FormView alloc] initWithFrame:bounds japanese:self.japanese];
    if (!view) {
        NSLog(@"Could not create the demo form.");
        [NSApp terminate:nil];
        return;
    }
    self.window.contentView = view;
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:view];
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSRunningApplication.currentApplication activateWithOptions:0];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{
    (void)sender;
    return YES;
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSMenu *menu = [NSMenu new];
        NSMenuItem *applicationItem = [NSMenuItem new];
        [menu addItem:applicationItem];
        NSMenu *applicationMenu = [NSMenu new];
        [applicationMenu addItemWithTitle:@"Quit UI Components" action:@selector(terminate:) keyEquivalent:@"q"];
        applicationItem.submenu = applicationMenu;
        app.mainMenu = menu;

        DemoDelegate *delegate = [DemoDelegate new];
        delegate.japanese = argc > 1 && strcmp(argv[1], "--ja") == 0;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
