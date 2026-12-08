// Real replacements, CALDuration and AppKit tables, panels and popups, with
// stand-in Calendar 1841.1 classes whose methods follow the native code.
// No Calendar process, calendar data or visible windows are involved.
#define WFHCALENDAR_TESTING 1
#import "../WFHCalendar.m"
#include <assert.h>
#include <dlfcn.h>

static NSDate *Time(NSInteger hour, NSInteger minute)
{
    NSDateComponents *parts = [[[NSDateComponents alloc] init] autorelease];
    [parts setYear:2026]; [parts setMonth:12]; [parts setDay:7];
    [parts setHour:hour]; [parts setMinute:minute];
    return [[NSCalendar currentCalendar] dateFromComponents:parts];
}

static NSArray *Strings(NSArray *attributed)
{
    return [attributed valueForKey:@"string"];
}

@implementation NSDate (CalUIDateLocalization)
- (NSString *)localizedShortTimeInTimeZone:(NSTimeZone *)timeZone
{
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US"] autorelease]];
    [formatter setDateFormat:@"h:mm a"];
    [formatter setTimeZone:timeZone];
    return [formatter stringFromDate:self];
}
@end

@protocol TestRedisplay
- (void)testPanelDidRedisplay;
@end

// Resizing with display redraws the table at once, as in Calendar, where
// drawing a row can resize the panel again from inside the resize.
@interface TestPanel : NSPanel
@property BOOL testVisible;
@property(assign) id<TestRedisplay> redisplayTarget;
@end
@implementation TestPanel
@synthesize testVisible, redisplayTarget;
- (BOOL)isVisible { return testVisible; }
- (void)setFrame:(NSRect)frame display:(BOOL)display animate:(BOOL)animate
{
    [super setFrame:frame display:display animate:animate];
    if (display) [redisplayTarget testPanelDidRedisplay];
}
@end

// Like the suggestion table in Calendar, this table's height follows its row
// count rather than the frame it is given.
@interface TestTableView : NSTableView @end
@implementation TestTableView
- (void)setFrame:(NSRect)frame
{
    frame.size.height = [self numberOfRows] * ([self rowHeight] + [self intercellSpacing].height);
    [super setFrame:frame];
}
@end

// The end-time picker. Constants and control flow follow Calendar 1841.1.
@interface IIDatePickerWithMiniCal : NSObject <TestRedisplay>
@property(retain) NSTableView *timeSuggestionTable;
@property(retain) TestPanel *timeSuggestionPanel;
@property(retain) NSDatePicker *textTimePicker;
@property(retain) NSDatePicker *sourceForTimeSuggestions;
@property(retain) NSDate *sourceDate;
@property(retain) NSArray *timeDescriptions;
@property NSInteger indexOfSelectedTimeSuggestion;
@property NSUInteger timeChanges;
@property NSUInteger panelSizeUpdates;
@end

@implementation IIDatePickerWithMiniCal
@synthesize timeSuggestionTable, timeSuggestionPanel, textTimePicker, sourceForTimeSuggestions;
@synthesize sourceDate, timeDescriptions, indexOfSelectedTimeSuggestion, timeChanges, panelSizeUpdates;

+ (NSArray *)_durationDescriptions
{
    static NSMutableArray *descriptions;
    if (descriptions) return descriptions;
    descriptions = [[NSMutableArray alloc] initWithCapacity:6];
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSColor colorWithCalibratedWhite:0.5 alpha:1], NSForegroundColorAttributeName,
        [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSSmallControlSize]], NSFontAttributeName, nil];
    NSArray *titles = @[@"30 minutes", @"1 hour", @"1.5 hours", @"2 hours", @"2.5 hours", @"3 hours"];
    for (NSString *title in titles)
        [descriptions addObject:[[[NSAttributedString alloc] initWithString:title attributes:attributes] autorelease]];
    return descriptions;
}

+ (NSArray *)_selectedDurationDescriptions
{
    static NSMutableArray *descriptions;
    if (descriptions) return descriptions;
    NSArray *source = [IIDatePickerWithMiniCal _durationDescriptions];
    descriptions = [[NSMutableArray alloc] initWithCapacity:[source count]];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject:[NSColor whiteColor] forKey:NSForegroundColorAttributeName];
    for (NSAttributedString *description in source)
        [descriptions addObject:[[[NSAttributedString alloc] initWithString:[description string] attributes:attributes] autorelease]];
    return descriptions;
}

