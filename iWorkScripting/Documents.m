//
//  Documents.m
//  The File menu, for documents of all three apps.
//
//  File > Set Password, Change Password (and its Remove Password), Reduce
//  File Size, and Save as Template (Keynote's Save Theme), without their
//  sheets and panels. Pages, Keynote and Numbers have the same File menu
//  for these, made by the same shared classes (TMADocument,
//  TMATemplateSaveController, TSDReduceFileSizeController), and so the
//  commands are the same in each.
//
//  Like the panels, the password commands change the document as it is
//  open: the password is used when it is next saved, and isn't undone with
//  Undo.
//
//  A document also tells the warnings that View > Show Warnings lists. And
//  for export, which each app does in its own way, this has what they share:
//  the plugin's options of export, and a PDF printed as Save as PDF of the
//  Print panel saves one.
//

#import "iWorkScripting.h"
#import <libkern/OSAtomic.h>

// Runs the run loop until a block that something else calls back says it
// is done, or a minute has gone by.
static BOOL IWSWaitUntil(BOOL (^done)(void))
{
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!done() && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return done();
}

// The canvas of the document's window, which the Reduce File Size of the
// menu works from.
static id IWSDocumentCanvas(NSDocument *document)
{
    for (id controller in [document windowControllers]) {
        if ([controller respondsToSelector:@selector(interactiveCanvasController)] && [controller interactiveCanvasController]) return [controller interactiveCanvasController];
    }
    return nil;
}

// What Save as Template saves, as the menu names it: a theme in Keynote.
static NSString *IWSTemplateWord(void)
{
    return IWSIsKeynote() ? @"theme" : @"template";
}

@interface IWSDocumentFile : NSObject
@end

@implementation IWSDocumentFile

- (BOOL)scriptPasswordProtected
{
    return [self encryptionKey] != nil;
}

// The warnings of View ▸ Show Warnings: what the app changed when it opened
// the document. The window that lists them opens by itself for a document
// that has some, whether the Finder or a script opened it; the list is the
// same, each warning with where it is, if the app knows.
- (NSArray *)scriptWarnings
{
    NSMutableArray *warnings = [NSMutableArray array];
    for (id warning in [self documentWarnings]) {
        NSString *message = [warning message], *location = [warning localizedLocation];
        if (![message length]) continue;
        [warnings addObject:[location length] ? [NSString stringWithFormat:@"%@ (%@)", message, location] : message];
    }
    return warnings;
}

- (id)scriptPasswordHint
{
    NSString *hint = [self documentPasswordHint];
    return [self encryptionKey] && [hint length] ? hint : nil;
}

// As the panel does, the key that the old password makes with the salt of
// the document's key is compared with that key.
- (BOOL)iws_checkOldPassword:(id)old
{
    id key = [self encryptionKey];
    if (!key) return YES;
    if (![old isKindOfClass:[NSString class]]) {
        IWSFail(errAEEventFailed, @"The document has a password: give it as the old password.");
        return NO;
    }
    id given = [[NSClassFromString(@"SFUCryptoKey") alloc] initAes128KeyFromPassphrase:old withIterationCountAndSaltDataFromCryptoKey:key];
    if (!given || [given keyLength] != [key keyLength] || memcmp([given keyData], [key keyData], (size_t)[key keyLength]) != 0) {
        IWSFail(errAEEventFailed, @"The old password isn’t the document’s password.");
        return NO;
    }
    return YES;
}

// change password document 1 to "…" [old password "…"] [hint "…"]: Set
// Password, or Change Password for a document that has one. The password
// isn't put in the keychain. A new password keeps the hint there was,
// unless another is given.
- (id)handleChangePasswordScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    NSString *password = arguments[@"To"];
    id hint = arguments[@"Hint"];
    if (![password isKindOfClass:[NSString class]] || ![password length]) return IWSFail(errAEEventFailed, @"The new password is some text, of one character or more.");
    if (hint && ![hint isKindOfClass:[NSString class]]) return IWSFail(errAECoercionFail, @"The hint is some text.");
    if (![self iws_checkOldPassword:arguments[@"OldPassword"]]) return nil;
    NSString *keptHint = [self encryptionKey] ? [self documentPasswordHint] : nil;
    [self setEncryptionKeyWithPassphrase:password updateKeychain:NO];
    [self setDocumentPasswordHint:hint ?: keptHint ?: @""];
    return nil;
}

