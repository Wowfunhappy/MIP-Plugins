//
//  iWorkScripting.h
//  Shared by every file of the plugin.
//
//  iWork's own scripting support lives in the TMAScript… classes: a proxy
//  object per scriptable thing (TMAScriptInfoProxy and subclasses for the
//  objects on a page, TMAScriptTextStorage for text, …), each wrapping a model
//  object. The plugin adds methods to those classes, declares the new keys in
//  a scripting definition, and changes the model the way the apps themselves
//  do: by enqueuing a TSKCommand on the document's command controller, so
//  that every scripted change can be undone and is seen by open windows.
//

#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import "ZKSwizzle.h"

// The methods of iWork's classes that the plugin calls.
#import "iWorkPrivate.h"

// YES in the named app only.
BOOL IWSIsPages(void);
BOOL IWSIsKeynote(void);
BOOL IWSIsNumbers(void);

// Adds the methods of the class named source to the class named target
// (replacing the ones target already has; see ZKSwizzle.h for calling the
// originals). Does nothing if the app has no class named target.
void IWSAddMethods(const char *source, const char *target);

// ZKSwizzle gives a source class to one target only. This copies the
// instance methods of source to any number of classes, where they don't
// have a method of that name already.
void IWSCopyMethods(const char *source, const char *target);

// Makes the current script command fail with this error number (iWork's own
// scripting uses errAEEventFailed for most things; errAECoercionFail,
// errAENoSuchObject and the like where they fit) and message. Returns nil, so
// that a getter can end with it.
id IWSFail(int number, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);

// The document root (TSKDocumentRoot subclass) that a model object belongs to.
id IWSDocumentRoot(id modelObject);

// The same, for an object of the scripting layer (a text object, a proxy for
// something on a page, a document, or anything of ours that implements
// -iwsDocumentRoot). nil if it can't tell.
id IWSDocumentRootForScriptObject(id object);

// Performs a TSKCommand on its document. Several commands enqueued between
// IWSOpenGroup and IWSCloseGroup undo as one; each is still performed as it
// is enqueued. IWSPerformGrouped wraps a block in such a group.
void IWSEnqueue(id documentRoot, id command);
void IWSOpenGroup(id documentRoot);
void IWSCloseGroup(id documentRoot);
void IWSPerformGrouped(id documentRoot, void (^block)(void));

// Commands.m wraps iWork's set, delete and make so that each is one step for
// Undo. A handler registered for NSSetCommand or NSDeleteCommand is offered
// every such command before iWork, and returns YES if it has dealt with it.
// Handlers registered for another class of command (NSMoveCommand,
// NSCreateCommand) get their turn when the file that implements the command
// offers it to them with IWSOfferCommand. One that has an answer for the
// script leaves it with IWSSetCommandResult.
// A creator makes `make new <the class>` work: it is given the container
// that `at` points into (`at end of slides of document 1` gives the
// document), or the object `at` names if it isn't a container of such
// things (text: the command's Location argument says where in it), or the
// object of the tell block if there is no `at`. It returns a specifier for
// what it made, or nil to leave the command to the next creator registered
// for the class (comments are made in text, and in Keynote on slides), and
// after the last to iWork.
void IWSRegisterCommandHandler(Class commandClass, BOOL (^handler)(id command));
BOOL IWSOfferCommand(Class commandClass, id command);
void IWSSetCommandResult(NSScriptCommand *command, id result);
id IWSCommandResult(NSScriptCommand *command);
void IWSRegisterCreator(FourCharCode classCode, id (^creator)(NSCreateCommand *command, id container));
id IWSCommandSubject(NSScriptCommand *command);

// YES for a set of the position, size, rotation or lock of an item, alone or
// with other properties (set properties of …), that iWork's own setter sets
// as if by hand: outside any group of commands. The plugin sets most of them
// in the model (Drawables.m); IWSSetsWithInspector says which it doesn't.
BOOL IWSSetsItemLayout(NSSetCommand *command);
BOOL IWSSetsWithInspector(id item, NSString *key);

// New items (Drawables.m). IWSPlaceNewItems gives model objects the place
// Insert would give them; IWSInsertItems puts them into a slide, sheet or
// page with the container's own command, selecting nothing. The others: the
// file a script named; a copy of a piece of the document's data in a file;
// the model object Insert ▸ Choose makes from a file.
void IWSPlaceNewItems(id container, NSArray *infos);
void IWSInsertItems(id container, NSArray *infos);
NSURL *IWSFileURL(id value);
NSURL *IWSFileForData(id data);
id IWSImportMedia(NSURL *url, id root, NSError **error);

// The document's author of a name, added to it if need be; with no name,
// the author that what a script adds now is by: the scripting author while
// it is set, or else the author name of the preferences (Annotations.m).
id IWSCurrentAuthor(id root, NSString *name);

// Resizes a chart in the model, as the Arrange inspector does (Charts.m).
void IWSResizeChart(id info, CGFloat width, CGFloat height);

// Sets the properties a `make` gave (with properties {…}) on a new object.
void IWSApplyProperties(NSCreateCommand *command, id object);

// A string with its carriage returns (AppleScript's `return`) made line
// feeds, which is what iWork breaks lines and paragraphs with (TextEditing.m).
NSString *IWSNormalizedText(NSString *string);

// A comment (or other annotation) that a script makes doesn't open its
// popover, as one added by hand does (Annotations.m). Call this when making
// one, with what is at hand: the annotation (a TSWPHighlight, a
// TSDDrawableComment, a TSTCommentHosting or anything else with a date), its
// TSDCommentStorage, or its date.
void IWSNoteScriptAnnotation(id annotation);

// Hands a block the layout of an item of a Pages document, laid out on its
// page whether the window shows the page or not, and where on the canvas
// the page begins. NO if the item has no layout on a page (in Keynote and
// Numbers, none has).
BOOL IWSWithPageLayout(id info, void (^block)(id layout, CGPoint pageOrigin));

// Colors. Scripts see NSColor (a list of three 16-bit components, as
// elsewhere in iWork); the model has TSUColor. A script's components are
// sRGB values: IWSScriptColor and IWSDocumentColor relabel an NSColor from
// one side for the other without changing its numbers.
NSColor *IWSColorFromModel(id tsuColor);
id IWSModelColor(NSColor *color);
NSColor *IWSScriptColor(NSColor *documentColor);
NSColor *IWSDocumentColor(NSColor *scriptColor);

// A specifier that stands for one object that is already at hand. For giving
// a command an object that no ordinary specifier evaluates to.
@interface IWSObjectSpecifier : NSScriptObjectSpecifier
- (id)initWithObject:(id)object;
@end