+ (NSArray *)_timeDescriptionsForDate:(NSDate *)date inTimeZone:(NSTimeZone *)timeZone
{
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle new] autorelease];
    [style setAlignment:NSRightTextAlignment];
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSSmallControlSize]], NSFontAttributeName,
        style, NSParagraphStyleAttributeName, nil];
    NSMutableArray *times = [NSMutableArray arrayWithCapacity:6];
    for (NSInteger offset = 1800; offset != 12600; offset += 1800) {
        NSString *time = [[date dateByAddingTimeInterval:offset] localizedShortTimeInTimeZone:timeZone];
        [times addObject:[[[NSAttributedString alloc] initWithString:time attributes:attributes] autorelease]];
    }
    return times;
}

- (id)init
{
    if (!(self = [super init])) return nil;
    textTimePicker = [[NSDatePicker alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)];
    sourceForTimeSuggestions = [[NSDatePicker alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)];
    timeSuggestionTable = [[TestTableView alloc] init];
    NSTableColumn *time = [[[NSTableColumn alloc] initWithIdentifier:@"Time"] autorelease];
    NSTableColumn *duration = [[[NSTableColumn alloc] initWithIdentifier:@"Duration"] autorelease];
    NSTableColumn *check = [[[NSTableColumn alloc] initWithIdentifier:@"Check"] autorelease];
    [time setWidth:60];
    [duration setWidth:70];
    [check setWidth:13];
    [timeSuggestionTable addTableColumn:check];
    [timeSuggestionTable addTableColumn:time];
    [timeSuggestionTable addTableColumn:duration];
    [timeSuggestionTable setIntercellSpacing:NSMakeSize(3, 0)];
    [timeSuggestionTable setRowHeight:16];
    [timeSuggestionTable setDataSource:(id)self];
    NSView *content = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [content addSubview:timeSuggestionTable];
    timeSuggestionPanel = [[TestPanel alloc] initWithContentRect:NSZeroRect styleMask:NSBorderlessWindowMask
                                                         backing:NSBackingStoreBuffered defer:NO];
    [timeSuggestionPanel setReleasedWhenClosed:NO];
    [timeSuggestionPanel setContentView:content];
    [timeSuggestionPanel setRedisplayTarget:self];
    indexOfSelectedTimeSuggestion = NSNotFound;
    [self _updateSuggestionPanelSize];
    return self;
}

- (void)dealloc
{
    [timeSuggestionTable setDataSource:nil];
    [timeSuggestionPanel setRedisplayTarget:nil];
    [timeSuggestionTable release]; [timeSuggestionPanel release]; [textTimePicker release];
    [sourceForTimeSuggestions release]; [sourceDate release]; [timeDescriptions release];
    [super dealloc];
}

- (void)testPanelDidRedisplay
{
    [self tableView:timeSuggestionTable objectValueForTableColumn:[timeSuggestionTable tableColumnWithIdentifier:@"Time"] row:0];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
    return table == timeSuggestionTable ? 6 : 0;
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (table != timeSuggestionTable) return nil;
    if ([[column identifier] isEqualToString:@"Duration"])
        return [([table selectedRow] == row ? [IIDatePickerWithMiniCal _selectedDurationDescriptions]
                                            : [IIDatePickerWithMiniCal _durationDescriptions]) objectAtIndex:row];
    if (![[column identifier] isEqualToString:@"Time"]) return nil;
    NSDate *start = [sourceForTimeSuggestions dateValue];
    if (![start isEqualToDate:sourceDate]) {
        [self setTimeDescriptions:[IIDatePickerWithMiniCal _timeDescriptionsForDate:start
                                                                         inTimeZone:[NSTimeZone localTimeZone]]];
        CGFloat width = 0;
        for (NSAttributedString *time in timeDescriptions) width = MAX(width, ceil([time size].width));
        if (width != [column width]) {
            [column setWidth:width];
            [self _updateSuggestionPanelSize];
        }
        [self setSourceDate:start];
    }
    return [timeDescriptions objectAtIndex:row];
}

- (void)_textTimePickerChanged:(id)sender { ++timeChanges; }

- (void)_setTimeToSuggestionAtIndex:(NSInteger)index
{
    [textTimePicker setDateValue:[sourceDate dateByAddingTimeInterval:index * 1800 + 1800]];
    [self _textTimePickerChanged:nil];
}

