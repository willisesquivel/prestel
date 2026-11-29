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

enum TerminalProgramIconArt {
    static func draw(_ icon: TerminalProgramIcon, in rect: CGRect, color: NSColor) {
        switch icon {
        case .asset(let key):
            guard let image = TerminalProgramIconCatalog.tintedImage(for: key, color: color, size: max(rect.width, rect.height) * 2) else { return }
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        case .sfSymbol(let name):
            let configuration = NSImage.SymbolConfiguration(pointSize: rect.width * 0.78, weight: .regular)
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
                    .font(.system(size: size * 0.82, weight: .regular))
                    .symbolRenderingMode(.monochrome)
            }
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
