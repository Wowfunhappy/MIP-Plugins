// Calendar 7.0 (1841.1), OS X 10.9.5. Adds 45 minutes to the event
// inspector's travel time menu, and 15 and 45 minutes to the suggested
// durations listed under an event's end time.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <string.h>

@protocol WFHCalendarPrivate <NSObject>
@optional
// IIDatePickerWithMiniCal
- (NSTableView *)timeSuggestionTable;
- (NSPanel *)timeSuggestionPanel;
- (NSDatePicker *)textTimePicker;
- (NSDatePicker *)sourceForTimeSuggestions;
- (NSDate *)sourceDate;
- (void)_textTimePickerChanged:(id)sender;
- (void)_setTimeToSuggestionAtIndex:(NSInteger)index;
- (void)setIndexOfSelectedTimeSuggestion:(NSInteger)index;
// IITravelTimeGadget, IIGadget, IIWindowController and the inspected event
- (NSPopUpButton *)travelTimeButton;
- (NSMenuItem *)customItem;
- (void)setLastSelectedTag:(int)tag;
- (void)updateTravelTimeButton;
- (id)windowController;
- (id)currentEntity;
- (id)travelStartLocation;
- (id)travelDuration;
// CALDuration, and NSDate (CalUIDateLocalization)
+ (id)durationWithMinutes:(int)minutes;
- (double)rawInterval;
- (NSString *)humanReadableDescriptionIncludeZero:(BOOL)includeZero abbreviate:(BOOL)abbreviate;
- (NSString *)localizedShortTimeInTimeZone:(NSTimeZone *)timeZone;
@end

// Suggested end times, in minutes after the start time. Calendar's own
// suggestions are the six half-hour steps from 30 to 180 minutes.
static const NSInteger kSuggestionMinutes[] = {15, 30, 45, 60, 90, 120, 150, 180};
enum {
    kSuggestionCount = sizeof kSuggestionMinutes / sizeof *kSuggestionMinutes,
    kNativeSuggestionCount = 6,
    kNativeSuggestionStep = 30,
};

enum {
    kTravelMinutes = 45,
    // Calendar's travel time menu uses tags 0 through 11.
    kTravelTag = 45,
    kNativeThirtyMinutesTag = 7,
    // The item for a duration without a preset. chooseTravelTime: reads its
    // minutes from representedObject and commits them with undo.
    kNativeFixedDurationTag = 4,
};

static IMP gDurationDescriptions, gTimeDescriptions, gNumberOfRows, gSetTimeToSuggestion;
static IMP gUpdatePanelSize, gReceivedKeyDown;
static IMP gTravelAwake, gChooseTravelTime, gUpdateTravelButton;
static NSArray *gDurations;

static NSTimeInterval WFHCalendarSuggestionOffset(NSUInteger index)
{
    return kSuggestionMinutes[index] * 60.0;
}

static NSString *WFHCalendarDurationTitle(NSInteger minutes)
{
    id<WFHCalendarPrivate> durationClass = (id)NSClassFromString(@"CALDuration");
    return [[durationClass durationWithMinutes:(int)minutes] humanReadableDescriptionIncludeZero:YES abbreviate:NO];
}

static NSDictionary *WFHCalendarAttributes(NSArray *strings)
{
    NSAttributedString *first = [strings count] ? [strings objectAtIndex:0] : nil;
    return [first length] ? [first attributesAtIndex:0 effectiveRange:NULL] : nil;
}

// The grey labels beside the suggested end times. Calendar's own labels are
// kept for its half-hour steps, such as "1.5 hours".
static NSArray *WFHCalendarDurationDescriptions(Class self, SEL cmd)
{
    if (gDurations) return gDurations;
    NSArray *native = ((NSArray *(*)(Class, SEL))gDurationDescriptions)(self, cmd);
    BOOL nativeSteps = [native count] == kNativeSuggestionCount;
    NSDictionary *attributes = WFHCalendarAttributes(native);
    NSMutableArray *labels = [NSMutableArray arrayWithCapacity:kSuggestionCount];
    for (NSUInteger i = 0; i < kSuggestionCount; ++i) {
        NSInteger minutes = kSuggestionMinutes[i];
        if (nativeSteps && minutes % kNativeSuggestionStep == 0 &&
            minutes / kNativeSuggestionStep <= kNativeSuggestionCount) {
            [labels addObject:[native objectAtIndex:minutes / kNativeSuggestionStep - 1]];
            continue;
        }
        NSAttributedString *label = [[NSAttributedString alloc]
            initWithString:WFHCalendarDurationTitle(minutes) attributes:attributes];
        [labels addObject:label];
        [label release];
    }
    gDurations = [labels copy];
    return gDurations;
}

