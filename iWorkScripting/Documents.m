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

#import "iWorkScripting.h"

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
