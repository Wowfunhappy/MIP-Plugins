// Mavericks' DictationIM owns the shortcut, HUD, sounds, input-method client,
// and text insertion. Only its recognizer factories are replaced. NEMO lives
// in a helper so its private C++ runtime never enters the Apple process.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Models.h"
#import "Meter.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

@interface NSObject (NDAppleInterfaces)
+ (id)sharedDictationPreferences;
+ (id)languageItemsFromLocaleIdentifiers:(id)locales;
- (id)initWithLocaleIdentifier:(id)locale;
- (BOOL)dictationEnabled;
- (BOOL)useOnlyOfflineDictation;
- (id)localeIdentifier;
- (id)bestMicrophoneIdentifier;
- (void)setUseOnlyOfflineDictation:(BOOL)enabled;
- (void)setDictationEnabled:(BOOL)enabled;
- (void)_syncEnableStates;
- (void)_buildLanguagePopupMenu;
- (id)beginSound;
- (id)confirmSound;
- (void)willStartRecordingWithMicrophoneIdentifier:(id)identifier;
- (void)_remuteDeviceIfMecessary;
- (BOOL)doAddSpacesForLanguage;
- (id)_adjustCapsAndSpacingForText:(id)text leadingText:(id)leading;
- (void)speechRecognizer:(id)recognizer microphoneIsPreheating:(BOOL)preheating;
- (void)speechRecognizer:(id)recognizer didChangeListeningState:(BOOL)listening;
- (void)speechRecognizer:(id)recognizer didFailWithError:(id)error;
- (void)speechRecognizer:(id)recognizer didRecognizeText:(id)text isHypothesis:(BOOL)hypothesis;
- (void)speechRecognizer:(id)recognizer didSyncWithNewLanguage:(BOOL)changed;
- (void)speechRecognizerDidFinishRecognition:(id)recognizer;
- (void)speechRecognizerDidHearSpeech:(id)recognizer;
- (id)leadingAttributedStringAtInsertionForSpeechRecognizer:(id)recognizer excludePersonalData:(BOOL)exclude;
@end

static id NDPrefs(void) { return [objc_getClass("SODictationPreferences") sharedDictationPreferences]; }
static Ivar NDIvar(id object, const char *name) { return class_getInstanceVariable(object_getClass(object), name); }
static id NDDelegate(id owner) { Ivar ivar=NDIvar(owner,"_delegate"); return ivar?object_getIvar(owner,ivar):nil; }
static void NDSetListening(id owner, BOOL listening)
{
    Ivar ivar=NDIvar(owner,"_isListening");
    if (ivar) *(BOOL *)((char *)owner+ivar_getOffset(ivar))=listening;
}
static void NDSetLocale(id owner, NSString *locale)
{
    Ivar ivar=NDIvar(owner,"_currentLocaleIdentifier");
    if (!ivar) return;
    id previous=object_getIvar(owner,ivar);
    object_setIvar(owner,ivar,[locale copy]); [previous release];
}

@interface NDCoordinator : NSObject {
@public
    id owner; // The shared recognizer owns this associated object.
    NSTask *helper;
    NSString *loadedModelPath;
    NSFileHandle *input;
    NSFileHandle *output;
    NSMutableData *messages;
    NSString *leadingText;
    NSString *lastText;
    NSString *sessionLanguage;
    NSUInteger session;
    BOOL helperMayUseGPU;
    BOOL ready;
    BOOL pendingStart;
    BOOL captureRequested;
    BOOL capturing;
    BOOL stopping;
    BOOL heardSpeech;
    BOOL enhanced;
    float level;
    NSTimer *limitTimer;
    NSTimer *idleTimer;
    NSTimer *watchdog;
}
- (void)prepare;
- (void)start;
- (void)stop;
- (void)cancel;
- (void)send:(NSDictionary *)message;
- (void)handle:(NSDictionary *)message;
- (void)fail:(NSError *)error;
- (void)closeHelper;
- (float)meterLevel;
- (NSString *)cpuOnlyFlagPath;
- (BOOL)usesCPUOnly;
- (void)useCPUOnly;
@end

