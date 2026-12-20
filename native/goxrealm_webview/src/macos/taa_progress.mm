#import <QuartzCore/QuartzCore.h>
#include "godot_window.h"

namespace gox {
namespace {

// The renderer can block the main thread during the first Metal draw.
// Core Animation keeps moving the indicator in the window server meanwhile.
NSView *show_taa_progress(NSView *content) {
    constexpr CGFloat width = 348, height = 88, inset = 20;
    NSView *card = [[NSView alloc] initWithFrame:NSMakeRect(
        floor(NSMidX(content.bounds) - width / 2), floor(NSMidY(content.bounds) - height / 2), width, height)];
    card.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    card.wantsLayer = YES;
    card.layer.cornerRadius = 14;
    card.layer.backgroundColor = [NSColor colorWithWhite:0.105 alpha:0.98].CGColor;
    card.layer.borderWidth = 1;
    card.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.20].CGColor;

    NSTextField *label = [NSTextField labelWithString:@"正在编译 TAA 着色器，请稍候…"];
    label.font = [NSFont systemFontOfSize:16 weight:NSFontWeightMedium];
    label.textColor = NSColor.whiteColor;
    label.frame = NSMakeRect(inset, 42, width - 2 * inset, 25);
    [card addSubview:label];

    CALayer *track = [CALayer layer];
    track.frame = CGRectMake(inset, 20, width - 2 * inset, 6);
    track.cornerRadius = 3;
    track.masksToBounds = YES;
    track.backgroundColor = [NSColor colorWithWhite:1 alpha:0.14].CGColor;
    [card.layer addSublayer:track];
    CALayer *bar = [CALayer layer];
    bar.frame = CGRectMake(0, 0, 96, 6);
    bar.cornerRadius = 3;
    bar.backgroundColor = [NSColor colorWithSRGBRed:0.10 green:0.59 blue:1 alpha:1].CGColor;
    [track addSublayer:bar];
    CABasicAnimation *sweep = [CABasicAnimation animationWithKeyPath:@"position.x"];
    sweep.fromValue = @(CGRectGetMidX(bar.frame));
    sweep.toValue = @(CGRectGetWidth(track.bounds) - CGRectGetMidX(bar.frame));
    sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    sweep.duration = 0.85;
    sweep.autoreverses = YES;
    sweep.repeatCount = HUGE_VALF;
    [bar addAnimation:sweep forKey:@"sweep"];
    [content addSubview:card];
    [card displayIfNeeded];
    [CATransaction flush];
    return card;
}

// GDScript retains this RefCounted only until the first TAA frame is drawn.
GDExtensionObjectPtr create_progress(void *, GDExtensionBool) {
    ScopedStringName parent("RefCounted"), name("GoxTaaProgress");
    auto object = g_api.classdb_construct_object2(parent.cptr());
    NSView *card = show_taa_progress(godot_main_window().contentView);
    g_api.object_set_instance(object, name.cptr(), (__bridge_retained void *)card);
    return object;
}

void free_progress(void *, GDExtensionClassInstancePtr instance) {
    NSView *card = (__bridge_transfer NSView *)instance;
    [card removeFromSuperview];
}

} // namespace

void register_taa_progress() {
    ScopedStringName name("GoxTaaProgress"), parent("RefCounted");
    GDExtensionClassCreationInfo4 info = {};
    info.is_exposed = 1;
    info.create_instance_func = create_progress;
    info.free_instance_func = free_progress;
    g_api.classdb_register_extension_class4(g_api.library, name.cptr(), parent.cptr(), &info);
}

} // namespace gox