static NSArray *WFHCalendarTimeDescriptions(Class self, SEL cmd, NSDate *start, NSTimeZone *timeZone)
{
    NSArray *native = ((NSArray *(*)(Class, SEL, NSDate *, NSTimeZone *))gTimeDescriptions)(self, cmd, start, timeZone);
    NSDictionary *attributes = WFHCalendarAttributes(native);
    NSMutableArray *times = [NSMutableArray arrayWithCapacity:kSuggestionCount];
    for (NSUInteger i = 0; i < kSuggestionCount; ++i) {
        id<WFHCalendarPrivate> end = (id)[start dateByAddingTimeInterval:WFHCalendarSuggestionOffset(i)];
        NSAttributedString *time = [[NSAttributedString alloc]
            initWithString:[end localizedShortTimeInTimeZone:timeZone] attributes:attributes];
        [times addObject:time];
        [time release];
    }
    return times;
}

static NSInteger WFHCalendarNumberOfRows(id<WFHCalendarPrivate> self, SEL cmd, NSTableView *table)
{
    if (table == [self timeSuggestionTable]) return kSuggestionCount;
    return ((NSInteger (*)(id, SEL, NSTableView *))gNumberOfRows)(self, cmd, table);
}

static void WFHCalendarSetTimeToSuggestion(id<WFHCalendarPrivate> self, SEL cmd, NSInteger index)
{
    if (index < 0 || index >= kSuggestionCount) {
        ((void (*)(id, SEL, NSInteger))gSetTimeToSuggestion)(self, cmd, index);
        return;
    }
    [[self textTimePicker] setDateValue:[[self sourceDate] dateByAddingTimeInterval:WFHCalendarSuggestionOffset(index)]];
    [self _textTimePickerChanged:nil];
}

static void WFHCalendarUpdateCheckbox(id<WFHCalendarPrivate> self, SEL cmd)
{
    NSDate *start = [[self sourceForTimeSuggestions] dateValue];
    NSDate *end = [[self textTimePicker] dateValue];
    NSInteger selected = NSNotFound;
    for (NSUInteger i = 0; i < kSuggestionCount && selected == NSNotFound; ++i)
        if ([[start dateByAddingTimeInterval:WFHCalendarSuggestionOffset(i)] isEqualToDate:end])
            selected = i;
    [self setIndexOfSelectedTimeSuggestion:selected];
}

// Calendar sizes the panel for six rows, with equal margins above and below
// the table. Drawing the table can resize the panel again from inside this
// call, so the heights are set outright rather than grown.
static void WFHCalendarUpdatePanelSize(id<WFHCalendarPrivate> self, SEL cmd)
{
    ((void (*)(id, SEL))gUpdatePanelSize)(self, cmd);
    NSTableView *table = [self timeSuggestionTable];
    NSPanel *panel = [self timeSuggestionPanel];
    NSView *content = [panel contentView];
    if (!table || !content) return;
    NSRect tableFrame = [table frame];
    tableFrame.size.height = kSuggestionCount * ([table rowHeight] + [table intercellSpacing].height);
    NSSize contentSize = NSMakeSize(NSWidth([content frame]), NSHeight(tableFrame) + 2 * NSMinY(tableFrame));
    [content setFrameSize:contentSize];
    [table setFrame:tableFrame];
    [panel setFrame:[panel frameRectForContentRect:[content frame]] display:YES animate:NO];
}

// Calendar's Down Arrow handling stops at its sixth suggestion.
static BOOL WFHCalendarReceivedKeyDown(id<WFHCalendarPrivate> self, SEL cmd, id cell, NSEvent *event)
{
    if (cell == [[self textTimePicker] cell] && [event type] == NSKeyDown &&
        [[self timeSuggestionPanel] isVisible]) {
        NSString *characters = [event charactersIgnoringModifiers];
        NSTableView *table = [self timeSuggestionTable];
        NSInteger row = [table selectedRow];
        if ([characters length] && [characters characterAtIndex:0] == NSDownArrowFunctionKey &&
            row < kSuggestionCount - 1) {
            [table selectRowIndexes:[NSIndexSet indexSetWithIndex:row + 1] byExtendingSelection:NO];
            [self _setTimeToSuggestionAtIndex:row + 1];
            return YES;
        }
    }
    return ((BOOL (*)(id, SEL, id, NSEvent *))gReceivedKeyDown)(self, cmd, cell, event);
}