// remove password document 1 old password "…": Change Password's
// Remove Password, which also takes the password out of the keychain.
- (id)handleRemovePasswordScriptCommand:(NSScriptCommand *)command
{
    if (![self encryptionKey]) return nil;
    if (![self iws_checkOldPassword:[command evaluatedArguments][@"OldPassword"]]) return nil;
    [self setEncryptionKeyWithPassphrase:nil updateKeychain:YES];
    [self setDocumentPasswordHint:nil];
    return nil;
}

// reduce file size document 1: what the menu item does once its alert is
// answered with Reduce: lower the resolution of images to the size they are
// shown at, and leave out the parts of movies and sounds that are trimmed
// away. One undo step. The answer is about how many bytes are saved, 0 if
// all the media is at its best size already.
- (id)handleReduceFileSizeScriptCommand:(NSScriptCommand *)command
{
    id root = [self documentRoot];
    id canvas = IWSDocumentCanvas((NSDocument *)self);
    id controller = canvas ? [[NSClassFromString(@"TSDReduceFileSizeController") alloc] initWithInteractiveCanvasController:canvas] : nil;
    if (!controller) return IWSFail(errAEEventFailed, @"The file size can’t be reduced.");
    __block BOOL finished = NO;
    [controller beginReductionForInfos:nil withCompletionHandler:^{ finished = YES; }];
    if (!IWSWaitUntil(^BOOL { return finished; })) {
        [controller cancel];
        return IWSFail(errAEEventFailed, @"Reducing the file size took too long, and was stopped.");
    }
    NSArray *commands = [controller commandsToReduce];
    if (![commands count]) return @0;
    IWSPerformGrouped(root, ^{
        for (id reduction in commands) IWSEnqueue(root, reduction);
    });
    return @([controller cumulativeSizeReduction]);
}

// save as template document 1 [in file] [name "…"] (in Keynote, save
// theme): Save as Template's (Save Theme's) Save…, to the file given, or its
// Add to Template Chooser (Add to Theme Chooser), under the name given (else
// the document's), without opening the chooser. The answer is the file.
- (id)handleSaveAsTemplateScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    NSURL *file = arguments[@"File"];
    id name = arguments[@"Name"];
    NSString *word = IWSTemplateWord();
    id saver = [[NSClassFromString(@"TMATemplateSaveController") alloc] initWithDocument:self];
    if (!saver) return IWSFail(errAEEventFailed, @"The document can’t be saved as a %@.", word);
    BOOL toChooser = !file;
    if (file && ![file isKindOfClass:[NSURL class]]) return IWSFail(errAECoercionFail, @"Give the file to save the %@ in as a file: in POSIX file \"…\".", word);
    if (name && (![name isKindOfClass:[NSString class]] || ![name length] || [name rangeOfString:@"/"].location != NSNotFound || [name rangeOfString:@":"].location != NSNotFound)) return IWSFail(errAECoercionFail, @"The name of a %@ is some text without slashes or colons.", word);
    if (toChooser) {
        NSURL *directory = [[NSClassFromString(@"TSATemplateManager") sharedManager] userTemplateDirectoryURL];
        if (![directory checkResourceIsReachableAndReturnError:NULL] && ![[NSFileManager defaultManager] createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:NULL]) {
            return IWSFail(errAEEventFailed, @"The folder of the chooser’s %@s can’t be made.", word);
        }
        file = [saver uniqueTemplateURLInDirectoryURL:directory];
        if (name) {
            file = [directory URLByAppendingPathComponent:[name stringByAppendingPathExtension:[file pathExtension]]];
            if ([file checkResourceIsReachableAndReturnError:NULL]) return IWSFail(errAEEventFailed, @"There is a %@ named “%@” already.", word, name);
        }
    } else {
        // The app may write to the file the script names, and only to that,
        // so the name has to be right as given.
        NSString *extension = [[saver uniqueTemplateURLInDirectoryURL:[file URLByDeletingLastPathComponent]] pathExtension];
        if ([extension length] && ![[[file pathExtension] lowercaseString] isEqualToString:extension]) return IWSFail(errAEEventFailed, @"The name of a %@ file ends in “.%@”.", word, extension);
    }
    __block BOOL finished = NO, saved = NO;
    [saver saveToURL:file completion:^(BOOL success) {
        saved = success;
        finished = YES;
    }];
    IWSWaitUntil(^BOOL { return finished; });
    if (!saved) return IWSFail(errAEEventFailed, @"The %@ couldn’t be saved.", word);
    if (toChooser) [[NSClassFromString(@"TSATemplateManager") sharedManager] invalidateUserTemplates];
    return file;
}

