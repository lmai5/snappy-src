#if HERO_SHOT
// Local-only tool for the website screenshot; never in a release (build with -Xswiftc -DHERO_SHOT).
// `Snappy --hero-shot <pid> <out.png>`: snaps that app's front window to the left half with Snap
// Assist, then saves the screen below the menu bar with every window's content blurred.
import AppKit
import CoreImage
import ScreenCaptureKit

enum HeroShot {
    static var isActive: Bool { CommandLine.arguments.contains("--hero-shot") }

    static func run() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--hero-shot"), args.count > i + 2,
              let pid = pid_t(args[i + 1]), let screen = NSScreen.main else { return }
        let out = URL(fileURLWithPath: args[i + 2])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let w = Window.windows(of: pid).first else { return finish("no window for pid \(pid)") }
            Snapper.shared.snap(w, to: .left, on: screen, glide: false, assist: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { capture(screen: screen, to: out) }
        }
    }

    /// Blurs card thumbnails before they're shown.
    static func blurred(_ image: CGImage) -> CGImage { blur(image, radius: 14) }

    private static func capture(screen: NSScreen, to out: URL) {
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
            guard let display = content?.displays.first(where: { $0.displayID == screen.displayID }) else {
                return finish("no display")
            }
            let config = SCStreamConfiguration()
            let scale = screen.backingScaleFactor
            config.width = Int(screen.frame.width * scale)
            config.height = Int(screen.frame.height * scale)
            config.showsCursor = false
            SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []),
                                             configuration: config) { image, error in
                guard let image else { return finish("capture failed: \(String(describing: error))") }
                DispatchQueue.main.async { save(image, screen: screen, to: out) }
            }
        }
    }

    private static func save(_ image: CGImage, screen: NSScreen, to out: URL) {
        let scale = screen.backingScaleFactor
        let full = screen.frame, visible = screen.visibleFrame
        // Pixel rects are top-left based; AppKit rects are bottom-left based.
        func px(_ r: CGRect) -> CGRect {
            CGRect(x: (r.minX - full.minX) * scale, y: (full.maxY - r.maxY) * scale,
                   width: r.width * scale, height: r.height * scale).integral
        }
        // Blur the snapped window (left half) under its title bar; Snap Assist's cards are already blurred.
        let left = Snap.left.rect(in: visible)
        let titleBar: CGFloat = 26
        let content = px(CGRect(x: left.minX, y: left.minY, width: left.width, height: left.height - titleBar))
        var result = image
        if let region = image.cropping(to: content) {
            let blurredRegion = blur(region, radius: 18)
            let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            ctx.draw(blurredRegion, in: CGRect(x: content.minX, y: CGFloat(image.height) - content.maxY,
                                               width: content.width, height: content.height))
            result = ctx.makeImage() ?? image
        }
        // Drop the menu bar and Dock: keep only the visible frame.
        let crop = px(visible)
        let final = result.cropping(to: crop) ?? result
        let rep = NSBitmapImageRep(cgImage: final)
        do {
            try rep.representation(using: .png, properties: [:])!.write(to: out)
            finish("saved \(out.path) \(final.width)x\(final.height)")
        } catch {
            finish("write failed: \(error)")
        }
    }

    private static func blur(_ image: CGImage, radius: Double) -> CGImage {
        let input = CIImage(cgImage: image)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: input.extent)
        return CIContext().createCGImage(output, from: input.extent) ?? image
    }

    private static func finish(_ message: String) {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        SnapAssist.shared.dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0 }
}
#endif
