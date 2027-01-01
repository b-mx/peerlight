// Creates the screenshots of the README: just screenshots
//
// These show the real views and dialogs of the app, only the tunnels are made up. Never use real names, addresses or
// keys here: use the ranges that are reserved for documentation (192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24).

import SwiftUI

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
UserDefaults.standard.register(defaults: Setting.defaults)
for name in ["attention", "connected", "off"] {
    let icon = NSImage(contentsOfFile: "Resources/menubar-\(name)Template.pdf")!
    icon.setName("menubar-\(name)Template")
    icon.isTemplate = true
}

// MARK: Example data

let now = Date()

// peers: endpoint, allowed IPs, and seconds since the last handshake or nil if it isn't responding
func example(_ name: TunnelName, _ interface: String?, _ address: String,
             _ peers: [(endpoint: String, allowedIPs: String, handshake: Double?)]) -> TunnelStatus
{
    let tunnel = Tunnel(name: name, interface: interface, configuration: "[Interface]\nAddress = \(address)\n"
        + peers.map {
            "[Peer]\nEndpoint = \($0.endpoint)\nAllowedIPs = \($0.allowedIPs)"
                + ($0.endpoint == "203.0.113.40:51820" ? "" : "\nPresharedKey = hidden")
        }.joined(separator: "\n"))
    var health = TunnelHealth()
    for time in [0.0, 5, 40] {
        health.update(Dictionary(uniqueKeysWithValues: zip(tunnel.peers, peers).map { peer, example in
            (peer.id, [now.timeIntervalSince1970 - (example.handshake ?? 400), example.handshake == nil ? 148 * time : 9])
        }), now: now, time: time)
    }
    return TunnelStatus(tunnel, health: interface == nil ? nil : health)
}

func traffic(_ rx: UInt64, _ tx: UInt64, scale: Double) -> Traffic {
    var counters = TrafficCounters(rx: rx, tx: tx)
    var traffic = Traffic(counters, at: 0)
    for second in 1 ... 60 {
        counters.rx += UInt64(scale * (2.4 * (1.1 + sin(Double(second) / 5)) + Double(second * 7919 % 13) * 0.06))
        counters.tx += UInt64(scale * (0.7 * (1.2 + cos(Double(second) / 4)) + Double(second * 104_729 % 11) * 0.05))
        traffic.add(counters, at: Double(second))
    }
    return traffic
}

let office = example("office", "utun4", "10.20.0.100/32", [
    ("198.51.100.20:51820", "10.20.0.1/32", 42), ("203.0.113.40:51820", "10.20.0.2/32", 65),
])
let failingOffice = example("office", "utun4", "10.20.0.100/32", [
    ("198.51.100.20:51820", "10.20.0.1/32", 42), ("vpn.example.com:51820", "10.20.0.2/32", nil),
])
let homelab = example("homelab", "utun5", "10.8.1.100/32", [("192.0.2.41:51820", "10.8.1.0/24", 12)])
let travel = example("travel", nil, "10.2.0.9/32", [("192.0.2.80:51820", "0.0.0.0/0", nil)])
var overlapping = example("client", "utun6", "10.8.1.7/32", [("203.0.113.9:51820", "10.8.1.0/24", 30)])
overlapping.overlaps = overlapping.tunnel.overlaps(with: [homelab.tunnel])

// MARK: Images of the app

