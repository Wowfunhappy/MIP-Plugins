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

// Makes the current script command fail with this error number (iWork's own
// scripting uses errAEEventFailed for most things; errAECoercionFail,
// errAENoSuchObject and the like where they fit) and message. Returns nil, so
// that a getter can end with it.
id IWSFail(int number, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);

// The document root (TSKDocumentRoot subclass) that a model object belongs to.
id IWSDocumentRoot(id modelObject);

// Performs a TSKCommand on its document. Several commands enqueued between
// IWSOpenGroup and IWSCloseGroup undo as one.
void IWSEnqueue(id documentRoot, id command);
void IWSOpenGroup(id documentRoot);
void IWSCloseGroup(id documentRoot);

// Colors. Scripts see NSColor (a list of three 16-bit components, as
// elsewhere in iWork); the model has TSUColor.
NSColor *IWSColorFromModel(id tsuColor);
id IWSModelColor(NSColor *color);
