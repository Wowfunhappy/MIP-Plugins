#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "../Models.h"
#import "../Meter.h"
#include <dlfcn.h>
#include <assert.h>
#include <unistd.h>

@interface NSObject (NDTests)
+ (id)sharedDSRSpeechRecognizer;
+ (id)networkBasedDictationSupportedLanguages;
+ (id)availableLocalRecognizerLanguageItems;
+ (id)downloadableLocalSRLanguageItems;
+ (id)sharedDSRLocalSpeechRecognizer;
+ (id)sharedDSRCloudSpeechRecognizer;
- (void)setDelegate:(id)delegate;
- (BOOL)isEnabled;
- (BOOL)isListening;
- (BOOL)isStreamingEnabled;
- (BOOL)isReadyForSelectedLanguage;
- (float)meterLevel;
- (float)_currentMicPowerLevel;
- (float)_currentRawMicPowerLevel;
- (void)_resetRunningPowerLevels;
- (void)setMeterValueProviderTarget:(id)target;
- (id)supportedLanguages;
- (id)currentLocaleIdentifier;
- (id)_adjustCapsAndSpacingForText:(id)text leadingText:(id)leading;
- (void)start;
- (void)stop;
- (void)cancel;
- (void)handle:(id)message;
- (BOOL)doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:(id)locale;
@end

@interface NDTestCoordinator : NSObject
- (void)start;
- (void)stop;
- (void)cancel;
- (void)handle:(id)message;
- (float)meterLevel;
@end

@interface Preferences : NSObject
@property BOOL enabled;
@property BOOL enhanced;
@property(copy) NSString *locale;
@end
@implementation Preferences
@synthesize enabled,enhanced,locale;
- (BOOL)dictationEnabled { return enabled; }
- (BOOL)useOnlyOfflineDictation { return enhanced; }
- (void)setUseOnlyOfflineDictation:(BOOL)value { enhanced=value; }
- (id)localeIdentifier { return locale; }
- (id)bestMicrophoneIdentifier { return nil; }
- (void)dealloc { [locale release]; [super dealloc]; }
@end
static Preferences *preferences;
static id TestPreferences(id self, SEL cmd) { return preferences; }
static void NoAudio(id self, SEL cmd) {}
static id NoSound(id self, SEL cmd) { return nil; }
static void NoPrepare(id self, SEL cmd) {}
static NSUInteger prematureMicrophones, waitingDisplays;
static void ShowMicrophone(id self, SEL cmd) { prematureMicrophones++; }
static void ShowWait(id self, SEL cmd) { waitingDisplays++; }
static NSString *preparedModel;
static NSUInteger capturesStarted;
static void CaptureModel(id self, SEL cmd, NSString *path)
{
    [preparedModel release]; preparedModel=[path copy];
}
static void CountCapture(id self, SEL cmd) { capturesStarted++; }

@interface FakeModelHelper : NSObject @end
@implementation FakeModelHelper
- (BOOL)isRunning { return NO; }
@end

@interface CrashedHelper : FakeModelHelper @end
@implementation CrashedHelper
- (NSTaskTerminationReason)terminationReason { return NSTaskTerminationReasonUncaughtSignal; }
@end
static NSString *flagPath;
static id TestFlagPath(id self, SEL cmd) { return flagPath; }

@interface ResponseHandle : NSObject
@property NSUInteger reads;
@end
@implementation ResponseHandle
@synthesize reads;
- (void)readInBackgroundAndNotify { reads++; }
- (void)closeFile {}
@end

