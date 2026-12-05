import AppKit
import CoreGraphics

// Usage: swift make-dmg-background.swift <output.png> <source_1x.png> [source_2x.png]
let args = CommandLine.arguments
guard args.count >= 3 else {
    fatalError("Usage: make-dmg-background.swift <output.png> <source_1x> [source_2x]")
}

let outputPath = args[1]
let source1x   = args[2]
let source2x   = args.count >= 4 ? args[3] : nil

func loadCGImage(from path: String) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("Cannot load image: \(path)")
    }
    return img
}

let cg1x = loadCGImage(from: source1x)

// 2x 이미지가 있으면 Retina 해상도 PNG 출력 (144 DPI 메타데이터 포함)
let targetCG: CGImage
if let src2x = source2x {
    targetCG = loadCGImage(from: src2x)
} else {
    targetCG = cg1x
}

guard let dest = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: outputPath) as CFURL,
    "public.png" as CFString,
    1,
    nil
) else {
    fatalError("Failed to create PNG destination")
}

// DPI 144 설정 → Finder가 Retina 배경으로 인식
let props: [CFString: Any] = [
    kCGImagePropertyDPIWidth:  144,
    kCGImagePropertyDPIHeight: 144
]
CGImageDestinationAddImage(dest, targetCG, props as CFDictionary)
CGImageDestinationFinalize(dest)

print("Background written: \(outputPath) (\(targetCG.width)×\(targetCG.height) @ 144 DPI)")