// Runs before Calendar's awakeFromNib, which styles every item in the menu.
static void WFHCalendarTravelAwake(id<WFHCalendarPrivate> self, SEL cmd)
{
    NSMenu *menu = [[self travelTimeButton] menu];
    NSInteger thirty = [menu indexOfItemWithTag:kNativeThirtyMinutesTag];
    if (thirty >= 0 && ![menu itemWithTag:kTravelTag]) {
        NSMenuItem *thirtyItem = [menu itemAtIndex:thirty];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:WFHCalendarDurationTitle(kTravelMinutes)
                                                      action:[thirtyItem action] keyEquivalent:@""];
        [item setTarget:[thirtyItem target]];
        [item setTag:kTravelTag];
        [item setRepresentedObject:[NSNumber numberWithInteger:kTravelMinutes]];
        [menu insertItem:item atIndex:thirty + 1];
        [item release];
    }
    ((void (*)(id, SEL))gTravelAwake)(self, cmd);
}

static void WFHCalendarChooseTravelTime(id<WFHCalendarPrivate> self, SEL cmd, id sender)
{
    NSMenuItem *item = [[self travelTimeButton] selectedItem];
    if ([item tag] != kTravelTag) {
        ((void (*)(id, SEL, id))gChooseTravelTime)(self, cmd, sender);
        return;
    }
    [item setTag:kNativeFixedDurationTag];
    @try {
        ((void (*)(id, SEL, id))gChooseTravelTime)(self, cmd, sender);
    } @finally {
        [item setTag:kTravelTag];
    }
    [self updateTravelTimeButton];
}

// Calendar shows a duration without a preset in its fixed-duration item,
// and matches presets in whole minutes when travel has no start location.
static void WFHCalendarUpdateTravelButton(id<WFHCalendarPrivate> self, SEL cmd)
{
    ((void (*)(id, SEL))gUpdateTravelButton)(self, cmd);
    NSPopUpButton *button = [self travelTimeButton];
    NSMenuItem *item = [[button menu] itemWithTag:kTravelTag];
    id<WFHCalendarPrivate> event = [[self windowController] currentEntity];
    if (!item || [event travelStartLocation] ||
        (NSInteger)([[event travelDuration] rawInterval] / 60) != kTravelMinutes)
        return;
    [[self customItem] setHidden:YES];
    [button selectItem:item];
    [self setLastSelectedTag:kTravelTag];
}

static BOOL WFHCalendarHasSignature(Class cls, SEL selector, const char *types)
{
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    NSMethodSignature *actual = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    NSMethodSignature *expected = [NSMethodSignature signatureWithObjCTypes:types];
    if ([actual numberOfArguments] != [expected numberOfArguments] ||
        strcmp([actual methodReturnType], [expected methodReturnType])) return NO;
    for (NSUInteger i = 0; i < [actual numberOfArguments]; ++i)
        if (strcmp([actual getArgumentTypeAtIndex:i], [expected getArgumentTypeAtIndex:i])) return NO;
    return YES;
}

// For class methods, pass the metaclass.
static void WFHCalendarReplace(Class cls, SEL selector, IMP replacement, IMP *original)
{
    Method method = class_getInstanceMethod(cls, selector);
    IMP previous = method_getImplementation(method);
    if (original) *original = previous;
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(method, replacement);
}

static BOOL WFHCalendarHasDurationTitles(void)
{
    Class duration = NSClassFromString(@"CALDuration");
    return WFHCalendarHasSignature(object_getClass(duration), @selector(durationWithMinutes:), "@@:i") &&
        WFHCalendarHasSignature(duration, @selector(humanReadableDescriptionIncludeZero:abbreviate:), "@@:cc");
}

