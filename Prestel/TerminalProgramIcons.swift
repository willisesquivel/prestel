import AppKit
import SwiftUI

extension TerminalProgramIcon: ExpressibleByStringLiteral {
    init(stringLiteral value: String) {
        self = .sfSymbol(value)
    }
}

extension TerminalSession {
    var sidebarIcon: TerminalProgramIcon {
        if kind == .settings { return .sfSymbol("gearshape.fill") }
        return activeProgram?.icon ?? .terminal
    }
}

enum TerminalProgramIconCatalog {
    private struct Index: Decodable {
        struct Entry: Decodable {
            let title: String
            let offset: Int?
            let length: Int?
            let file: String?
        }

        let icons: [String: Entry]
        let aliases: [String: String]
    }

    private static let index: Index? = {
        guard let url = resourceURL(file: "index.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Index.self, from: data)
    }()
    nonisolated(unsafe) private static let imageCache = NSCache<NSString, NSImage>()
    nonisolated(unsafe) private static let tintedCache = NSCache<NSString, NSImage>()
    private static let packData: Data? = {
        guard let url = resourceURL(file: "icons.pack") else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }()

    private static let blockedExecutableCollisions: Set<String> = ["less", "man", "env"]

    static func canonicalKey(forExecutable executable: String) -> String? {
        let normalized = normalize(executable)
        guard !blockedExecutableCollisions.contains(normalized) else { return nil }
        guard let index else { return nil }
        if let key = index.aliases[normalized] { return key }
        if index.icons[normalized] != nil { return normalized }
        let trailingDigits = normalized.reversed().prefix(while: { $0.isNumber }).count
        if trailingDigits > 0, trailingDigits < normalized.count {
            let stem = String(normalized.dropLast(trailingDigits))
            if let key = index.aliases[stem] { return key }
            if index.icons[stem] != nil { return stem }
        }
        return nil
    }

    static func title(for key: String) -> String? {
        index?.icons[key]?.title
    }

    static func normalize(_ value: String) -> String {
        String(value.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static func resourceURL(file: String) -> URL? {
        let bundles = [Bundle.main] + Bundle.allBundles
        for bundle in bundles {
            if let directory = bundle.resourceURL?.appendingPathComponent("TerminalIcons", isDirectory: true) {
                let url = directory.appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        for bundle in bundles {
            if let url = bundle.url(forResource: file, withExtension: nil), FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    static func image(for key: String) -> NSImage? {
        if let cached = imageCache.object(forKey: key as NSString) { return cached }
        guard let index, let entry = index.icons[key] else { return nil }
        let data: Data?
        if let offset = entry.offset, let length = entry.length, let packData,
           offset >= 0, length > 0, offset + length <= packData.count {
            data = packData.subdata(in: offset..<(offset + length))
        } else if let file = entry.file, let url = resourceURL(file: file) {
            data = try? Data(contentsOf: url)
        } else {
            data = nil
        }
        guard let data, let image = NSImage(data: data) else { return nil }
        image.isTemplate = true
        imageCache.setObject(image, forKey: key as NSString)
        return image
    }

    static func tintedImage(for key: String, color: NSColor, size: CGFloat) -> NSImage? {
        guard let source = image(for: key) else { return nil }
        let cacheKey = "\(key)-\(size)-\(color.description)" as NSString
        if let cached = tintedCache.object(forKey: cacheKey) { return cached }
        guard let output = source.copy() as? NSImage else { return nil }
        output.size = NSSize(width: size, height: size)
        output.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill(using: .sourceAtop)
        output.unlockFocus()
        output.isTemplate = false
        tintedCache.setObject(output, forKey: cacheKey)
        return output
    }
}

struct IconBoxStyle {
    static let cornerRatio: CGFloat = 0.235
    static let glyphRatio: CGFloat = 0.62
    static let rimWidth: CGFloat = 0.5
    static let shadowBlur: CGFloat = 1
    static let shadowDrop: CGFloat = 0.6

    let top: NSColor
    let bottom: NSColor
    let rim: [NSColor]
    let glyph: NSColor
    let shadow: NSColor

    init(dark: Bool) {
        top = NSColor(srgbRed: 155 / 255, green: 155 / 255, blue: 160 / 255, alpha: 1)
        bottom = NSColor(srgbRed: 139 / 255, green: 139 / 255, blue: 144 / 255, alpha: 1)
        rim = [NSColor(white: 1, alpha: 0.26), NSColor(white: 1, alpha: 0.04), NSColor(white: 1, alpha: 0.08)]
        glyph = NSColor(white: 0.97, alpha: 1)
        shadow = NSColor(white: 0, alpha: dark ? 0.28 : 0.15)
    }
}

struct SoftIconBoxStyle {
    /// Matches Lume's settings sidebar tab icon (22pt rounded square, 6pt continuous radius,
    /// `Color.primary.opacity(dark ? 0.08 : 0.06)` fill, `.primary` monochrome glyph at 12pt medium).
    static let cornerRatio: CGFloat = 6.0 / 22.0
    static let glyphRatio: CGFloat = 0.66
    static let assetGlyphRatio: CGFloat = 0.62

    static func fillOpacity(dark: Bool) -> Double {
        dark ? 0.08 : 0.06
    }
}

enum TerminalProgramIconArt {
    /// Draws into an unflipped context only.
    static func drawBox(_ icon: TerminalProgramIcon, in rect: CGRect) {
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let style = IconBoxStyle(dark: dark)
        let radius = rect.width * IconBoxStyle.cornerRatio
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = style.shadow
        shadow.shadowBlurRadius = IconBoxStyle.shadowBlur * 2
        shadow.shadowOffset = NSSize(width: 0, height: -IconBoxStyle.shadowDrop)
        shadow.set()
        style.bottom.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: style.top, ending: style.bottom)?.draw(in: path, angle: -90)

        let inset = IconBoxStyle.rimWidth / 2
        let rimPath = NSBezierPath(
            roundedRect: rect.insetBy(dx: inset, dy: inset),
            xRadius: radius - inset,
            yRadius: radius - inset
        )
        if let gradient = NSGradient(colors: style.rim), let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.addPath(rimPath.cgPath)
            context.setLineWidth(IconBoxStyle.rimWidth)
            context.replacePathWithStrokedPath()
            context.clip()
            gradient.draw(in: rect, angle: -90)
            context.restoreGState()
        }

        let side = rect.width * IconBoxStyle.glyphRatio
        let glyphRect = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        draw(icon, in: glyphRect, color: style.glyph)
    }

    static func drawSoftBox(_ icon: TerminalProgramIcon, in rect: CGRect) {
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let radius = rect.width * SoftIconBoxStyle.cornerRatio
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(SoftIconBoxStyle.fillOpacity(dark: dark)).setFill()
        path.fill()

        let ratio: CGFloat
        if case .asset = icon {
            ratio = SoftIconBoxStyle.assetGlyphRatio
        } else {
            ratio = SoftIconBoxStyle.glyphRatio
        }
        let side = rect.width * ratio
        let glyphRect = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        draw(icon, in: glyphRect, color: .labelColor, weight: .medium)
    }

    static func draw(_ icon: TerminalProgramIcon, in rect: CGRect, color: NSColor, weight: NSFont.Weight = .regular) {
        switch icon {
        case .asset(let key):
            guard let image = TerminalProgramIconCatalog.tintedImage(for: key, color: color, size: max(rect.width, rect.height) * 2) else { return }
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        case .sfSymbol(let name):
            let configuration = NSImage.SymbolConfiguration(pointSize: rect.width * 0.78, weight: weight)
                .applying(.init(paletteColors: [color]))
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) else { return }
            let size = image.size
            let target = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
}

struct TerminalProgramIconView: View {
    let icon: TerminalProgramIcon
    var size: CGFloat = 12
    var tint: Color = .primary
    var weight: Font.Weight = .regular

    var body: some View {
        Group {
            switch icon {
            case .asset(let key):
                if let image = TerminalProgramIconCatalog.image(for: key) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .renderingMode(.template)
                        .aspectRatio(contentMode: .fit)
                }
            case .sfSymbol(let name):
                Image(systemName: name)
                    .font(.system(size: size * 0.82, weight: weight))
                    .symbolRenderingMode(.monochrome)
            }
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