- (void)_updateSelectedTimeSuggestionCheckbox
{
    NSDate *start = [sourceForTimeSuggestions dateValue];
    for (NSInteger index = 0, offset = 1800; index <= 5; ++index, offset += 1800) {
        if ([[start dateByAddingTimeInterval:offset] isEqualToDate:[textTimePicker dateValue]]) {
            [self setIndexOfSelectedTimeSuggestion:index];
            return;
        }
    }
    [self setIndexOfSelectedTimeSuggestion:NSNotFound];
}

- (void)_updateSuggestionPanelSize
{
    ++panelSizeUpdates;
    NSTableView *table = timeSuggestionTable;
    CGFloat width = [[table tableColumnWithIdentifier:@"Check"] width] + [[table tableColumnWithIdentifier:@"Time"] width];
    width += [table intercellSpacing].width + [[table tableColumnWithIdentifier:@"Duration"] width];
    width += [table intercellSpacing].width;
    NSView *content = [timeSuggestionPanel contentView];
    [content setFrameSize:NSMakeSize(width + 8, 108)];
    [table setFrame:NSMakeRect(0, 6, width, 96)];
    [timeSuggestionPanel setFrame:[timeSuggestionPanel frameRectForContentRect:[content frame]] display:YES animate:NO];
}

- (BOOL)_datePickerCell:(id)cell receivedKeyDown:(NSEvent *)event
{
    if (cell != [textTimePicker cell] || [event type] != NSKeyDown || ![timeSuggestionPanel isVisible])
        return NO;
    unichar key = [[event charactersIgnoringModifiers] characterAtIndex:0];
    NSInteger row = [timeSuggestionTable selectedRow];
    if (key == NSDownArrowFunctionKey) {
        if (row > 4) return YES;
        ++row;
    } else if (key == NSUpArrowFunctionKey) {
        if (row <= 0) return YES;
        --row;
    } else {
        return NO;
    }
    [timeSuggestionTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    [self _setTimeToSuggestionAtIndex:row];
    return YES;
}
@end

@interface TestEvent : NSObject
@property(retain) id travelDuration;
@property(retain) id travelStartLocation;
@end
@implementation TestEvent
@synthesize travelDuration, travelStartLocation;
- (void)dealloc { [travelDuration release]; [travelStartLocation release]; [super dealloc]; }
@end

@interface IIWindowController : NSObject
@property(retain) TestEvent *currentEntity;
@property NSUInteger commits;
@end
@implementation IIWindowController
@synthesize currentEntity, commits;
- (void)dealloc { [currentEntity release]; [super dealloc]; }
@end

@interface IIGadget : NSObject {
    IIWindowController *_windowController;
}
- (IIWindowController *)windowController;
@end
@implementation IIGadget
- (IIWindowController *)windowController { return _windowController; }
- (void)dealloc { [_windowController release]; [super dealloc]; }
@end

@interface NSObject (TestCALDuration)
+ (id)durationWithRawInterval:(double)seconds;
@end

// The travel time gadget and its nib menu. Tags and mappings follow 1841.1.
@interface IITravelTimeGadget : IIGadget
@property(retain) NSPopUpButton *travelTimeButton;
@property(assign) NSMenuItem *customItem;
@property int lastSelectedTag;
@property BOOL throwWhileChoosing;
@property BOOL cancelCustom;
- (void)updateTravelTimeButton;
@end

@implementation IITravelTimeGadget
@synthesize travelTimeButton, customItem, lastSelectedTag, throwWhileChoosing, cancelCustom;

- (id)init
{
    if (!(self = [super init])) return nil;
    _windowController = [[IIWindowController alloc] init];
    [_windowController setCurrentEntity:[[[TestEvent alloc] init] autorelease]];
    travelTimeButton = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 160, 20) pullsDown:NO];
    NSMenu *menu = [travelTimeButton menu];
    NSArray *titles = @[@"None", @"-", @"Calculating...", @"x minutes driving", @"x minutes walking", @"-",
        @"x minutes", @"5 minutes", @"15 minutes", @"30 minutes", @"1 hour", @"1.5 hours", @"2 hours",
        @"-", @"Custom..."];
    NSInteger tags[] = {0, -1, 1, 2, 3, -1, 4, 5, 6, 7, 8, 9, 10, -1, 11};
    for (NSUInteger i = 0; i < [titles count]; ++i) {
        if (tags[i] < 0) {
            [menu addItem:[NSMenuItem separatorItem]];
            continue;
        }
        [travelTimeButton addItemWithTitle:[titles objectAtIndex:i]];
        NSMenuItem *item = [travelTimeButton lastItem];
        [item setTag:tags[i]];
        [item setHidden:tags[i] >= 1 && tags[i] <= 4];
    }
    customItem = [menu itemWithTag:4];
    return self;
}