func image(of view: NSView, hasBackground: Bool = true) -> NSImage {
    let content = newBitmap(view.bounds.size)
    view.cacheDisplay(in: view.bounds, to: content)
    return NSImage(size: view.bounds.size, flipped: false) { rect in
        // macOS draws the background of dialogs separately
        if !hasBackground {
            color(0xF6F6F6).setFill()
            rect.fill()
        }
        return content.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

func newBitmap(_ size: NSSize) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = size
    return bitmap
}

func wait(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }

func panel(_ tunnels: [TunnelStatus], open: [TunnelName] = [], dark: Bool = false, systemColors: Bool = false,
           update: String? = nil) -> NSImage
{
    UserDefaults.standard.register(defaults: [Setting.systemColors: systemColors])
    let model = PanelModel()
    model.tunnels = tunnels
    model.openTunnels = open
    model.update = update
    model.traffic = ["utun4": traffic(5_100_000_000, 270_000_000, scale: 1_000_000),
                     "utun5": traffic(57_000_000, 174_000_000, scale: 40000), "utun6": traffic(90000, 41000, scale: 900)]
    let screen = NSScreen.main!
    let window = Panel(model: model, anchor: NSRect(x: screen.frame.midX, y: screen.visibleFrame.maxY, width: 30, height: 24),
                       screen: screen) {}
    model.maxHeight = 2000
    window.alphaValue = 0
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.orderFront(nil)
    wait(0.35)
    defer { window.close() }
    // the blur behind it can't be captured and would be gray, see backdrop
    return image(of: window.contentView!.subviews.last!)
}

// macOS doesn't always make this the active app, that would show everything in gray
class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { return true }
    override var isMainWindow: Bool { return true }
    @objc func hasKeyAppearance() -> Bool { return true }
    @objc func _hasActiveAppearance() -> Bool { return true }
    @objc func _hasKeyAppearance() -> Bool { return true }
    @objc func _hasMainAppearance() -> Bool { return true }
}

// As macOS shows it, for what can't be drawn by the app itself like the selection in a sidebar. An app can always
// capture its own windows, but the function for that is hidden from Swift.
func image(of window: NSWindow) -> NSImage {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Capture.self)
    object_setClass(window, ActiveWindow.self)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    wait(0.8)
    defer { window.close() }
    // only this window, without its shadow
    let image = capture(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)!.takeRetainedValue()
    return NSImage(cgImage: image, size: window.frame.size)
}

// show runs a dialog, which is closed again once there is an image of it
func dialog(_ show: () -> Void) -> NSImage {
    var result: NSImage?
    let timer = Timer(timeInterval: 0.5, repeats: false) { _ in
        guard let window = NSApp.modalWindow else { return }
        result = image(of: window.contentView!.superview!, hasBackground: false)
        NSApp.abortModal()
    }
    RunLoop.main.add(timer, forMode: .common)
    show()
    return result!
}

// MARK: Cards

func color(_ value: Int) -> NSColor {
    return NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                   blue: CGFloat(value & 255) / 255, alpha: 1)
}

struct Item {
    let image: NSImage
    // position of the top left corner, parts outside of the card are cut off
    let x: CGFloat, y: CGFloat
    var scale: CGFloat = 1
    // part of the image to show, as distance from its top
    var rows: ClosedRange<CGFloat>?
    var columns: ClosedRange<CGFloat>?
    var radius: CGFloat = 14
    // what is behind a translucent panel
    var backdrop = 0xF4F4F5
}