+ (void)load
{
    IWSCopyMethods("IWSDocumentFile", "TMADocument");
}

@end

#pragma mark - Export

// Puts the printed PDF where it was asked for. Printing has no password: with
// one, the pages are written anew to an encrypted PDF.
static BOOL IWSSavePrintedPDF(NSURL *printed, NSURL *url, NSString *password, NSError **error)
{
    // A folder is no file to write over; a file is written over only once
    // the new pages are read. (The app may write to that file alone, not
    // beside it, so it is written in place.)
    NSNumber *isFolder = nil;
    if ([url getResourceValue:&isFolder forKey:NSURLIsDirectoryKey error:NULL] && [isFolder boolValue]) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteFileExistsError userInfo:@{NSURLErrorKey: url, NSLocalizedDescriptionKey: @"A PDF is exported to a file, not to a folder."}];
        return NO;
    }
    if (![password length]) {
        NSData *pages = [NSData dataWithContentsOfURL:printed options:0 error:error];
        return pages && [pages writeToURL:url options:0 error:error];
    }
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)printed);
    NSDictionary *info = @{(__bridge id)kCGPDFContextUserPassword: password, (__bridge id)kCGPDFContextOwnerPassword: password};
    CGContextRef context = pdf ? CGPDFContextCreateWithURL((__bridge CFURLRef)url, NULL, (__bridge CFDictionaryRef)info) : NULL;
    if (!context) {
        CGPDFDocumentRelease(pdf);
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{NSURLErrorKey: url}];
        return NO;
    }
    for (size_t index = 1; index <= CGPDFDocumentGetNumberOfPages(pdf); index++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(pdf, index);
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
        CGContextBeginPage(context, &box);
        CGContextDrawPDFPage(context, page);
        CGContextEndPage(context);
    }
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGPDFDocumentRelease(pdf);
    return YES;
}

// The app may write only to its own files and to the one a script names, so
// the pages are printed to a file of its own first. The print info is the
// document's own in Numbers (the Print panel starts from it next time): it
// is put back as it was.
//
// So is the graphics context. As it ends, a print operation makes current the
// context last drawn to on the screen, which is often that of a text field's
// layer, in the sidebar. The context keeps the layer, but the layer doesn't
// keep the text field's cell, its delegate: once the document is closed (as a
// script does right away) the cell is gone, and the next thing in the app to
// ask for the focus view, such as a change of the scroll bars' style, crashes.
BOOL IWSPrintToPDF(NSPrintOperation *operation, NSURL *url, NSString *password, NSError **error)
{
    NSString *name = [[[NSProcessInfo processInfo] globallyUniqueString] stringByAppendingPathExtension:@"pdf"];
    NSURL *printed = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    NSPrintInfo *printInfo = [operation printInfo];
    NSMutableDictionary *settings = [printInfo dictionary];
    NSString *disposition = [printInfo jobDisposition];
    id savingURL = settings[NSPrintJobSavingURL];
    [printInfo setJobDisposition:NSPrintSaveJob];
    settings[NSPrintJobSavingURL] = printed;
    [operation setShowsPrintPanel:NO];
    [operation setShowsProgressPanel:NO];
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    BOOL done = [operation runOperation];
    [NSGraphicsContext setCurrentContext:context];
    [printInfo setJobDisposition:disposition];
    if (savingURL) settings[NSPrintJobSavingURL] = savingURL;
    else [settings removeObjectForKey:NSPrintJobSavingURL];
    if (done) done = IWSSavePrintedPDF(printed, url, password, error);
    [[NSFileManager defaultManager] removeItemAtURL:printed error:NULL];
    return done;
}