- (void)dealloc { [travelTimeButton release]; [super dealloc]; }

- (void)awakeFromNib
{
    // +[IIGadget updateMenuStyleForMenu:]
    for (NSMenuItem *item in [[travelTimeButton menu] itemArray])
        [item setAttributedTitle:[[[NSAttributedString alloc] initWithString:[item title]] autorelease]];
}

- (void)handleCustom
{
    if (cancelCustom) [travelTimeButton selectItemWithTag:lastSelectedTag];
}

- (void)chooseTravelTime:(id)sender
{
    NSInteger tag = [travelTimeButton selectedTag];
    if (tag == 11) {
        [self handleCustom];
        return;
    }
    [self setLastSelectedTag:(int)tag];
    if (throwWhileChoosing) [NSException raise:@"TestException" format:@"choosing"];
    NSInteger minutes = 0;
    static const NSInteger presets[] = {5, 15, 30, 60, 90, 120};
    if (tag == 4) minutes = [[[travelTimeButton selectedItem] representedObject] integerValue];
    else if (tag >= 5 && tag <= 10) minutes = presets[tag - 5];
    TestEvent *event = [_windowController currentEntity];
    if ([[event travelDuration] rawInterval] == minutes * 60 && ![event travelStartLocation]) return;
    [event setTravelDuration:[NSClassFromString(@"CALDuration") durationWithMinutes:(int)minutes]];
    [event setTravelStartLocation:nil];
    [_windowController setCommits:[_windowController commits] + 1];
    [self updateTravelTimeButton];
}

- (void)updateTravelTimeButton
{
    TestEvent *event = [_windowController currentEntity];
    id location = [event travelStartLocation];
    double raw = [[event travelDuration] rawInterval];
    [customItem setHidden:YES];
    NSInteger minutes = (NSInteger)(raw / 60);
    NSInteger tag = 4;
    if (!minutes && !location) tag = 0;
    else if (!location && minutes == 5) tag = 5;
    else if (!location && minutes == 15) tag = 6;
    else if (!location && minutes == 30) tag = 7;
    else if (!location && minutes == 60) tag = 8;
    else if (!location && minutes == 90) tag = 9;
    else if (!location && minutes == 120) tag = 10;
    if (tag == 4) {
        [customItem setHidden:NO];
        [customItem setRepresentedObject:[NSNumber numberWithInteger:minutes]];
        [customItem setTitle:location ? @"route" : [[event travelDuration] humanReadableDescriptionIncludeZero:YES abbreviate:NO]];
    }
    [travelTimeButton selectItemWithTag:tag];
    [self setLastSelectedTag:(int)[travelTimeButton selectedTag]];
}
@end

static NSEvent *Key(unichar key)
{
    NSString *characters = [NSString stringWithCharacters:&key length:1];
    return [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                        windowNumber:0 context:nil characters:characters
         charactersIgnoringModifiers:characters isARepeat:NO keyCode:0];
}