@interface Delegate : NSObject
@property(retain) NSMutableArray *events;
@property(retain) NSMutableArray *texts;
@property(copy) NSString *leading;
@property NSUInteger contextRequests;
@end
@implementation Delegate
@synthesize events,texts,leading,contextRequests;
- (id)init { if((self=[super init])) {events=[NSMutableArray new];texts=[NSMutableArray new];leading=[@"Hello." copy];}return self; }
- (void)speechRecognizer:(id)r microphoneIsPreheating:(BOOL)b { assert([NSThread isMainThread]);[events addObject:b?@"waiting":@"prepared"]; }
- (void)speechRecognizer:(id)r didChangeListeningState:(BOOL)b { assert([NSThread isMainThread]);[events addObject:b?@"begin":@"end"]; }
- (void)speechRecognizer:(id)r didFailWithError:(NSError *)error { [events addObject:error?@"error":@"cancel"]; }
- (void)speechRecognizer:(id)r didRecognizeText:(NSAttributedString *)text isHypothesis:(BOOL)h {
    assert([NSThread isMainThread]); [texts addObject:[text string]]; [events addObject:h?@"hypothesis":@"final"];
}
- (void)speechRecognizer:(id)r didSyncWithNewLanguage:(BOOL)b {}
- (void)speechRecognizerDidHearSpeech:(id)r { [events addObject:@"speech"]; }
- (void)speechRecognizerDidFinishRecognition:(id)r { [events addObject:@"done"]; }
- (id)leadingAttributedStringAtInsertionForSpeechRecognizer:(id)r excludePersonalData:(BOOL)b {
    contextRequests++;
    return leading?[[[NSAttributedString alloc]initWithString:leading]autorelease]:nil;
}
- (void)dealloc { [events release];[texts release];[leading release];[super dealloc]; }
@end
static NSUInteger EventCount(Delegate *delegate, NSString *name)
{
    NSUInteger count=0;
    for (NSString *event in delegate.events) if ([event isEqual:name]) count++;
    return count;
}

