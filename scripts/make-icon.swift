// Draws the app icon at every size macOS asks for. Run it with "make icon".
import AppKit

let fins = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><linearGradient id="s" x2="0" y2="1"><stop stop-color="#a9c4bd"/><stop offset="1" stop-color="#eccba5"/></linearGradient>
<linearGradient id="w" x2="0" y2="1"><stop stop-color="#5d8f8b"/><stop offset="1" stop-color="#2b595b"/></linearGradient>
<clipPath id="c"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath></defs>
<g clip-path="url(#c)"><path fill="url(#s)" d="M100 100h824v824H100z"/>
<path fill="#1f4447" transform="translate(152 190) scale(30)" d="M.5 18C2.6 15.500 3.600 12.500 3.500 9 6 11 7.300 14 7.600 18zM6.900 9.500C8.600 7 9.300 4.500 9 1 13.600 4.500 16 10.500 16.200 18H8.700C8.600 14.700 8 11.900 6.900 9.500zM16 9.500C16.700 8.200 17 7 17 5.500 20.500 8.500 22.700 12.800 23.200 18H17.300C17.200 14.800 16.800 12 16 9.500z"/>
<path fill="url(#w)" d="M100 690C240 660 370 660 512 690S784 720 924 690V924H100z"/></g></svg>
"""
guard CommandLine.arguments.count == 2, let art = NSImage(data: Data(fins.utf8)) else { fatalError("usage: make-icon <folder>.iconset") }
let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fatalError("no bitmap") }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        art.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("no png") }
        try png.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
