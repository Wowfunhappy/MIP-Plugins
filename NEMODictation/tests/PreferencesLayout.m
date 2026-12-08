#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <assert.h>
#include <dlfcn.h>

static void Noop(id self,SEL cmd) {}
static id Outlet(id owner,const char *name)
{
    Ivar ivar=class_getInstanceVariable(object_getClass(owner),name);
    return ivar?object_getIvar(owner,ivar):nil;
}
static NSRect ScreenFrame(NSView *view)
{
    return [[view window]convertRectToScreen:[view convertRect:[view bounds] toView:nil]];
}
int main(int argc,char **argv) { @autoreleasepool {
    assert(argc==3);
    [NSApplication sharedApplication];
    assert(dlopen(argv[1],RTLD_LAZY|RTLD_GLOBAL));
    Class prefs=objc_getClass("SODictationPreferencesViewController");
    for(NSString *name in @[@"show",@"hide",@"_syncEnableStates",@"_updateDescription"])
        class_replaceMethod(prefs,NSSelectorFromString(name),(IMP)Noop,"v@:");
    assert([[NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[2]]]load]);
    for(NSString *locale in @[@"English",@"German",@"French",@"Japanese",@"ar"]) {
        id controller=[prefs alloc];
        NSString *path=[NSString stringWithFormat:@"/System/Library/PrivateFrameworks/SpeechObjects.framework/Versions/A/Frameworks/DictationServices.framework/Versions/A/Resources/%@.lproj/DictationPreferencesView.nib",locale];
        NSNib *nib=[[NSNib alloc]initWithContentsOfURL:[NSURL fileURLWithPath:path]];
        NSArray *objects=nil; assert([nib instantiateWithOwner:controller topLevelObjects:&objects]);
        NSView *view=[controller view]; assert(view);
        NSWindow *window=[[NSWindow alloc]initWithContentRect:NSMakeRect(100,100,668,396) styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
        [window setReleasedWhenClosed:NO];
        NSView *pane=[[NSView alloc]initWithFrame:NSMakeRect(0,0,668,396)];
        [[window contentView]addSubview:pane];
        NSTabView *tabs=[[NSTabView alloc]initWithFrame:NSMakeRect(20,20,628,356)];
        NSRect tabFrame=[tabs frame];
        tabFrame.size.width+=NSWidth([view frame])-NSWidth([tabs contentRect]);
        [tabs setFrame:tabFrame];
        [pane addSubview:tabs];
        NSTabViewItem *dictation=[[NSTabViewItem alloc]initWithIdentifier:@"Dictation"];
        [dictation setLabel:@"Dictation"]; [dictation setView:view]; [tabs addTabViewItem:dictation];
        NSTabViewItem *synthesis=[[NSTabViewItem alloc]initWithIdentifier:@"TTS"];
        [synthesis setLabel:@"Text to Speech"]; [tabs addTabViewItem:synthesis];
        // Match the real speech pane's flexible embedded controller view.
        [view setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable];
        NSView *enable=Outlet(controller,"_enableLabelTextField");
        NSView *language=Outlet(controller,"_dictationLanguagePopUpButton");
        NSView *shortcut=Outlet(controller,"_dictationShortcutLabelTextField");
        CGFloat top=NSMaxY([window frame]),height=NSHeight([window frame]);
        NSRect viewBefore=[view frame],paneBefore=[pane frame],tabsBefore=[tabs frame];
        NSRect enableBefore=ScreenFrame(enable),languageBefore=ScreenFrame(language);
        CGFloat spacing=NSMidY([language frame])-NSMidY([shortcut frame]);
        [controller performSelector:sel_registerName("show")];
        assert([Outlet(controller,"_showPrivacyPanelButton")isHidden]);
        assert([Outlet(controller,"_offlineDictationOnlyCheckbox")isHidden]);
        NSUInteger help=0;
        for(NSView *child in [view subviews])
            if([child isKindOfClass:[NSButton class]] && [(NSButton *)child action]==sel_registerName("showHelp:")) {
                assert([child isHidden]); help++;
            }
        assert(help==1);
        assert(NSHeight([window frame])==height);
        assert(NSEqualRects([view frame],viewBefore) && NSEqualRects([pane frame],paneBefore) && NSEqualRects([tabs frame],tabsBefore));
        assert(fabs(NSMaxY([window frame])-top)<0.1);
        assert(NSEqualRects(ScreenFrame(enable),enableBefore));
        assert(NSMinY(ScreenFrame(language))>NSMinY(languageBefore)+40);
        assert(fabs(NSMidY([language frame])-NSMidY([shortcut frame])-spacing)<0.1);
        for(const char **name=(const char *[]){"_dictationLanguagePopUpButton","_dictationShortcutLabelTextField","_microphonePopUpButton","_enableLabelTextField",NULL};*name;name++) {
            NSRect frame=[Outlet(controller,*name)frame];
            if(!NSContainsRect([view bounds],frame)) {
                fprintf(stderr,"%s %s frame=%s bounds=%s\n",[locale UTF8String],*name,[NSStringFromRect(frame)UTF8String],[NSStringFromRect([view bounds])UTF8String]);
                return 1;
            }
        }
        NSRect languageAfter=[language frame];
        [controller performSelector:sel_registerName("_syncEnableStates")];
        [controller performSelector:sel_registerName("show")];
        assert(NSHeight([window frame])==height && NSEqualRects([language frame],languageAfter));
        [controller performSelector:sel_registerName("hide")];
        assert(NSHeight([window frame])==height && NSMaxY([window frame])==top);
        [tabs selectTabViewItem:synthesis];
        assert(NSHeight([window frame])==height);
        [tabs selectTabViewItem:dictation];
        [controller performSelector:sel_registerName("show")];
        assert(NSHeight([window frame])==height && NSEqualRects([language frame],languageAfter));
        [controller performSelector:sel_registerName("hide")];
        printf("Native %s Dictation layout and unchanged pane height: PASS\n",[locale UTF8String]);
        [window close];
    }
}return 0;}