int main(int argc,char **argv)
{
 @autoreleasepool {
    assert(argc==3);
    assert(dlopen(argv[1],RTLD_LAZY|RTLD_GLOBAL));
    preferences=[Preferences new]; preferences.enabled=YES; preferences.enhanced=YES; preferences.locale=@"en_US";
    Class prefs=objc_getClass("SODictationPreferences");
    class_replaceMethod(object_getClass(prefs),sel_registerName("sharedDictationPreferences"),(IMP)TestPreferences,"@@:");
    Class hud=objc_getClass("DSRDictationWindowController");
    class_replaceMethod(hud,sel_registerName("_showMicrophone"),(IMP)ShowMicrophone,"v@:");
    class_replaceMethod(hud,sel_registerName("_showPreHeatWait"),(IMP)ShowWait,"v@:");
    NSBundle *bundle=[NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[2]]];
    assert([bundle load]);
    id recognizer=[objc_getClass("DSRSpeechRecognizer") sharedDSRSpeechRecognizer];
    assert(recognizer && !strcmp(class_getName(object_getClass(recognizer)),"NEMODictationRecognizer"));
    assert(recognizer==[objc_getClass("DSRSpeechRecognizer") sharedDSRLocalSpeechRecognizer]);
    assert(recognizer==[objc_getClass("DSRSpeechRecognizer") sharedDSRCloudSpeechRecognizer]);
    assert([recognizer isEnabled] && [recognizer isStreamingEnabled] && [recognizer isReadyForSelectedLanguage]);
    assert([[recognizer supportedLanguages] count]==32);
    assert([[recognizer currentLocaleIdentifier] isEqual:@"en_US"]);
    assert([recognizer meterLevel]==NDSilentMeterLevel);
    id waitingHUD=[hud alloc]; [waitingHUD performSelector:sel_registerName("_showMicrophone")];
    assert(waitingDisplays==1 && prematureMicrophones==0);
    preferences.enhanced=NO; assert([recognizer isStreamingEnabled]); preferences.enhanced=YES;
    // Native preferences hook applies to Apple's class, not our preference stub.
    assert([[prefs networkBasedDictationSupportedLanguages]count]==32);
    assert([[objc_getClass("SOSRLanguageItem") availableLocalRecognizerLanguageItems]count]==32);
    assert([[objc_getClass("SOSRLanguageItem") downloadableLocalSRLanguageItems]count]==0);
    id nativePrefs=[prefs new]; assert(![nativePrefs doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:@"ja_JP"]); [nativePrefs release];
    // No preferences are written to the user's account by these tests.
    preferences.enabled=YES;
    Delegate *delegate=[Delegate new]; [recognizer setDelegate:delegate];
    Class recognizerClass=object_getClass(recognizer);
    class_replaceMethod(recognizerClass,sel_registerName("_remuteDeviceIfMecessary"),(IMP)NoAudio,"v@:");
    class_replaceMethod(recognizerClass,sel_registerName("beginSound"),(IMP)NoSound,"@@:");
    class_replaceMethod(recognizerClass,sel_registerName("confirmSound"),(IMP)NoSound,"@@:");
    // Exercise the adapter with the actual Apple recognizer superclass and
    // context adjustment, while keeping microphone capture out of the test.
    Class stateClass=objc_getClass("NDCoordinator");
    IMP prepare=class_getMethodImplementation(stateClass,sel_registerName("prepare"));
    class_replaceMethod(stateClass,sel_registerName("prepare"),(IMP)NoPrepare,"v@:");
    NDTestCoordinator *state=[stateClass new]; [state setValue:recognizer forKey:@"owner"];
    assert([state meterLevel]==NDSilentMeterLevel);
    [state start]; NSUInteger session=[[state valueForKey:@"session"]unsignedIntegerValue];
    [state handle:@{@"event":@"begin",@"id":@(session)}]; assert([recognizer isListening]);
    // Feed PCM through the helper's meter calculation and IPC adapter, then
    // Apple's actual microphone view. Positive normalized levels saturate this
    // native conversion; dBFS must produce a rising, responsive visual level.
    id meter=[[objc_getClass("SOMicrophoneView")alloc]initWithFrame:NSMakeRect(0,0,64,64)];
    [meter setMeterValueProviderTarget:state];
    const float amplitudes[]={0,0.001f,0.01f,0.1f,1};
    const float expectedPowers[]={-100,-60,-40,-20,0};
    float previous=-1; NSUInteger increases=0;
    for(NSUInteger i=0;i<5;i++) {
        float samples[32]; for(NSUInteger j=0;j<32;j++)samples[j]=amplitudes[i];
        float power=NDMeterPower(samples,32); assert(fabsf(power-expectedPowers[i])<0.001f);
        [state handle:@{@"event":@"meter",@"id":@(session),@"level":@(power)}];
        assert(fabsf([meter _currentRawMicPowerLevel]-power)<0.001f);
        [meter _resetRunningPowerLevels]; float visual=[meter _currentMicPowerLevel];
        assert(isfinite(visual) && visual>=previous);
        if(i && visual>previous+0.01f)increases++;
        previous=visual;
    }
    assert(increases>=2 && previous>0.9f);
    NSUInteger speechSignals=0; for(NSString *event in delegate.events)if([event isEqual:@"speech"])speechSignals++;
    assert(speechSignals==1);
    [meter setMeterValueProviderTarget:nil]; [meter release];
    [state handle:@{@"event":@"hypothesis",@"id":@(session),@"text":@"testing, one, two."}];
    [state handle:@{@"event":@"final",@"id":@(session),@"text":@"testing, one, two."}];
    assert([delegate.texts count]==2 && [[delegate.texts lastObject] rangeOfString:@"testing, one, two." options:NSCaseInsensitiveSearch].location!=NSNotFound);
    // Lowercase model output needs a capital at a new sentence, including
    // blank fields and punctuation followed by spaces. Continuations keep
    // Apple's casing, with names/acronyms preserved.
    for(NSArray *test in @[
        @[@"",@"this is a test.",@"This is a test."],
        @[@"Hello. ",@"this is a test.",@"This is a test."],
        @[@"Hello! ",@"this is a test.",@"This is a test."],
        @[@"Hello? ",@"this is a test.",@"This is a test."],
        @[@"previous line\n",@"this is a test.",@"This is a test."],
        @[@"already typing ",@"This is a test.",@"this is a test."],
        @[@"already typing ",@"NASA is here.",@"NASA is here."],
        @[@"already typing ",@"I am Jonathan.",@"I am Jonathan."],
        @[@"",@"iPhone and macOS.",@"iPhone and macOS."],
        @[@"",@"\"hello.\"",@"\"Hello.\""],
        @[@"",@"école.",@"École."]]) {
        delegate.leading=test[0];
        [state handle:@{@"event":@"hypothesis",@"id":@(session),@"text":test[1]}];
        assert([[[delegate.texts lastObject]stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]isEqual:test[2]]);
        [state handle:@{@"event":@"final",@"id":@(session),@"text":test[1]}];
        assert([[[delegate.texts lastObject]stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]isEqual:test[2]]);
    }
    // Apple returns nil context at the start of an empty field. Freeze that
    // empty context before the first hypothesis is inserted, rather than
    // later treating the hypothesis itself as preceding document text.
    delegate.leading=nil;
    NSUInteger contextRequests=delegate.contextRequests;
    [state handle:@{@"event":@"hypothesis",@"id":@(session),@"text":@"this"}];
    assert([[delegate.texts lastObject]isEqual:@"This"]);
    delegate.leading=@"This";
    [state handle:@{@"event":@"hypothesis",@"id":@(session),@"text":@"this is a test"}];
    assert([[delegate.texts lastObject]isEqual:@"This is a test"]);
    [state handle:@{@"event":@"final",@"id":@(session),@"text":@"this is a test"}];
    assert([[delegate.texts lastObject]isEqual:@"This is a test"]);
    assert(delegate.contextRequests==contextRequests+1);
    delegate.leading=@"Hello.";
    [state stop]; [state handle:@{@"event":@"end",@"id":@(session)}]; assert(![recognizer isListening]);
    assert([state meterLevel]==NDSilentMeterLevel);
    [state handle:@{@"event":@"done",@"id":@(session)}]; assert([[delegate.events lastObject]isEqual:@"done"]);
    // A silent final after stopping can be empty. Apple's context adjustment
    // throws on it, which used to strand the response reader and next session.
    ResponseHandle *responses=[[[ResponseHandle alloc]init]autorelease];
    [state setValue:[[[FakeModelHelper alloc]init]autorelease] forKey:@"helper"];
    [state setValue:responses forKey:@"output"];
    [state setValue:[NSMutableData data] forKey:@"messages"];
    delegate.leading=@"Hello";
    [state start]; session=[[state valueForKey:@"session"]unsignedIntegerValue];
    [state handle:@{@"event":@"begin",@"id":@(session)}];
    [state handle:@{@"event":@"hypothesis",@"id":@(session),@"text":@"unfinished"}];
    [state stop];
    NSMutableData *batch=[NSMutableData data];
    for(NSString *event in @[@"final",@"end",@"done"]) {
        [batch appendData:[NSJSONSerialization dataWithJSONObject:@{@"event":event,@"id":@(session),@"text":@""} options:0 error:NULL]];
        [batch appendBytes:"\n" length:1];
    }
    @try {
        [state performSelector:sel_registerName("read:") withObject:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification object:responses userInfo:@{NSFileHandleNotificationDataItem:batch}]];
    } @catch(NSException *exception) {
        fprintf(stderr,"Empty transcript interrupted response reading: %s\n",[[exception reason]UTF8String]);
        return 1;
    }
    assert([[delegate.events lastObject]isEqual:@"done"] && ![recognizer isListening]);
    assert(![[state valueForKey:@"stopping"]boolValue]);
    assert(responses.reads==1 && [[delegate.texts lastObject]length]==0);
    // The reader must also stay armed for the next session's begin/done.
    delegate.leading=@"";
    [state start]; session=[[state valueForKey:@"session"]unsignedIntegerValue];
    batch=[NSMutableData data];
    for(NSString *event in @[@"begin",@"hypothesis",@"final"]) {
        [batch appendData:[NSJSONSerialization dataWithJSONObject:@{@"event":event,@"id":@(session),@"text":@""} options:0 error:NULL]];
        [batch appendBytes:"\n" length:1];
    }
    [state performSelector:sel_registerName("read:") withObject:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification object:responses userInfo:@{NSFileHandleNotificationDataItem:batch}]];
    assert([recognizer isListening] && responses.reads==2);
    [state stop];
    batch=[NSMutableData data];
    for(NSString *event in @[@"end",@"done"]) {
        [batch appendData:[NSJSONSerialization dataWithJSONObject:@{@"event":event,@"id":@(session)} options:0 error:NULL]];
        [batch appendBytes:"\n" length:1];
    }
    [state performSelector:sel_registerName("read:") withObject:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification object:responses userInfo:@{NSFileHandleNotificationDataItem:batch}]];
    assert([[delegate.events lastObject]isEqual:@"done"] && ![recognizer isListening]);
    assert(![[state valueForKey:@"pendingStart"]boolValue]);
    assert(responses.reads==3);
    delegate.leading=@"Hello.";
    [state performSelector:sel_registerName("closeHelper")];
    [state start]; session=[[state valueForKey:@"session"]unsignedIntegerValue];
    [state cancel]; NSUInteger textCount=[delegate.texts count];
    assert([state meterLevel]==NDSilentMeterLevel);
    [state handle:@{@"event":@"final",@"id":@(session),@"text":@"stale result"}];
    assert([delegate.texts count]==textCount && [[delegate.events lastObject]isEqual:@"cancel"]);
    // Cancelling a pending load must not start listening when ready arrives.
    [state handle:@{@"event":@"ready",@"id":@0}]; assert(![recognizer isListening]);
    [state start]; session=[[state valueForKey:@"session"]unsignedIntegerValue];
    [state handle:@{@"event":@"error",@"id":@(session),@"message":@"test failure"}];
    assert([[delegate.events lastObject]isEqual:@"error"] && ![recognizer isListening]);
    // Reuse a loaded English helper for English, and replace it when changing
    // to a language served by the multilingual model. No microphone is opened.
    class_replaceMethod(stateClass,sel_registerName("launchHelper:"),(IMP)CaptureModel,"v@:@");
    class_replaceMethod(stateClass,sel_registerName("beginCapture"),(IMP)CountCapture,"v@:");
    NSString *english=NDBundledModel(bundle,@"en-US");
    NSString *multilingual=NDBundledModel(bundle,@"fr-FR"); assert(english && multilingual);
    [state setValue:@YES forKey:@"pendingStart"]; [state setValue:@YES forKey:@"ready"];
    [state setValue:@"en-US" forKey:@"sessionLanguage"]; [state setValue:english forKey:@"loadedModelPath"];
    FakeModelHelper *existing=[[[FakeModelHelper alloc]init]autorelease];
    [state setValue:existing forKey:@"helper"];
    ((void(*)(id,SEL))prepare)(state,sel_registerName("prepare"));
    assert(capturesStarted==1 && [state valueForKey:@"helper"]==existing && !preparedModel);
    // A queued EOF from an old helper must not terminate its replacement.
    NSPipe *current=[NSPipe pipe], *old=[NSPipe pipe];
    [state setValue:[current fileHandleForReading] forKey:@"output"];
    [state performSelector:sel_registerName("read:") withObject:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification object:[old fileHandleForReading] userInfo:@{NSFileHandleNotificationDataItem:[NSData data]}]];
    assert([state valueForKey:@"helper"]==existing);
    [state setValue:@"fr-FR" forKey:@"sessionLanguage"];
    ((void(*)(id,SEL))prepare)(state,sel_registerName("prepare"));
    assert([preparedModel isEqual:multilingual] && ![state valueForKey:@"helper"] && ![[state valueForKey:@"ready"]boolValue]);
    // A helper that crashes while it could use the GPU makes later helpers use
    // only the CPU, and the start waiting for it continues on a new helper. The
    // flag is redirected, so the user's own flag is left alone.
    flagPath=[[NSTemporaryDirectory() stringByAppendingPathComponent:@"NEMODictation-test.cpu-only"] retain];
    unlink([flagPath fileSystemRepresentation]);
    class_replaceMethod(stateClass,sel_registerName("cpuOnlyFlagPath"),(IMP)TestFlagPath,"@@:");
    class_replaceMethod(stateClass,sel_registerName("prepare"),prepare,"v@:");
    BOOL (*usesCPUOnly)(id,SEL)=(BOOL (*)(id,SEL))objc_msgSend;
    assert(!usesCPUOnly(state,sel_registerName("usesCPUOnly")));
    ResponseHandle *crashOutput=[[[ResponseHandle alloc]init]autorelease];
    [state setValue:[[[CrashedHelper alloc]init]autorelease] forKey:@"helper"];
    [state setValue:crashOutput forKey:@"output"];
    [state setValue:@YES forKey:@"helperMayUseGPU"]; [state setValue:@NO forKey:@"ready"];
    [state setValue:@YES forKey:@"pendingStart"]; [state setValue:@"en-US" forKey:@"sessionLanguage"];
    [preparedModel release]; preparedModel=nil;
    NSUInteger errors=EventCount(delegate,@"error");
    [state performSelector:sel_registerName("read:") withObject:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification object:crashOutput userInfo:@{NSFileHandleNotificationDataItem:[NSData data]}]];
    assert(usesCPUOnly(state,sel_registerName("usesCPUOnly")));
    assert([preparedModel isEqual:english] && [[state valueForKey:@"pendingStart"]boolValue]);
    assert(EventCount(delegate,@"error")==errors);
    // A CPU-only helper that crashes reports the failure without another launch.
    CrashedHelper *cpuHelper=[[[CrashedHelper alloc]init]autorelease];
    [state setValue:cpuHelper forKey:@"helper"]; [state setValue:@NO forKey:@"helperMayUseGPU"];
    [preparedModel release]; preparedModel=nil;
    [state performSelector:sel_registerName("exited:") withObject:[NSNotification notificationWithName:NSTaskDidTerminateNotification object:cpuHelper]];
    assert(!preparedModel && ![[state valueForKey:@"pendingStart"]boolValue]);
    assert(EventCount(delegate,@"error")==errors+1);
    unlink([flagPath fileSystemRepresentation]);
    [state release];
    fprintf(stdout,"Apple recognizer integration: PASS\n");
 }
 return 0;
}
