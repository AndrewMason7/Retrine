#pragma once
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "../tabbar/tint-pixel.h"

// The pixels of `shot`, row by row from its top left.
static inline NSData *shotPixels(UIImage *shot) {
    size_t width = CGImageGetWidth(shot.CGImage), rows = CGImageGetHeight(shot.CGImage);
    NSMutableData *data = [NSMutableData dataWithLength:width * rows * sizeof(BarPixel)];
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(data.mutableBytes, width, rows, 8, width * sizeof(BarPixel), color,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, width, rows), shot.CGImage);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(color);
    return data;
}

// How far in from the side of a capsule `height` high its outline runs, `depth` from its top or bottom edge.
static inline CGFloat capsuleInset(CGFloat height, CGFloat depth) {
    return height / 2 - sqrt(depth * (height - depth));
}

// A white 1 pt line on black, `shot` at 3x: it lights the last point of the capsule `glass` (in the shot's points), each
// row from the round outline on one side to the outline on the other, and nothing in the rows beside it, those from
// `above` points over the glass's bottom edge down to the shot's end.
static inline void expectProgressLine(UIImage *shot, CGRect glass, CGFloat above) {
    const int scale = 3;
    CGFloat height = glass.size.height;
    HARNESS_CHECK(shot.scale == scale);
    NSData *data = shotPixels(shot);
    const BarPixel *pixels = data.bytes;
    int width = (int)CGImageGetWidth(shot.CGImage), rows = (int)CGImageGetHeight(shot.CGImage);
    int bottom = (int)round(CGRectGetMaxY(glass) * scale), start = (int)round(CGRectGetMinX(glass) * scale), end = (int)round(CGRectGetMaxX(glass) * scale);
    HARNESS_CHECK(bottom <= rows && start >= 0 && end <= width);
    for (int y = MAX(0, bottom - (int)(above * scale)); y < rows; y++) {
        int first = -1, last = -1;
        for (int x = 0; x < width; x++) {
            BarPixel pixel = pixels[y * width + x];
            if (MIN(pixel.r, MIN(pixel.g, pixel.b)) <= 127) continue;
            if (first < 0) first = x;
            last = x;
        }
        int up = bottom - y;
        if (up < 1 || up > scale) {
            if (first >= 0) HARNESS_FAIL(@"progress line, %.0f pt glass: lit %d px above its bottom edge", height, up);
            continue;
        }
        if (first < 0) HARNESS_FAIL(@"progress line, %.0f pt glass, row %d: not drawn", height, up);
        // The outline crosses the row between its top and its bottom edge.
        CGFloat nearest = capsuleInset(height, (CGFloat)up / scale) * scale - 1, farthest = capsuleInset(height, (CGFloat)(up - 1) / scale) * scale + 1;
        int left = first - start, right = end - 1 - last;
        if (left < nearest || left > farthest || right < nearest || right > farthest || abs(left - right) > 1)
            HARNESS_FAIL(@"progress line, %.0f pt glass, row %d: ends %d and %d px in, the outline %.1f to %.1f",
                         height, up, left, right, nearest, farthest);
    }
}
