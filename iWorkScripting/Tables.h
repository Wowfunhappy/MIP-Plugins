//
//  Tables.h
//  What Tables.m shares with the other files: the conditions of rules.
//
//  Rules of conditional highlighting (in every app) and the rules of the
//  filters of Numbers test cells with a condition (TSTFormulaPredicate). A
//  script sees a condition as the properties condition, value, second value,
//  unit and ago; here they are a dictionary with those properties' keys (a
//  key that is missing stands for missing value).
//

#import "iWorkScripting.h"

extern NSString * const IWSConditionKey;
extern NSString * const IWSConditionValueKey;
extern NSString * const IWSConditionSecondValueKey;
extern NSString * const IWSConditionUnitKey;
extern NSString * const IWSConditionAgoKey;

// YES for the keys above.
BOOL IWSIsConditionKey(NSString *key);

// The condition of a predicate as a script sees it. A value that is a cell
// is given as a cell of tableProxy's table, or of a table next to it; host
// is the cell the predicate is seen from (the predicate keeps references to
// other cells relative to it).
NSDictionary *IWSConditionOfPredicate(id predicate, IWSCellID host, id tableProxy);

// A value of a condition, as a script gets it.
NSAppleEventDescriptor *IWSConditionDescriptor(id value);

// A new predicate for a condition: the properties a script gave, the others
// as they are in current (nil for a new rule, which must then be given all
// that its condition needs). A value current has that doesn't suit a new
// kind of condition is left out, where one given must suit it. subject is
// the cell whose value the predicate tests, seen from host; cells may be
// given as values only if allowCells is YES. nil, with the script's error
// set, if the condition can't be made.
id IWSPredicateWithCondition(NSDictionary *given, NSDictionary *current, IWSCellReference subject, IWSCellID host, id tableProxy, BOOL allowCells);

// Fills, as the Fill menu of an inspector has them, for any object with a
// fill. The kinds of fill of the menu, with the numbers of iWork's own
// "background fill type" (item fill options):
enum { IWSNoFill, IWSColorFill, IWSGradientFill, IWSAdvancedGradientFill, IWSImageFill, IWSTintedImageFill };

// The keys of the properties background fill type, start color, end color,
// color angle, gradient stops, gradient type, fill image, image fill type,
// image scale, image tint color and image tint opacity of the dictionary,
// whose terms any class can use.
extern NSString * const IWSFillKindKey;
extern NSString * const IWSGradientStartColorKey;
extern NSString * const IWSGradientEndColorKey;
extern NSString * const IWSGradientAngleKey;
extern NSString * const IWSGradientStopsKey;
extern NSString * const IWSGradientTypeKey;
extern NSString * const IWSFillImageKey;
extern NSString * const IWSImageFillTypeKey;
extern NSString * const IWSImageScaleKey;
extern NSString * const IWSImageTintColorKey;
extern NSString * const IWSImageTintOpacityKey;

// The value of one of those properties for a fill (nil for no fill), as a
// script gets it; nil where it doesn't apply.
id IWSFillProperty(id fill, NSString *key);

// The fill with one of those properties set to a value a script gave: a new
// fill, the same fill if the value changes nothing, NSNull for no fill, or
// nil, with the script's error set, if the value can't be used. documentRoot
// is that of the document, for its theme (what the Fill menu takes from it)
// and for the data of an image.
id IWSFillWithProperty(id fill, NSString *key, id value, id documentRoot);

// What an object with a fill has, for IWSAddFillProperties.
@protocol IWSFillOwner <NSObject>
// The fill, or nil for none.
- (id)iwsFill;
// Changes the fill in one step for Undo.
- (void)iwsSetFill:(id)fill;
@optional
// NO, with the script's error set, if the object can't be changed now.
- (BOOL)iwsCanChangeFill;
// NO, with the script's error set, for a fill the object can't have.
- (BOOL)iwsCanTakeFill:(id)fill;
// The document root, if IWSDocumentRootForScriptObject doesn't give it.
- (id)iwsFillDocumentRoot;
// The fill the object's Fill menu gives for a kind (nil for no fill), for
// an object whose menu doesn't keep what it can of the fill there is.
- (id)iwsDefaultFillOfKind:(long long)kind;
@end

// Gives the instances of the class named className, an IWSFillOwner, the
// methods of all of those properties (scriptBackgroundFillType and so on),
// where it doesn't have them already.
void IWSAddFillProperties(const char *className);