static BOOL WFHCalendarInstallSuggestions(void)
{
    Class picker = NSClassFromString(@"IIDatePickerWithMiniCal");
    Class pickerMeta = object_getClass(picker);
    if (!WFHCalendarHasDurationTitles() ||
        !WFHCalendarHasSignature([NSDate class], @selector(localizedShortTimeInTimeZone:), "@@:@") ||
        !WFHCalendarHasSignature(pickerMeta, @selector(_durationDescriptions), "@@:") ||
        !WFHCalendarHasSignature(pickerMeta, @selector(_timeDescriptionsForDate:inTimeZone:), "@@:@@") ||
        !WFHCalendarHasSignature(picker, @selector(numberOfRowsInTableView:), "q@:@") ||
        !WFHCalendarHasSignature(picker, @selector(_setTimeToSuggestionAtIndex:), "v@:q") ||
        !WFHCalendarHasSignature(picker, @selector(_updateSelectedTimeSuggestionCheckbox), "v@:") ||
        !WFHCalendarHasSignature(picker, @selector(_updateSuggestionPanelSize), "v@:") ||
        !WFHCalendarHasSignature(picker, @selector(_datePickerCell:receivedKeyDown:), "c@:@@") ||
        !WFHCalendarHasSignature(picker, @selector(timeSuggestionTable), "@@:") ||
        !WFHCalendarHasSignature(picker, @selector(timeSuggestionPanel), "@@:") ||
        !WFHCalendarHasSignature(picker, @selector(textTimePicker), "@@:") ||
        !WFHCalendarHasSignature(picker, @selector(sourceForTimeSuggestions), "@@:") ||
        !WFHCalendarHasSignature(picker, @selector(sourceDate), "@@:") ||
        !WFHCalendarHasSignature(picker, @selector(_textTimePickerChanged:), "v@:@") ||
        !WFHCalendarHasSignature(picker, @selector(setIndexOfSelectedTimeSuggestion:), "v@:q")) {
        NSLog(@"[WFHCalendar] End time hooks unavailable; duration suggestions left unchanged");
        return NO;
    }
    WFHCalendarReplace(pickerMeta, @selector(_durationDescriptions), (IMP)WFHCalendarDurationDescriptions, &gDurationDescriptions);
    WFHCalendarReplace(pickerMeta, @selector(_timeDescriptionsForDate:inTimeZone:), (IMP)WFHCalendarTimeDescriptions, &gTimeDescriptions);
    WFHCalendarReplace(picker, @selector(numberOfRowsInTableView:), (IMP)WFHCalendarNumberOfRows, &gNumberOfRows);
    WFHCalendarReplace(picker, @selector(_setTimeToSuggestionAtIndex:), (IMP)WFHCalendarSetTimeToSuggestion, &gSetTimeToSuggestion);
    WFHCalendarReplace(picker, @selector(_updateSelectedTimeSuggestionCheckbox), (IMP)WFHCalendarUpdateCheckbox, NULL);
    WFHCalendarReplace(picker, @selector(_updateSuggestionPanelSize), (IMP)WFHCalendarUpdatePanelSize, &gUpdatePanelSize);
    WFHCalendarReplace(picker, @selector(_datePickerCell:receivedKeyDown:), (IMP)WFHCalendarReceivedKeyDown, &gReceivedKeyDown);
    return YES;
}

static BOOL WFHCalendarInstallTravelTime(void)
{
    Class gadget = NSClassFromString(@"IITravelTimeGadget");
    if (!WFHCalendarHasDurationTitles() ||
        !WFHCalendarHasSignature(gadget, @selector(awakeFromNib), "v@:") ||
        !WFHCalendarHasSignature(gadget, @selector(chooseTravelTime:), "v@:@") ||
        !WFHCalendarHasSignature(gadget, @selector(updateTravelTimeButton), "v@:") ||
        !WFHCalendarHasSignature(gadget, @selector(travelTimeButton), "@@:") ||
        !WFHCalendarHasSignature(gadget, @selector(customItem), "@@:") ||
        !WFHCalendarHasSignature(gadget, @selector(setLastSelectedTag:), "v@:i") ||
        !WFHCalendarHasSignature(gadget, @selector(windowController), "@@:") ||
        !WFHCalendarHasSignature(NSClassFromString(@"IIWindowController"), @selector(currentEntity), "@@:")) {
        NSLog(@"[WFHCalendar] Travel time hooks unavailable; travel time menu left unchanged");
        return NO;
    }
    WFHCalendarReplace(gadget, @selector(awakeFromNib), (IMP)WFHCalendarTravelAwake, &gTravelAwake);
    WFHCalendarReplace(gadget, @selector(chooseTravelTime:), (IMP)WFHCalendarChooseTravelTime, &gChooseTravelTime);
    WFHCalendarReplace(gadget, @selector(updateTravelTimeButton), (IMP)WFHCalendarUpdateTravelButton, &gUpdateTravelButton);
    return YES;
}

#ifndef WFHCALENDAR_TESTING
@interface WFHCalendar : NSObject @end
@implementation WFHCalendar
+ (void)load
{
    @autoreleasepool {
        if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.iCal"])
            return;
        WFHCalendarInstallSuggestions();
        WFHCalendarInstallTravelTime();
    }
}
@end
#endif