static void TestSuggestions(void)
{
    NSArray *native = [[IIDatePickerWithMiniCal _durationDescriptions] retain];
    assert(WFHCalendarInstallSuggestions());

    NSArray *durations = [IIDatePickerWithMiniCal _durationDescriptions];
    NSArray *expected = @[@"15 minutes", @"30 minutes", @"45 minutes", @"1 hour",
                          @"1.5 hours", @"2 hours", @"2.5 hours", @"3 hours"];
    assert([Strings(durations) isEqualToArray:expected]);
    assert([durations objectAtIndex:1] == [native objectAtIndex:0]);
    assert([durations objectAtIndex:7] == [native objectAtIndex:5]);
    NSDictionary *gray = [[native objectAtIndex:0] attributesAtIndex:0 effectiveRange:NULL];
    assert([[[durations objectAtIndex:0] attributesAtIndex:0 effectiveRange:NULL] isEqualToDictionary:gray]);
    assert([[[durations objectAtIndex:2] attributesAtIndex:0 effectiveRange:NULL] isEqualToDictionary:gray]);
    assert([IIDatePickerWithMiniCal _durationDescriptions] == durations);
    assert([Strings([IIDatePickerWithMiniCal _selectedDurationDescriptions]) isEqualToArray:expected]);
    [native release];

    NSDate *start = Time(9, 0);
    NSArray *times = [IIDatePickerWithMiniCal _timeDescriptionsForDate:start inTimeZone:[NSTimeZone localTimeZone]];
    assert([Strings(times) isEqualToArray:(@[@"9:15 AM", @"9:30 AM", @"9:45 AM", @"10:00 AM",
                                             @"10:30 AM", @"11:00 AM", @"11:30 AM", @"12:00 PM"])]);
    NSParagraphStyle *style = [[times objectAtIndex:2] attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    assert([style alignment] == NSRightTextAlignment);

    IIDatePickerWithMiniCal *picker = [[IIDatePickerWithMiniCal alloc] init];
    NSTableView *table = [picker timeSuggestionTable];
    assert([picker numberOfRowsInTableView:table] == 8);
    assert([picker numberOfRowsInTableView:[[[NSTableView alloc] init] autorelease]] == 0);
    [table reloadData];
    assert([table numberOfRows] == 8);
    assert([[[picker tableView:table objectValueForTableColumn:[table tableColumnWithIdentifier:@"Duration"] row:7] string]
        isEqualToString:@"3 hours"]);

    // Six rows of 16 points become eight, keeping the 6-point margins, also
    // when drawing the table resizes the panel from inside a resize.
    // Widths are Calendar's own, so only the vertical geometry is checked.
    assert([picker panelSizeUpdates] == 2);
    for (int pass = 0; pass < 3; ++pass) {
        if (pass) [picker _updateSuggestionPanelSize];
        NSRect tableFrame = [table frame];
        NSRect content = [[[picker timeSuggestionPanel] contentView] frame];
        assert(NSMinY(tableFrame) == 6 && NSHeight(tableFrame) == 128 && NSHeight(content) == 140);
        assert(NSEqualSizes([[picker timeSuggestionPanel] frame].size, content.size));
    }

    [[picker sourceForTimeSuggestions] setDateValue:start];
    [picker setSourceDate:start];
    NSDate *end = Time(9, 45);
    [picker _setTimeToSuggestionAtIndex:2];
    assert([[[picker textTimePicker] dateValue] isEqualToDate:end] && [picker timeChanges] == 1);
    [picker _updateSelectedTimeSuggestionCheckbox];
    assert([picker indexOfSelectedTimeSuggestion] == 2);
    [picker _setTimeToSuggestionAtIndex:0];
    assert([[[picker textTimePicker] dateValue] isEqualToDate:Time(9, 15)]);
    [picker _setTimeToSuggestionAtIndex:7];
    assert([[[picker textTimePicker] dateValue] isEqualToDate:Time(12, 0)] && [picker timeChanges] == 3);
    [picker _updateSelectedTimeSuggestionCheckbox];
    assert([picker indexOfSelectedTimeSuggestion] == 7);
    [picker _setTimeToSuggestionAtIndex:-1]; // Calendar's own handling: the start time.
    assert([[[picker textTimePicker] dateValue] isEqualToDate:start]);
    [[picker textTimePicker] setDateValue:Time(9, 20)];
    [picker _updateSelectedTimeSuggestionCheckbox];
    assert([picker indexOfSelectedTimeSuggestion] == NSNotFound);

    // Down Arrow walks all eight rows; Up Arrow stays native.
    id cell = [[picker textTimePicker] cell];
    [[picker timeSuggestionPanel] setTestVisible:YES];
    [table deselectAll:nil];
    NSInteger offsets[] = {15, 30, 45, 60, 90, 120, 150, 180};
    for (NSInteger row = 0; row < 8; ++row) {
        assert([picker _datePickerCell:cell receivedKeyDown:Key(NSDownArrowFunctionKey)]);
        assert([table selectedRow] == row);
        assert([[[picker textTimePicker] dateValue] isEqualToDate:[start dateByAddingTimeInterval:offsets[row] * 60]]);
    }
    assert([picker _datePickerCell:cell receivedKeyDown:Key(NSDownArrowFunctionKey)]);
    assert([table selectedRow] == 7);
    assert([picker _datePickerCell:cell receivedKeyDown:Key(NSUpArrowFunctionKey)]);
    assert([table selectedRow] == 6 && [[[picker textTimePicker] dateValue] isEqualToDate:Time(11, 30)]);
    assert(![picker _datePickerCell:cell receivedKeyDown:Key('a')]);
    assert(![picker _datePickerCell:[[picker sourceForTimeSuggestions] cell] receivedKeyDown:Key(NSDownArrowFunctionKey)]);
    [[picker timeSuggestionPanel] setTestVisible:NO];
    assert(![picker _datePickerCell:cell receivedKeyDown:Key(NSDownArrowFunctionKey)]);
    assert([table selectedRow] == 6);
    [picker release];
}

static void SetTravel(IITravelTimeGadget *gadget, double seconds, id location)
{
    TestEvent *event = [[gadget windowController] currentEntity];
    [event setTravelDuration:[NSClassFromString(@"CALDuration") durationWithRawInterval:seconds]];
    [event setTravelStartLocation:location];
    [gadget updateTravelTimeButton];
}

static double TravelSeconds(IITravelTimeGadget *gadget)
{
    return [[[[gadget windowController] currentEntity] travelDuration] rawInterval];
}

static void Choose(IITravelTimeGadget *gadget, NSInteger tag)
{
    [[gadget travelTimeButton] selectItemWithTag:tag];
    [gadget chooseTravelTime:[gadget travelTimeButton]];
}

static void TestTravelTime(void)
{
    assert(WFHCalendarInstallTravelTime());
    IITravelTimeGadget *gadget = [[IITravelTimeGadget alloc] init];
    NSPopUpButton *button = [gadget travelTimeButton];
    NSMenu *menu = [button menu];
    NSMenuItem *thirty = [menu itemWithTag:7];
    [gadget awakeFromNib];
    [gadget awakeFromNib];
    NSMenuItem *item = [menu itemWithTag:45];
    assert(item && [[menu itemArray] count] == 16);
    assert([menu indexOfItem:item] == [menu indexOfItem:thirty] + 1);
    assert([menu indexOfItemWithTag:8] == [menu indexOfItem:item] + 1);
    assert([[item title] isEqualToString:@"45 minutes"]);
    assert([[[item attributedTitle] string] isEqualToString:@"45 minutes"]);
    assert([item action] == [thirty action] && [item target] == [thirty target] && [item action]);
    assert([[item representedObject] integerValue] == 45 && ![item isHidden]);

    // Choosing 45 minutes commits through Calendar's fixed-duration path.
    IIWindowController *controller = [gadget windowController];
    Choose(gadget, 45);
    assert(TravelSeconds(gadget) == 2700 && [controller commits] == 1);
    assert([button selectedItem] == item && [item tag] == 45);
    assert([[gadget customItem] isHidden] && [gadget lastSelectedTag] == 45);
    Choose(gadget, 45);
    assert([controller commits] == 1 && [button selectedItem] == item);

    // Cancelling Custom... restores 45 minutes.
    [gadget setCancelCustom:YES];
    Choose(gadget, 11);
    assert([button selectedItem] == item);

    Choose(gadget, 7);
    assert(TravelSeconds(gadget) == 1800 && [button selectedTag] == 7 && [gadget lastSelectedTag] == 7);
    Choose(gadget, 0);
    assert(TravelSeconds(gadget) == 0 && [button selectedTag] == 0);

    // Existing events.
    SetTravel(gadget, 2700, nil);
    assert([button selectedItem] == item && [[gadget customItem] isHidden] && [gadget lastSelectedTag] == 45);
    SetTravel(gadget, 2730, nil);
    assert([button selectedItem] == item);
    SetTravel(gadget, 3000, nil);
    assert([button selectedItem] == [gadget customItem] && ![[gadget customItem] isHidden]);
    assert([[[gadget customItem] title] isEqualToString:@"50 minutes"]);
    SetTravel(gadget, 2700, @"Home");
    assert([button selectedItem] == [gadget customItem] && [[[gadget customItem] title] isEqualToString:@"route"]);
    SetTravel(gadget, 5400, nil);
    assert([button selectedTag] == 9 && [[gadget customItem] isHidden]);

    // The menu item keeps its own tag when Calendar raises.
    [gadget setThrowWhileChoosing:YES];
    BOOL raised = NO;
    @try { Choose(gadget, 45); } @catch (NSException *exception) { raised = YES; }
    assert(raised && [item tag] == 45);
    [gadget release];
}

int main(void)
{
    @autoreleasepool {
        if (!dlopen("/System/Library/PrivateFrameworks/CalendarPersistence.framework/CalendarPersistence", RTLD_NOW)) {
            fprintf(stderr, "%s\n", dlerror());
            return 1;
        }
        [NSApplication sharedApplication];
        TestSuggestions();
        TestTravelTime();
        puts("WFHCalendar runtime tests passed");
    }
    return 0;
}
