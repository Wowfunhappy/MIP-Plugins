//
//  Text.m
//  Formatting of rich text.
//

#import "iWorkScripting.h"

static void IWSFormatText(id text, void (^fill)(id map))
{
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    fill(map);
    id storage = [text storage];
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[text storageRange]];
    id command = [[NSClassFromString(@"TSWPFormatTextCommand") alloc] initWithStorage:storage selection:selection overridePropertyMap:map coalesceable:NO];
    IWSEnqueue(IWSDocumentRoot(storage), command);
}

static id IWSTextValue(id text, int property)
{
    return [[text storage] valueForProperty:property atCharIndex:[text storageRange].location effectiveRange:NULL];
}

@interface IWSTextStorage : NSObject
@end

@implementation IWSTextStorage

- (BOOL)scriptBold { return [IWSTextValue(self, TSWPBold) boolValue]; }
- (void)setScriptBold:(BOOL)flag { IWSFormatText(self, ^(id map) { [map setIntValue:flag forProperty:TSWPBold]; }); }

- (BOOL)scriptItalic { return [IWSTextValue(self, TSWPItalic) boolValue]; }
- (void)setScriptItalic:(BOOL)flag { IWSFormatText(self, ^(id map) { [map setIntValue:flag forProperty:TSWPItalic]; }); }

+ (void)load
{
    IWSAddMethods("IWSTextStorage", "TMAScriptTextStorage");
}

@end
