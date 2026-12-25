import AppKit
import ScreenCaptureKit
import SwiftUI
// Captures only the windows of a process, over a background with a title.
// screenshots.sh runs it with: pid output light|dark title subtitle right-margin text-offset
let a = CommandLine.arguments
let pid = pid_t(a[1])!, out = a[2], dark = a[3] == "dark", title = a[4], sub = a[5]
let size = CGSize(width: 1280, height: 800)
struct Backdrop: View {
    var body: some View {
        ZStack(alignment: .leading) {
            MeshGradient(width: 3, height: 3, points: [[0,0],[0.5,0],[1,0],[0,0.5],[0.45,0.5],[1,0.5],[0,1],[0.5,1],[1,1]],
                colors: dark ? [.init(red:0.05,green:0.08,blue:0.22), .init(red:0.07,green:0.13,blue:0.32), .init(red:0.08,green:0.22,blue:0.36), .init(red:0.08,green:0.09,blue:0.30), .init(red:0.17,green:0.15,blue:0.42), .init(red:0.20,green:0.16,blue:0.40), .init(red:0.13,green:0.08,blue:0.30), .init(red:0.33,green:0.14,blue:0.38), .init(red:0.55,green:0.27,blue:0.25)]
                : [.init(red:0.42,green:0.76,blue:0.93), .init(red:0.41,green:0.80,blue:0.76), .init(red:0.42,green:0.78,blue:0.80), .init(red:0.36,green:0.52,blue:0.98), .init(red:0.62,green:0.70,blue:0.98), .init(red:0.42,green:0.80,blue:0.78), .init(red:0.50,green:0.42,blue:0.92), .init(red:0.76,green:0.40,blue:0.92), .init(red:0.98,green:0.48,blue:0.45)])
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.system(size: 54, weight: .bold)).lineSpacing(2)
                Text(sub).font(.system(size: 23, weight: .medium)).opacity(0.85)
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.18), radius: 8, y: 2)
            .frame(width: 440, alignment: .leading).padding(.leading, 84).offset(y: a.count > 7 ? CGFloat(Double(a[7])!) : 0)
        }.frame(width: size.width, height: size.height)
    }
}
func windows() -> [(CGWindowID, CGRect)] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).compactMap { w in
        guard w[kCGWindowOwnerPID as String] as? pid_t == pid else { return nil }
        let r = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
        guard r.width > 150, r.height > 120 else { return nil }
        return (w[kCGWindowNumber as String] as! CGWindowID, r)
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
Task { @MainActor in
    let ws = windows(); guard !ws.isEmpty else { print("no windows"); exit(1) }
    let u = ws.map(\.1).reduce(ws[0].1) { $0.union($1) } // coordenadas CG, origen arriba
    let mainH = NSScreen.screens[0].frame.height
    // The windows go on the right, in the middle.
    let rightMargin: CGFloat = a.count > 6 ? CGFloat(Double(a[6])!) : 110
    var bd = CGRect(x: u.maxX + rightMargin - size.width, y: u.midY - size.height / 2, width: size.width, height: size.height)
    bd.origin.x.round(); bd.origin.y.round()
    let w = NSWindow(contentRect: CGRect(x: bd.minX, y: mainH - bd.maxY, width: bd.width, height: bd.height), styleMask: .borderless, backing: .buffered, defer: false)
    w.contentView = NSHostingView(rootView: Backdrop()); w.isOpaque = true; w.hasShadow = false
    w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    w.setFrame(CGRect(x: bd.minX, y: mainH - bd.maxY, width: bd.width, height: bd.height), display: true); w.orderFrontRegardless()
    try await Task.sleep(for: .seconds(1))
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let ids = Set(ws.map(\.0) + [CGWindowID(w.windowNumber)])
    let display = content.displays.first { $0.frame.intersects(u) }!
    // What's outside the screen would be black in the picture.
    guard display.frame.contains(bd) else { print("the background doesn't fit on the screen"); exit(1) }
    let cfg = SCStreamConfiguration(); cfg.width = 2560; cfg.height = 1600; cfg.showsCursor = false; cfg.captureResolution = .best
    cfg.sourceRect = bd.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: content.windows.filter { ids.contains($0.windowID) }), configuration: cfg)
    let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!); try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    exit(0)
}
app.run()