static char NDStateKey;
static NDCoordinator *NDState(id owner)
{
    @synchronized(owner) {
        NDCoordinator *state=objc_getAssociatedObject(owner,&NDStateKey);
        if (!state) {
            state=[[[NDCoordinator alloc] init] autorelease]; state->owner=owner;
            objc_setAssociatedObject(owner,&NDStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return state;
    }
}
static NSError *NDError(NSString *message)
{
    return [NSError errorWithDomain:@"NEMODictation" code:1 userInfo:@{NSLocalizedDescriptionKey:message?:@"Dictation failed."}];
}
static NSString *NDModelSentenceCase(NSString *text, NSString *language)
{
    NSCharacterSet *spaces=[NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSCharacterSet *openers=[NSCharacterSet characterSetWithCharactersInString:@"\"'‘“([{«¿¡"];
    NSUInteger index=0;
    while(index<[text length]) {
        unichar ch=[text characterAtIndex:index];
        if(![spaces characterIsMember:ch] && ![openers characterIsMember:ch]) break;
        index++;
    }
    if(index==[text length]) return text;
    NSLocale *locale=[NSLocale localeWithLocaleIdentifier:language?:@"en-US"];
    NSRange rest=NSMakeRange(index,[text length]-index);
    NSRange end=[text rangeOfCharacterFromSet:[[NSCharacterSet letterCharacterSet]invertedSet] options:0 range:rest];
    NSString *word=[text substringWithRange:NSMakeRange(index,end.location==NSNotFound?rest.length:end.location-index)];
    // Keep model-supplied names/acronyms such as iPhone, macOS and NASA.
    if(![word isEqual:[word lowercaseStringWithLocale:locale]]) return text;
    NSRange first=[text rangeOfComposedCharacterSequenceAtIndex:index];
    NSString *upper=[[text substringWithRange:first]uppercaseStringWithLocale:locale];
    return [text stringByReplacingCharactersInRange:first withString:upper];
}
@implementation NDCoordinator
- (id)init
{
    if ((self=[super init])) level=NDSilentMeterLevel;
    return self;
}
- (float)meterLevel { return level; }
- (void)invalidateTimers
{
    [limitTimer invalidate]; [limitTimer release]; limitTimer=nil;
    [watchdog invalidate]; [watchdog release]; watchdog=nil;
}
- (void)scheduleIdle
{
    [idleTimer invalidate]; [idleTimer release];
    idleTimer=[[NSTimer scheduledTimerWithTimeInterval:120 target:self selector:@selector(idle:) userInfo:nil repeats:NO] retain];
}
- (void)idle:(NSTimer *)timer
{
    if (!pendingStart && !capturing && !stopping) [self closeHelper];
}
- (void)timedOut:(NSTimer *)timer
{
    [self fail:NDError(@"The dictation recognizer stopped responding.")]; [self closeHelper];
}
- (void)autoStop:(NSTimer *)timer { [self stop]; }
- (void)closeHelper
{
    ready=NO;
    [idleTimer invalidate]; [idleTimer release]; idleTimer=nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSFileHandleReadCompletionNotification object:output];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSTaskDidTerminateNotification object:helper];
    @try { [input closeFile]; } @catch (id exception) {}
    [input release]; input=nil;
    @try { [output closeFile]; } @catch (id exception) {}
    [output release]; output=nil;
    [loadedModelPath release]; loadedModelPath=nil;
    if ([helper isRunning]) [helper terminate];
    [helper release]; helper=nil;
    [messages release]; messages=nil;
}
- (void)prepare
{
    NSAssert([NSThread isMainThread],@"Recognizer state belongs to the main thread");
    if (!pendingStart) return;
    [idleTimer invalidate];
    NSString *model=NDBundledModel([NSBundle bundleForClass:[self class]],sessionLanguage);
    if (!model) { [self fail:NDError(@"The dictation model is missing from the plugin. Reinstall NEMODictation.")]; return; }
    if (helper && ![loadedModelPath isEqual:model]) [self closeHelper];
    if (ready) { [self beginCapture]; return; }
    if (!helper) [self launchHelper:model];
}
// A per-user flag in /private/tmp, which OS X empties when it starts up. After a
// helper that could use the GPU crashes, helpers use only the CPU until a restart.
- (NSString *)cpuOnlyFlagPath
{
    return [NSString stringWithFormat:@"/private/tmp/Wowfunhappy.NEMODictation.%u.cpu-only",(unsigned)getuid()];
}
- (BOOL)usesCPUOnly
{
    const char *path=[[self cpuOnlyFlagPath] fileSystemRepresentation];
    struct stat info;
    if (lstat(path,&info) || !S_ISREG(info.st_mode) || info.st_uid!=getuid()) return NO;
    // The daily cleanup of /tmp removes files unused for three days.
    utimes(path,NULL);
    return YES;
}
- (void)useCPUOnly
{
    int file=open([[self cpuOnlyFlagPath] fileSystemRepresentation],O_WRONLY|O_CREAT|O_NOFOLLOW,0600);
    if (file>=0) close(file);
}
- (void)launchHelper:(NSString *)model
{
    NSBundle *bundle=[NSBundle bundleForClass:[self class]];
    [loadedModelPath release]; loadedModelPath=[model copy];
    helperMayUseGPU=![self usesCPUOnly];
    helper=[[NSTask alloc] init];
    [helper setLaunchPath:[[bundle resourcePath] stringByAppendingPathComponent:@"NEMO/bin/nemo-dictation-helper"]];
    [helper setArguments:helperMayUseGPU?@[model]:@[model,@"--cpu"]]; [helper setEnvironment:NDEnvironment()];
    NSPipe *in=[NSPipe pipe], *out=[NSPipe pipe];
    [helper setStandardInput:in]; [helper setStandardOutput:out];
    // NEMO diagnostics never contain microphone samples; keep them out of the
    // host application's stdout and avoid filling an unread stderr pipe.
    [helper setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    input=[[in fileHandleForWriting] retain]; output=[[out fileHandleForReading] retain]; messages=[[NSMutableData alloc] init];
    // A helper crash must become a recognition error, never SIGPIPE in DictationIM.
    fcntl([input fileDescriptor], F_SETNOSIGPIPE, 1);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(read:) name:NSFileHandleReadCompletionNotification object:output];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(exited:) name:NSTaskDidTerminateNotification object:helper];
    @try {
        [helper launch];
        [output readInBackgroundAndNotify];
        [watchdog invalidate]; [watchdog release];
        watchdog=[[NSTimer scheduledTimerWithTimeInterval:180 target:self selector:@selector(timedOut:) userInfo:nil repeats:NO] retain];
    } @catch (NSException *exception) { [self fail:NDError([exception reason])]; [self closeHelper]; }
}
// The helper ended without being asked to. A crash while it could use the GPU
// makes later helpers use only the CPU, and a start that was waiting for this
// helper continues on one.
- (void)helperEnded
{
    BOOL active=pendingStart||capturing||stopping, starting=!ready;
    BOOL crashed=helperMayUseGPU && [helper terminationReason]==NSTaskTerminationReasonUncaughtSignal;
    [self closeHelper];
    if (crashed) {
        NSLog(@"NEMODictation: the recognizer crashed; it uses only the CPU until the Mac restarts.");
        [self useCPUOnly];
        if (starting && pendingStart) { [self prepare]; return; }
    }
    if (active) [self fail:NDError(@"The dictation recognizer exited unexpectedly.")];
}
- (void)exited:(NSNotification *)notification
{
    if (![NSThread isMainThread]) { [self performSelectorOnMainThread:_cmd withObject:notification waitUntilDone:NO]; return; }
    if ([notification object]!=helper) return;
    [self helperEnded];
}
- (void)read:(NSNotification *)notification
{
    if ([notification object]!=output) return;
    NSData *data=[[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if (![data length]) {
        // Its exit status says how the helper ended. Until NSTask has collected
        // it, exited: handles the end.
        if (![helper isRunning]) [self helperEnded];
        return;
    }
    [messages appendData:data];
    if ([messages length]>1024*1024) { [self fail:NDError(@"Invalid response from the dictation recognizer.")]; [self closeHelper]; return; }
    for (;;) {
        const char *bytes=[messages bytes]; const char *newline=memchr(bytes,'\n',[messages length]);
        if (!newline) break;
        NSUInteger length=newline-bytes;
        NSData *line=[NSData dataWithBytes:bytes length:length];
        [messages replaceBytesInRange:NSMakeRange(0,length+1) withBytes:NULL length:0];
        id message=[NSJSONSerialization JSONObjectWithData:line options:0 error:NULL];
        if ([message isKindOfClass:[NSDictionary class]]) [self handle:message];
        if (!helper) return;
    }
    [[notification object] readInBackgroundAndNotify];
}
- (void)send:(NSDictionary *)message
{
    if (!input) return;
    NSMutableData *data=[[[NSJSONSerialization dataWithJSONObject:message options:0 error:NULL] mutableCopy] autorelease];
    [data appendBytes:"\n" length:1];
    @try { [input writeData:data]; } @catch (NSException *exception) { [self closeHelper]; [self fail:NDError(@"The dictation recognizer disconnected.")]; }
}
- (void)start
{
    if (pendingStart||capturing||stopping) [self cancel];
    ++session; pendingStart=YES; captureRequested=NO; heardSpeech=NO; stopping=NO; level=NDSilentMeterLevel;
    enhanced=YES;
    [sessionLanguage release]; sessionLanguage=[NDLanguage([NDPrefs() localeIdentifier]?:@"en_US") copy];
    if (!sessionLanguage) { [self fail:NDError(@"The selected dictation language is not supported.")]; return; }
    [NDDelegate(owner) speechRecognizer:owner microphoneIsPreheating:YES];
    [self prepare];
}
- (void)beginCapture
{
    if (!pendingStart || captureRequested) return;
    captureRequested=YES;
    [watchdog invalidate]; [watchdog release];
    watchdog=[[NSTimer scheduledTimerWithTimeInterval:20 target:self selector:@selector(timedOut:) userInfo:nil repeats:NO] retain];
    NSString *mic=[NDPrefs() bestMicrophoneIdentifier];
    [owner willStartRecordingWithMicrophoneIdentifier:mic];
    [[owner beginSound] play];
    [self send:@{@"command":@"start",@"id":@(session),@"language":sessionLanguage?:@"en-US",
                @"microphone":mic?:@"",@"streaming":@(enhanced)}];
}
- (void)stop
{
    if (pendingStart) { [self cancel]; return; }
    if (!capturing || stopping) return;
    stopping=YES;
    [limitTimer invalidate];
    [self send:@{@"command":@"stop",@"id":@(session)}];
    [watchdog invalidate]; [watchdog release];
    watchdog=[[NSTimer scheduledTimerWithTimeInterval:120 target:self selector:@selector(timedOut:) userInfo:nil repeats:NO] retain];
    [[owner confirmSound] play];
}
- (void)cancel
{
    BOOL wasActive=pendingStart||capturing||stopping;
    [self send:@{@"command":@"cancel",@"id":@(session)}];
    ++session;
    pendingStart=capturing=stopping=NO; level=NDSilentMeterLevel; NDSetListening(owner,NO);
    [self invalidateTimers];
    [leadingText release]; leadingText=nil; [lastText release]; lastText=nil;
    [owner _remuteDeviceIfMecessary];
    if (wasActive) {
        [NDDelegate(owner) speechRecognizer:owner microphoneIsPreheating:NO];
        [NDDelegate(owner) speechRecognizer:owner didFailWithError:nil];
    }
    if (helper) [self scheduleIdle];
}
- (void)fail:(NSError *)error
{
    BOOL wasActive=pendingStart||capturing||stopping;
    if (helper) [self send:@{@"command":@"cancel",@"id":@(session)}];
    ++session; pendingStart=capturing=stopping=NO; level=NDSilentMeterLevel;
    NDSetListening(owner,NO); [owner _remuteDeviceIfMecessary]; [self invalidateTimers];
    [leadingText release]; leadingText=nil; [lastText release]; lastText=nil;
    if (error) NSLog(@"NEMODictation: %@",[error localizedDescription]);
    if (wasActive) {
        [NDDelegate(owner) speechRecognizer:owner microphoneIsPreheating:NO];
        [NDDelegate(owner) speechRecognizer:owner didFailWithError:error];
    }
    if (helper) [self scheduleIdle];
}
- (void)handle:(NSDictionary *)message
{
    NSString *event=message[@"event"];
    if ([event isEqual:@"ready"]) {
        ready=YES; [watchdog invalidate]; [watchdog release]; watchdog=nil;
        if (pendingStart) [self beginCapture]; else [self scheduleIdle];
        return;
    }
    if ([event isEqual:@"error"] && [message[@"id"] unsignedIntegerValue]==0) {
        [self fail:NDError(message[@"message"])]; [self closeHelper]; return;
    }
    if ([message[@"id"] unsignedIntegerValue]!=session || !(pendingStart||capturing||stopping)) return;
    if ([event isEqual:@"begin"]) {
        pendingStart=NO; capturing=YES; NDSetListening(owner,YES);
        [watchdog invalidate]; [watchdog release]; watchdog=nil;
        [NDDelegate(owner) speechRecognizer:owner microphoneIsPreheating:NO];
        [NDDelegate(owner) speechRecognizer:owner didChangeListeningState:YES];
        if (!enhanced) limitTimer=[[NSTimer scheduledTimerWithTimeInterval:30 target:self selector:@selector(autoStop:) userInfo:nil repeats:NO] retain];
    } else if ([event isEqual:@"meter"]) {
        level=[message[@"level"] floatValue];
        if (level>-54.0f && !heardSpeech) { heardSpeech=YES; [NDDelegate(owner) speechRecognizerDidHearSpeech:owner]; }
    } else if ([event isEqual:@"end"]) {
        capturing=NO; level=NDSilentMeterLevel; NDSetListening(owner,NO); [owner _remuteDeviceIfMecessary];
        [NDDelegate(owner) speechRecognizer:owner didChangeListeningState:NO];
    } else if ([event isEqual:@"hypothesis"] || [event isEqual:@"final"]) {
        BOOL hypothesis=[event isEqual:@"hypothesis"];
        NSString *text=message[@"text"];
        if (![text isKindOfClass:[NSString class]]) return;
        if (!leadingText) {
            NSString *context=[[NDDelegate(owner) leadingAttributedStringAtInsertionForSpeechRecognizer:owner excludePersonalData:NO] string];
            // Apple returns nil at the start of an empty field. Freeze that
            // as empty, so later hypotheses never become their own context.
            leadingText=[(context?:@"") copy];
        }
        // Apple's recognizer supplies sentence-cased utterances to this routine;
        // NEMO can start one lowercase. Adapt that input, then let Apple decide
        // casing and spacing from the insertion context. Empty input is invalid
        // for Apple's routine, but is a valid NEMO result after silence.
        NSString *adjusted=@"";
        if([text length]) {
            text=NDModelSentenceCase(text,sessionLanguage);
            adjusted=[owner _adjustCapsAndSpacingForText:text leadingText:leadingText?:@""];
        }
        if ([adjusted length] || [lastText length]) {
            NSAttributedString *attributed=[[[NSAttributedString alloc] initWithString:adjusted?:@""] autorelease];
            [NDDelegate(owner) speechRecognizer:owner didRecognizeText:attributed isHypothesis:hypothesis];
        }
        [lastText release]; lastText=[adjusted copy];
        if (!hypothesis) { [leadingText release]; leadingText=nil; [lastText release]; lastText=nil; }
    } else if ([event isEqual:@"done"]) {
        pendingStart=capturing=stopping=NO; level=NDSilentMeterLevel; NDSetListening(owner,NO); [self invalidateTimers];
        [NDDelegate(owner) speechRecognizerDidFinishRecognition:owner]; [self scheduleIdle];
    } else if ([event isEqual:@"error"]) {
        [self fail:NDError(message[@"message"])];
    }
}
- (void)dealloc
{
    [self closeHelper]; [self invalidateTimers];
    [leadingText release]; [lastText release]; [sessionLanguage release]; [super dealloc];
}
@end

// These methods are copied onto a runtime-created DSRCloudSpeechRecognizer
// subclass. It has Apple's actual superclass layout; no private ivar sizes are
// guessed and no private classes are statically linked into System Preferences.
@interface NDRecognizerMethods : NSObject @end
@implementation NDRecognizerMethods
- (void)_runLocalSRThread {} // Never initialize Apple's obsolete local engine.
- (id)_connection { return nil; } // No Apple recognition or correction traffic.
- (BOOL)isEnabled { return [NDPrefs() dictationEnabled]; }
- (BOOL)isAvailable { return YES; }
- (BOOL)isReadyForSelectedLanguage { return YES; } // No Apple language installation is needed.
- (BOOL)doesSystemLanguageHaveAnySupport { return YES; }
- (BOOL)startLMAdaptation { return NO; }
- (BOOL)isStreamingEnabled { return YES; }
- (long long)recognizerType { return 2; }
- (NSArray *)supportedLanguages { return NDLocales(); }
- (void)displayPendingUserNotification {}
- (void)sendSpeechCorrection:(id)text forIdentifier:(id)identifier {}
- (float)meterLevel { return [NDState(self) meterLevel]; }
- (void)_syncDictationLanguage
{
    NSString *locale=[[NDPrefs() localeIdentifier] stringByReplacingOccurrencesOfString:@"-" withString:@"_"]?:@"en_US";
    Ivar ivar=NDIvar(self,"_currentLocaleIdentifier"); NSString *previous=ivar?object_getIvar(self,ivar):nil;
    BOOL changed=previous && ![previous isEqual:locale]; NDSetLocale(self,locale);
    if (changed) dispatch_async(dispatch_get_main_queue(), ^{
        [NDState(self) cancel]; [NDDelegate(self) speechRecognizer:self didSyncWithNewLanguage:YES];
    });
}
- (void)syncAvailableLanguages { [self _syncDictationLanguage]; }
- (void)preheatUsingMicrophoneIdentifier:(id)identifier
{
    dispatch_async(dispatch_get_main_queue(), ^{ if([NDPrefs() dictationEnabled]) [NDState(self) prepare]; });
}
- (void)startListeningForClientBundleIdentifier:(id)bundle clientBundleVersion:(id)version fieldIdentifier:(id)field returnKeyType:(int)key
{
    NDCoordinator *state=NDState(self);
    NSUInteger token=state->session;
    dispatch_async(dispatch_get_main_queue(), ^{ if (state->session==token) [state start]; });
}
- (void)stopListening { dispatch_async(dispatch_get_main_queue(), ^{ [NDState(self) stop]; }); }
- (void)cancelListening { dispatch_async(dispatch_get_main_queue(), ^{ [NDState(self) cancel]; }); }
- (void)endSession { dispatch_async(dispatch_get_main_queue(), ^{ [NDState(self) cancel]; [NDState(self) closeHelper]; }); }
@end

static id NDShared(id self, SEL cmd)
{
    static id recognizer;
    @synchronized([NDCoordinator class]) {
        if (!recognizer) recognizer=[[objc_getClass("NEMODictationRecognizer") alloc] init];
    }
    return recognizer;
}
static void NDChooseType(id self, SEL cmd, long long type) {}
static BOOL NDNo(id self, SEL cmd) { return NO; }
static BOOL NDYes(id self, SEL cmd) { return YES; }
static BOOL NDNoLanguageDownload(id self, SEL cmd, id locale) { return NO; }
static id NDLanguageList(id self, SEL cmd) { return NDLocales(); }
static id NDNoLanguageItems(id self, SEL cmd) { return @[]; }
static id NDLanguageItems(id self, SEL cmd)
{
    // Native initializers consult downloadableLocalSRLanguageItems for Apple
    // package tags. That hook returns an empty list: our models are bundled.
    NSMutableArray *items=[NSMutableArray array];
    for (NSString *locale in NDLocales()) {
        id item=[[[objc_getClass("SOSRLanguageItem") alloc] initWithLocaleIdentifier:locale] autorelease];
        if (item) [items addObject:item];
    }
    return items;
}
static BOOL NDReplace(Class cls, BOOL meta, const char *name, IMP replacement)
{
    if (!cls) return NO;
    Class target=meta?object_getClass(cls):cls; SEL sel=sel_registerName(name);
    Method method=class_getInstanceMethod(target,sel); if(!method)return NO;
    class_replaceMethod(target,sel,replacement,method_getTypeEncoding(method)); return YES;
}

static id NDOutlet(id controller, const char *name)
{
    Ivar ivar=NDIvar(controller,name);
    return ivar?object_getIvar(controller,ivar):nil;
}

static IMP NDOriginalIntroShow;
static IMP NDOriginalPreferencesSync;
static IMP NDOriginalPreferencesDescription;
static IMP NDOriginalPreferencesShow;
static IMP NDOriginalShowMicrophone;
static char NDIntroCompactedKey;
static char NDPreferencesRowsShiftedKey;

static void NDIntroShow(id self, SEL cmd, BOOL invokedByHotkey)
{
    NSButton *checkbox=NDOutlet(self,"_useOfflineDictationButton");
    NSTextField *description=NDOutlet(self,"_offlineDictationDescriptionText");
    if (checkbox && description) {
        // Leave Apple's confirmation, buttons, shortcut hint, and enable/disable
        // behavior intact. NEMO always uses the local, streaming path.
        [checkbox setState:NSOnState]; [checkbox setHidden:YES]; [description setHidden:YES];
        NSWindow *window=NDOutlet(self,"_enablingAlertWindow");
        NSView *content=[window contentView];
        if (!objc_getAssociatedObject(self,&NDIntroCompactedKey) &&
            [checkbox superview]==content && [description superview]==content && ![content isFlipped]) {
            NSRect removed=NSUnionRect([checkbox frame],[description frame]);
            CGFloat height=NSHeight(removed);
            if (height>0 && NSHeight([content frame])-height>80) {
                BOOL autoresizes=[content autoresizesSubviews];
                [content setAutoresizesSubviews:NO];
                NSRect frame=[window frame]; frame.origin.y+=height; frame.size.height-=height;
                [window setFrame:frame display:NO];
                for (NSView *view in [content subviews]) {
                    if (view!=checkbox && view!=description && NSMaxY([view frame])>NSMaxY(removed)) {
                        NSPoint origin=[view frame].origin; origin.y-=height; [view setFrameOrigin:origin];
                    }
                }
                [content setAutoresizesSubviews:autoresizes];
                objc_setAssociatedObject(self,&NDIntroCompactedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    ((void (*)(id,SEL,BOOL))NDOriginalIntroShow)(self,cmd,invokedByHotkey);
}

static void NDHideEnhancedPreferences(id controller)
{
    [NDOutlet(controller,"_offlineDictationOnlyCheckbox") setHidden:YES];
    [NDOutlet(controller,"_offlineDictationDescTextField") setHidden:YES];
    [NDOutlet(controller,"_showPrivacyPanelButton") setHidden:YES];
    if(![controller respondsToSelector:@selector(view)]) return;
    NSView *view=[controller view];
    for(NSView *child in [view subviews])
        if([child isKindOfClass:[NSButton class]] && [(NSButton *)child action]==@selector(showHelp:)) [child setHidden:YES];
    if(objc_getAssociatedObject(controller,&NDPreferencesRowsShiftedKey)) return;
    NSView *language=NDOutlet(controller,"_dictationLanguagePopUpButton");
    NSView *shortcutLabel=NDOutlet(controller,"_dictationShortcutLabelTextField");
    NSView *enableLabel=NDOutlet(controller,"_enableLabelTextField");
    if(!language || !shortcutLabel || !enableLabel || [view isFlipped] || [language superview]!=view) return;
    // Locate the native Language label by its row, without depending on its
    // localized text. Use Apple's existing row spacing to close the gap.
    BOOL mirrored=NSMinX([language frame])<NSMinX([shortcutLabel frame]);
    NSView *languageLabel=nil;
    for(NSView *child in [view subviews])
        if([child isKindOfClass:[NSTextField class]] &&
           (mirrored?NSMinX([child frame])>=NSMaxX([language frame])-1:NSMaxX([child frame])<=NSMinX([language frame])+1) &&
           fabs(NSMidY([child frame])-NSMidY([language frame]))<4) languageLabel=child;
    if(!languageLabel) return;
    CGFloat spacing=NSMinY([languageLabel frame])-NSMinY([shortcutLabel frame]);
    CGFloat shift=NSMinY([enableLabel frame])-NSMinY([languageLabel frame])-spacing;
    if(spacing<=0 || shift<=0 || shift>NSHeight([view frame])/2) return;
    CGFloat left=MIN(NSMinX([languageLabel frame]),NSMinX([shortcutLabel frame]));
    CGFloat right=MAX(NSMaxX([languageLabel frame]),NSMaxX([shortcutLabel frame]));
    CGFloat top=NSMaxY([language frame])+1;
    NSMutableArray *rows=[NSMutableArray array];
    for(NSView *child in [view subviews]) {
        if((mirrored?NSMaxX([child frame])>right+1:NSMinX([child frame])<left-1) || NSMaxY([child frame])>top ||
           child==NDOutlet(controller,"_showPrivacyPanelButton") ||
           ([child isKindOfClass:[NSButton class]] && [(NSButton *)child action]==@selector(showHelp:))) continue;
        [rows addObject:child];
    }
    for(NSView *child in rows) {
        NSPoint origin=[child frame].origin; origin.y+=shift; [child setFrameOrigin:origin];
    }
    objc_setAssociatedObject(controller,&NDPreferencesRowsShiftedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void NDPreferencesShow(id self, SEL cmd)
{
    ((void (*)(id,SEL))NDOriginalPreferencesShow)(self,cmd);
    NDHideEnhancedPreferences(self);
}
static void NDPreferencesSync(id self, SEL cmd)
{
    ((void (*)(id,SEL))NDOriginalPreferencesSync)(self,cmd);
    NDHideEnhancedPreferences(self);
}
static void NDPreferencesDescription(id self, SEL cmd)
{
    ((void (*)(id,SEL))NDOriginalPreferencesDescription)(self,cmd);
    NDHideEnhancedPreferences(self);
}
static void NDShowMicrophone(id self, SEL cmd)
{
    NDCoordinator *state=NDState(NDShared(nil,NULL));
    if (!state->capturing) {
        // Apple's HUD initially assumes recording starts immediately. Until
        // NEMO has actually opened capture, keep its existing waiting state.
        [self performSelector:@selector(_showPreHeatWait)];
        return;
    }
    ((void (*)(id,SEL))NDOriginalShowMicrophone)(self,cmd);
}
static void NDWrap(Class cls, const char *name, IMP replacement, IMP *original)
{
    Method method=cls?class_getInstanceMethod(cls,sel_registerName(name)):NULL;
    if (method && !*original) { *original=method_getImplementation(method); NDReplace(cls,NO,name,replacement); }
}

@interface NEMODictation : NSObject @end
@implementation NEMODictation
+ (void)load
{
    @autoreleasepool {
        // MIP loads us during application startup. Never pull in the speech
        // frameworks from +load: their dependencies can reenter dyld before
        // System Preferences is initialized. DictationIM already links them;
        // System Preferences loads them when its Dictation pane is opened.
        [[NSNotificationCenter defaultCenter]addObserver:self selector:@selector(bundleDidLoad:) name:NSBundleDidLoadNotification object:nil];
        [self installAvailableHooks];
    }
}
+ (void)bundleDidLoad:(NSNotification *)notification
{
    [self installAvailableHooks];
}
+ (void)installAvailableHooks
{
    @synchronized(self) {
        Class cloud=objc_getClass("DSRCloudSpeechRecognizer"), base=objc_getClass("DSRSpeechRecognizer");
        if (cloud || base) {
            const char *required[]={"_delegate","_currentLocaleIdentifier","_isListening",NULL};
            if (!cloud || !base || !class_getInstanceMethod(cloud,@selector(_adjustCapsAndSpacingForText:leadingText:))) return;
            for (int i=0;required[i];i++) if(!class_getInstanceVariable(base,required[i])) {
                NSLog(@"NEMODictation: incompatible DictationIM layout."); return;
            }
        }
        Class preferences=objc_getClass("SODictationPreferences");
        NDReplace(preferences,YES,"networkBasedDictationSupportedLanguages",(IMP)NDLanguageList);
        NDReplace(preferences,NO,"doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:",(IMP)NDNoLanguageDownload);
        NDReplace(preferences,NO,"shouldAttemptBackgroundLanguageDownloadForLocaleIdentifier:",(IMP)NDNoLanguageDownload);
        // Read as local mode without rewriting the user's stored settings. The
        // master dictationEnabled preference remains Apple's enable/disable switch.
        NDReplace(preferences,NO,"useOnlyOfflineDictation",(IMP)NDYes);
        Class preferencesController=objc_getClass("SODictationPreferencesViewController");
        NDWrap(preferencesController,"_syncEnableStates",(IMP)NDPreferencesSync,&NDOriginalPreferencesSync);
        NDWrap(preferencesController,"_updateDescription",(IMP)NDPreferencesDescription,&NDOriginalPreferencesDescription);
        NDWrap(preferencesController,"show",(IMP)NDPreferencesShow,&NDOriginalPreferencesShow);
        NDWrap(objc_getClass("DSRIntroAlertControllerBase"),"showIntroAlert:",(IMP)NDIntroShow,&NDOriginalIntroShow);
        Class item=objc_getClass("SOSRLanguageItem");
        NDReplace(item,YES,"availableLocalRecognizerLanguageItems",(IMP)NDLanguageItems);
        NDReplace(item,YES,"downloadableLocalSRLanguageItems",(IMP)NDNoLanguageItems);
        if (!cloud || !base || objc_getClass("NEMODictationRecognizer")) return;
        Class recognizer=objc_allocateClassPair(cloud,"NEMODictationRecognizer",0);
        if (!recognizer) return;
        unsigned count=0; Method *methods=class_copyMethodList([NDRecognizerMethods class],&count);
        for(unsigned i=0;i<count;i++) class_addMethod(recognizer,method_getName(methods[i]),method_getImplementation(methods[i]),method_getTypeEncoding(methods[i]));
        free(methods); objc_registerClassPair(recognizer);
        NDReplace(base,YES,"sharedDSRSpeechRecognizer",(IMP)NDShared);
        NDReplace(base,YES,"sharedDSRLocalSpeechRecognizer",(IMP)NDShared);
        NDReplace(base,YES,"sharedDSRCloudSpeechRecognizer",(IMP)NDShared);
        NDReplace(base,YES,"useSpeechRecognizerType:",(IMP)NDChooseType);
        NDWrap(objc_getClass("DSRDictationWindowController"),"_showMicrophone",(IMP)NDShowMicrophone,&NDOriginalShowMicrophone);
        NDReplace(objc_getClass("DSRApplicationDelegate"),NO,"shouldSuggestOfflineUpgrade",(IMP)NDNo);
    }
}
@end