func save(_ name: String, size: NSSize = NSSize(width: 400, height: 230), _ items: [Item]) {
    let bitmap = newBitmap(size), width = size.width, height = size.height
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.imageInterpolation = .high
    NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 20, yRadius: 20).addClip()
    color(0x3A4FE0).setFill()
    NSRect(origin: .zero, size: size).fill()
    for (x, archWidth, archHeight, fill) in [(0.08, 0.84, 0.94, 0x27359D), (0.32, 0.6, 0.7, 0x141A5A)] {
        let arch = NSRect(x: width * x, y: -width, width: width * archWidth, height: width + height * archHeight)
        color(fill).setFill()
        NSBezierPath(roundedRect: arch, xRadius: arch.width / 2, yRadius: arch.width / 2).fill()
    }
    for item in items {
        let rows = item.rows ?? 0 ... item.image.size.height
        let columns = item.columns ?? 0 ... item.image.size.width
        let source = NSRect(x: columns.lowerBound, y: item.image.size.height - rows.upperBound,
                            width: columns.upperBound - columns.lowerBound,
                            height: rows.upperBound - rows.lowerBound)
        let frame = NSRect(x: item.x, y: height - item.y - source.height * item.scale,
                           width: source.width * item.scale, height: source.height * item.scale)
        let shape = NSBezierPath(roundedRect: frame, xRadius: item.radius * item.scale, yRadius: item.radius * item.scale)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 28
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.set()
        color(item.backdrop).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        item.image.draw(in: frame, from: source, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/\(name).png"))
    print("docs/\(name).png")
}

// the relevant part of a panel, in the center
func crop(_ image: NSImage, _ rows: ClosedRange<CGFloat>) -> Item {
    let scale: CGFloat = 1.15
    return Item(image: image, x: (400 - image.size.width * scale) / 2,
                y: (230 - (rows.upperBound - rows.lowerBound) * scale) / 2, scale: scale, rows: rows)
}

NSApp.appearance = NSAppearance(named: .aqua)

let light = panel([office], open: ["office"]), dark = panel([office], open: ["office"], dark: true)
save("menu", size: NSSize(width: 760, height: light.size.height + 80), [
    Item(image: light, x: 40, y: 40), Item(image: dark, x: 400, y: 40, backdrop: 0x181C40),
])

save("tunnels", [Item(image: panel([homelab, office, travel]), x: 40, y: 28)])
save("traffic", [crop(light, 76 ... 210)])
save("health", [crop(panel([failingOffice], open: ["office"]), 210 ... 388)])
save("recovery", [
    Item(image: panel([failingOffice]), x: 40, y: 36, rows: 26 ... 78),
    Item(image: panel([office]), x: 40, y: 140, rows: 26 ... 78),
])
save("overlap", [crop(panel([overlapping], open: ["client"]), 210 ... 334)])
save("updates", [crop(panel([office], update: "1.4.0"), 26 ... 158)])
save("colors", [
    Item(image: light, x: 20, y: 28, scale: 0.55),
    Item(image: panel([office], open: ["office"], systemColors: true), x: 204, y: 28, scale: 0.55),
])
UserDefaults.standard.register(defaults: [Setting.systemColors: false])

func manage(_ page: ManagePage) -> NSImage {
    let model = PanelModel()
    model.tunnels = [homelab, office, travel]
    model.turnOn = ["homelab": .trustedWiFi, "office": .trustedWiFi, "travel": .otherWiFi]
    model.trustedWiFi = ["Home", "Office"]
    model.network = WiFiNetwork(name: "Home", hasPassword: true)
    model.isWiFiAuthorized = true
    model.page = page
    let window = manageWindow(model)
    window.contentView = NSHostingView(rootView: ManageView(model: model).environment(\.controlActiveState, .key))
    return image(of: window)
}
let window = manage(.tunnel("office"))
save("manage", size: NSSize(width: 760, height: window.size.height + 60), [Item(image: window, x: 50, y: 30)])
save("preshared-key", [crop(light, 210 ... 334)])
save("settings", [Item(image: manage(.general), x: 20, y: 48, scale: 0.8, rows: 40 ... 208, columns: 211 ... 660)])
save("wifi", [Item(image: manage(.wiFi), x: 20, y: 42, scale: 0.8, rows: 40 ... 222, columns: 211 ... 660)])

// base64 of "peerlight-test-key-not-a-secret!"
let key = "cGVlcmxpZ2h0LXRlc3Qta2V5LW5vdC1hLXNlY3JldCE=" // gitleaks:allow
let configuration = """
[Interface]
PrivateKey = \(key)
Address = 192.0.2.10/32
PostUp = /usr/local/bin/mount-shares

[Peer]
PublicKey = \(key)
Endpoint = vpn.example.com
AllowedIPs = 198.51.100.0/24
KeepAlive = 25
"""
let editor = dialog { configurationEditor(name: "office", text: configuration, connected: false).0.runModal() }
save("editor", [
    Item(image: editor, x: 20, y: 22, scale: 0.86, rows: 128 ... 282),
    Item(image: editor, x: 20, y: 168, scale: 0.86, rows: 433 ... 471, radius: 10),
])

let app = AppDelegate()
let commands = dialog {
    _ = app.acceptConfiguration("office", "[Interface]\nPrivateKey = \(key)\nPostUp = /usr/local/bin/mount-shares")
}
// without the icon, as only a complete app has that
save("import", [Item(image: commands, x: (400 - commands.size.width) / 2, y: 11, rows: 92 ... 300)])

let longName = "office-notebook_development"
let naming = dialog { tunnelNameDialog(file: longName, suggestion: suggestedTunnelName(longName)).0.runModal() }
save("import-name", [Item(image: naming, x: (400 - naming.size.width) / 2, y: 17, rows: 92 ... 288)])
