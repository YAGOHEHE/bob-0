@import Foundation;

/// macOS engorda la letra al dibujarla, y el diseño se hizo sin eso (`-webkit-font-smoothing: antialiased`): con el engorde, los
/// pesos de `Font.app` salen un 20 % más negros. AppKit lo mira una sola vez, al crear `NSApplication`, así que hay que decirlo
/// antes de `main`, y Swift no tiene cómo. Vale para toda la app y no se guarda en sus ajustes.
@interface NimbusFontWeight : NSObject
@end

@implementation NimbusFontWeight
+ (void)load {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"AppleFontSmoothing": @0}];
}
@end