// An export is made on a thread of its own, which lays out the document's text
// to draw it. The main thread runs the event loop meanwhile, for the panel that
// shows the progress, and the sidebar of a window that has just opened may
// fill in its panes then. For that it lays out text too, of the page the
// insertion point is on, with its header and footer; and a text can't be laid
// out on two threads at once: Pages crashes, there and then or later on. By
// hand nobody exports in the moment that a window opens, but a script that
// opens a document to export it does. The sidebar waits until no export is
// under way.
static volatile int32_t IWSExports;

@interface IWSExportedDocument : NSObject
@end

@implementation IWSExportedDocument

- (BOOL)exportToPath:(id)path exporter:(id)exporter delegate:(id)delegate error:(NSError **)error
{
    OSAtomicIncrement32Barrier(&IWSExports);
    @try {
        return ZKOrig(BOOL, path, exporter, delegate, error);
    }
    @finally {
        OSAtomicDecrement32Barrier(&IWSExports);
    }
}

+ (void)load
{
    IWSAddMethods("IWSExportedDocument", "TSADocumentRoot");
}

@end

@interface IWSPatientSidebar : NSObject
@end

@implementation IWSPatientSidebar

// Put off the way the sidebar itself schedules it (p_setNeedsPaneUpdate), so
// that a later request takes the place of this one, and closing the window
// cancels it.
- (void)p_updatePanes
{
    if (IWSExports > 0) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:_cmd object:nil];
        [self performSelector:_cmd withObject:nil afterDelay:0.05 inModes:@[NSRunLoopCommonModes]];
        return;
    }
    ZKOrig(void);
}

+ (void)load
{
    IWSAddMethods("IWSPatientSidebar", "TMAInspectorViewController");
}

@end

// The options of export are a record type of the app's dictionary, which
// Cocoa reads a record with because the command names it. This plugin's
// dictionary has the record type again, with more options (and, for
// Keynote, enumerations with more values: grid, extra large and so on): the
// app's takes its fields from it.
@interface IWSExportOptions : NSObject
@end

@implementation IWSExportOptions

- (id)fieldDescriptionForAppleEventCode:(FourCharCode)code
{
    static id additions;
    if (!additions) {
        NSString *suite = IWSIsPages() ? @"Pages Additions" : IWSIsKeynote() ? @"Keynote Additions" : @"Numbers Additions";
        BOOL valid = NO;
        additions = [[NSScriptSuiteRegistry sharedScriptSuiteRegistry] _typeDescriptionForName:@"export options" suiteName:suite isValid:&valid];
    }
    if (additions && self != additions && [[(id)self name] isEqualToString:@"export options"]) {
        // Two of Keynote's options compile as other terms: date as
        // AppleScript's class date, borders as the plural of border (a
        // record of tables).
        if (IWSIsKeynote() && code == 'ldt ') code = 'Kxpd';
        if (IWSIsKeynote() && code == 'TbBd') code = 'Kxpb';
        id field = [additions fieldDescriptionForAppleEventCode:code];
        if (field) return field;
    }
    return ZKOrig(id, code);
}

+ (void)load
{
    IWSAddMethods("IWSExportOptions", "NSScriptDeclaredRecordTypeDescription");
}

@end
