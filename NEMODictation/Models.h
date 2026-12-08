#import <Foundation/Foundation.h>

extern NSString * const NDEnglishModelFilename;
extern NSString * const NDMultilingualModelFilename;
extern NSString *NDBundledModel(NSBundle *bundle, NSString *language);
extern NSDictionary *NDEnvironment(void);
extern NSArray *NDLocales(void);
extern NSString *NDLanguage(NSString *locale);
