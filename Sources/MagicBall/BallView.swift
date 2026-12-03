import AppKit
import QuartzCore
import MagicBallCore

// MARK: - Skins and colours

enum BallSize: String, Codable, CaseIterable {
  case small, medium, large
  var displayName: String { rawValue.capitalized }
  var diameter: CGFloat {
    switch self {
    case .small: 26
    case .medium: 36
    case .large: 50
    }
  }
}

enum BallSkin: String, Codable, CaseIterable {
  case orb, rasengan, football, sun, earth, bounce

  var displayName: String {
    switch self {
    case .orb: "Magic orb"
    case .rasengan: "Rasen"
    case .football: "Football"
    case .sun: "Sun"
    case .earth: "Earth"
    case .bounce: "Bounce ball"
    }
  }

  var icon: String {
    switch self {
    case .orb: "sparkles"
    case .rasengan: "tornado"
    case .football: "soccerball"
    case .sun: "sun.max.fill"
    case .earth: "globe.americas.fill"
    case .bounce: "circle.circle.fill"
    }
  }
}

extension NSColor {
  convenience init(hex: UInt32, alpha: CGFloat = 1) {
    self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
  }

  static func fromHex(_ s: String) -> NSColor? {
    let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
    guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
    return NSColor(hex: v)
  }

  var hexString: String {
    let c = usingColorSpace(.sRGB) ?? self
    return String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
  }

  func mix(_ other: NSColor, _ f: CGFloat) -> NSColor {
    (usingColorSpace(.sRGB) ?? self).blended(withFraction: f, of: other.usingColorSpace(.sRGB) ?? other) ?? self
  }

  func hueShift(_ d: CGFloat) -> NSColor {
    let c = usingColorSpace(.sRGB) ?? self
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    return NSColor(hue: (h + d + 1).truncatingRemainder(dividingBy: 1), saturation: s, brightness: min(1, b * 1.1), alpha: a)
  }
}

enum BallColors {
  static let presets: [(String, UInt32)] = [
    ("Violet", 0x6A4CF5), ("Indigo", 0x4F46E5), ("Ocean", 0x0EA5E9), ("Teal", 0x14B8A6), ("Emerald", 0x10B981),
    ("Gold", 0xF59E0B), ("Coral", 0xF97362), ("Crimson", 0xE11D48), ("Rose", 0xEC4899), ("Graphite", 0x6B7280),
  ]
  static let defaultOrb = NSColor(hex: 0x6A4CF5)
}

/// Colours per state: body gradient (light → deep), the swirl inside, and the glow.
private struct Palette {
  var light: NSColor, mid: NSColor, deep: NSColor, swirl: [NSColor], glow: NSColor

  static func orb(_ base: NSColor) -> Palette {
    let a = base.hueShift(-0.14), b = base.hueShift(0.12)
    return Palette(light: base.mix(.white, 0.55), mid: base, deep: base.mix(.black, 0.72),
                   swirl: [a.withAlphaComponent(0.75), b.withAlphaComponent(0.6), base.withAlphaComponent(0), a.withAlphaComponent(0.75)],
                   glow: base.mix(.white, 0.15))
  }

  static func of(_ state: BallState) -> Palette {
    func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(hex: hex, alpha: a) }
    switch state {
    case .idle:
      return orb(BallColors.defaultOrb)
    case .listening:
      return Palette(light: c(0xFFB3C7), mid: c(0xF0386B), deep: c(0x5C0A26), swirl: [c(0xFFD166, 0.7), c(0xFF4D8D, 0.6), c(0xF0386B, 0.0), c(0xFFD166, 0.7)], glow: c(0xFF4D8D))
    case .transcribing:
      return Palette(light: c(0xFFE0A3), mid: c(0xF59E0B), deep: c(0x5A3300), swirl: [c(0xFFFFFF, 0.6), c(0xFFB020, 0.5), c(0xF59E0B, 0.0), c(0xFFFFFF, 0.6)], glow: c(0xF59E0B))
    case .thinking:
      return Palette(light: c(0xA5F3FC), mid: c(0x2563EB), deep: c(0x0B1A4F), swirl: [c(0x67E8F9, 0.85), c(0xA78BFA, 0.6), c(0x2563EB, 0.0), c(0x67E8F9, 0.85)], glow: c(0x38BDF8))
    case .needsApproval:
      return Palette(light: c(0xFDE68A), mid: c(0xEA8A00), deep: c(0x4A2500), swirl: [c(0xFFF7D6, 0.7), c(0xFF6B00, 0.5), c(0xEA8A00, 0.0), c(0xFFF7D6, 0.7)], glow: c(0xFFB020))
    case .error:
      return Palette(light: c(0xFCA5A5), mid: c(0xDC2626), deep: c(0x450A0A), swirl: [c(0xFFE4E6, 0.6), c(0xF43F5E, 0.5), c(0xDC2626, 0.0), c(0xFFE4E6, 0.6)], glow: c(0xEF4444))
    case .success:
      return Palette(light: c(0xA7F3D0), mid: c(0x10B981), deep: c(0x053B2B), swirl: [c(0xECFEFF, 0.7), c(0x34D399, 0.5), c(0x10B981, 0.0), c(0xECFEFF, 0.7)], glow: c(0x34D399))
    }
  }
}

/// Per-skin lighting and idle look.
private struct SkinLook {
  var glow: NSColor
  var rim: NSColor
  var rimWidth: CGFloat
  var shadeAlpha: CGFloat
  var shadeColor: NSColor
  var specular: Float

  static func of(_ skin: BallSkin, color: NSColor) -> SkinLook {
    switch skin {
    case .orb: SkinLook(glow: color.mix(.white, 0.15), rim: .white.withAlphaComponent(0.35), rimWidth: 1, shadeAlpha: 0.55, shadeColor: .black, specular: 1)
    case .rasengan: SkinLook(glow: NSColor(hex: 0x38BDF8), rim: NSColor(hex: 0xBFF4FF, alpha: 0.55), rimWidth: 1, shadeAlpha: 0.35, shadeColor: NSColor(hex: 0x020B2E), specular: 0.3)
    case .football: SkinLook(glow: NSColor(white: 1, alpha: 0.8), rim: NSColor(white: 1, alpha: 0.5), rimWidth: 1, shadeAlpha: 0.45, shadeColor: .black, specular: 0.85)
    case .sun: SkinLook(glow: NSColor(hex: 0xFF9F1C), rim: NSColor(hex: 0xFFE066, alpha: 0.45), rimWidth: 1, shadeAlpha: 0.4, shadeColor: NSColor(hex: 0x9A2500), specular: 0.25)
    case .earth: SkinLook(glow: NSColor(hex: 0x4FA3FF), rim: NSColor(hex: 0x9FD8FF, alpha: 0.75), rimWidth: 1.4, shadeAlpha: 0.7, shadeColor: NSColor(hex: 0x020814), specular: 0.65)
    case .bounce: SkinLook(glow: NSColor(hex: 0xFF3B30), rim: NSColor(white: 1, alpha: 0.3), rimWidth: 1, shadeAlpha: 0.55, shadeColor: .black, specular: 1)
    }
  }
}

/// Renders into a CGImage at 3x, y axis up.
private func renderImage(size: CGSize, scale: CGFloat = 3, _ draw: (CGContext) -> Void) -> CGImage? {
  guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
  ctx.scaleBy(x: scale, y: scale)
  draw(ctx)
  return ctx.makeImage()
}

// MARK: - Ball view

/// A glossy sphere drawn with Core Animation layers. Skins swap the inside of
/// the sphere; halo, shading, highlight and rim are shared. Mouse handling
/// distinguishes click, double-click, right-click, hover and drag.
final class BallView: NSView {
  /// `control` is true for ⌃-click: start a new conversation even while busy.
  var onClick: (_ control: Bool) -> Void = { _ in }
  var onDoubleClick: (_ control: Bool) -> Void = { _ in }
  var onMenu: (NSEvent) -> Void = { _ in }
  var onDragEnded: () -> Void = {}
  var onHover: (Bool) -> Void = { _ in }
  var onOptionClick: () -> Void = {}

  private let diameter: CGFloat
  private let ground = CALayer()
  private let bouncer = CALayer()  // moves for the bounce animation
  private let halo = CALayer()
  private let sphere = CALayer()   // scales on hover and with the voice level
  private let behind = CALayer()   // outside the sphere's edge (sun rays)
  private let body = CALayer()     // circular mask
  private let skinRoot = CALayer()
  private let shade = CAGradientLayer()
  private let specular = CAGradientLayer()
  private let rim = CAShapeLayer()
  private let badge = CATextLayer()
  private let promptBadge = CATextLayer()
  private var orbBase: CAGradientLayer?
  private var orbSwirls: [CAGradientLayer] = []

  private(set) var skin: BallSkin = .orb
  private var color = BallColors.defaultOrb
  private var bounce = false
  private var state: BallState = .idle
  private var hovering = false
  private var mouseDownAt: NSPoint?
  private var windowOriginAtDown: NSPoint?
  private var dragged = false

  init(diameter: CGFloat) {
    self.diameter = diameter
    super.init(frame: NSRect(x: 0, y: 0, width: diameter + 24, height: diameter + 24))
    wantsLayer = true
    layer?.masksToBounds = false
    buildFrame()
    configure(skin: .orb, color: nil, bounce: false)
  }
  required init?(coder: NSCoder) { fatalError() }

  private var sphereFrame: CGRect {
    CGRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2 + 2, width: diameter, height: diameter)
  }

  private func buildFrame() {
    guard let root = layer else { return }
    let f = sphereFrame
    let d = diameter

    ground.frame = CGRect(x: f.minX + d * 0.18, y: f.minY - 4, width: d * 0.64, height: 6)
    ground.cornerRadius = 3
    ground.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
    ground.shadowColor = NSColor.black.cgColor; ground.shadowOpacity = 0.5; ground.shadowRadius = 4; ground.shadowOffset = .zero
    root.addSublayer(ground)

    bouncer.anchorPoint = CGPoint(x: 0.5, y: 0)
    bouncer.bounds = CGRect(origin: .zero, size: f.size)
    bouncer.position = CGPoint(x: f.midX, y: f.minY)
    root.addSublayer(bouncer)

    halo.frame = bouncer.bounds
    halo.cornerRadius = d / 2
    halo.shadowOffset = .zero
    halo.shadowRadius = 7
    halo.shadowOpacity = 0.7
    halo.shadowPath = CGPath(ellipseIn: CGRect(origin: .zero, size: f.size), transform: nil)
    bouncer.addSublayer(halo)

    sphere.frame = bouncer.bounds
    bouncer.addSublayer(sphere)
    behind.frame = sphere.bounds
    sphere.addSublayer(behind)

    body.frame = sphere.bounds
    body.cornerRadius = d / 2
    body.masksToBounds = true
    sphere.addSublayer(body)
    skinRoot.frame = body.bounds
    body.addSublayer(skinRoot)

    shade.frame = body.bounds
    shade.type = .radial
    shade.startPoint = CGPoint(x: 0.42, y: 0.62)
    shade.endPoint = CGPoint(x: 1.05, y: -0.05)
    shade.locations = [0, 0.55, 1]
    body.addSublayer(shade)

    specular.frame = CGRect(x: d * 0.17, y: d * 0.52, width: d * 0.46, height: d * 0.34)
    specular.type = .radial
    specular.startPoint = CGPoint(x: 0.5, y: 0.5)
    specular.endPoint = CGPoint(x: 1, y: 1)
    specular.colors = [NSColor.white.withAlphaComponent(0.85).cgColor, NSColor.white.withAlphaComponent(0.25).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
    specular.locations = [0, 0.45, 1]
    specular.transform = CATransform3DMakeRotation(-.pi / 9, 0, 0, 1)
    body.addSublayer(specular)

    rim.frame = sphere.bounds
    rim.path = CGPath(ellipseIn: sphere.bounds.insetBy(dx: 0.5, dy: 0.5), transform: nil)
    rim.fillColor = NSColor.clear.cgColor
    sphere.addSublayer(rim)

    // Warning badge, top-right of the sphere: Wispr Flow chosen but unavailable.
    let b = max(12, d * 0.34)
    badge.frame = CGRect(x: f.maxX - b * 0.75, y: f.maxY - b * 0.75, width: b, height: b)
    badge.cornerRadius = b / 2
    badge.backgroundColor = NSColor(hex: 0xF59E0B).cgColor
    badge.borderColor = NSColor(white: 0.05, alpha: 1).cgColor
    badge.borderWidth = 1.5
    badge.string = "!"
    badge.font = NSFont.systemFont(ofSize: b * 0.7, weight: .heavy)
    badge.fontSize = b * 0.7
    badge.alignmentMode = .center
    badge.foregroundColor = NSColor.black.cgColor
    badge.contentsScale = 3
    badge.isHidden = true
    root.addSublayer(badge)

    // Prompt-creator badge, bottom-left: a small pen.
    promptBadge.frame = CGRect(x: f.minX - b * 0.25, y: f.minY - b * 0.2, width: b, height: b)
    promptBadge.cornerRadius = b / 2
    promptBadge.backgroundColor = NSColor(hex: 0xF6F4F4).cgColor
    promptBadge.borderColor = NSColor(hex: 0xE11D48).cgColor
    promptBadge.borderWidth = 1.5
    promptBadge.string = "✎"
    promptBadge.fontSize = b * 0.66
    promptBadge.alignmentMode = .center
    promptBadge.foregroundColor = NSColor(hex: 0xE11D48).cgColor
    promptBadge.contentsScale = 3
    promptBadge.isHidden = true
    root.addSublayer(promptBadge)
  }

  func setPromptMode(_ on: Bool) {
    guard promptBadge.isHidden == on else { return }
    promptBadge.isHidden = !on
    let a = CABasicAnimation(keyPath: "transform.scale")
    a.fromValue = on ? 0.3 : 1.2; a.toValue = 1; a.duration = 0.25
    promptBadge.add(a, forKey: "pop")
  }

  func setWarning(_ on: Bool) {
    guard badge.isHidden == on else { return }
    badge.isHidden = !on
    if on {
      let a = CABasicAnimation(keyPath: "transform.scale")
      a.fromValue = 0.4; a.toValue = 1; a.duration = 0.25
      badge.add(a, forKey: "pop")
    }
  }

  // MARK: configure

  func configure(skin: BallSkin, color: NSColor?, bounce: Bool) {
    self.skin = skin
    self.color = color ?? BallColors.defaultOrb
    self.bounce = bounce
    skinRoot.sublayers?.forEach { $0.removeFromSuperlayer() }
    behind.sublayers?.forEach { $0.removeFromSuperlayer() }
    orbBase = nil
    orbSwirls = []
    let b = body.bounds
    switch skin {
    case .orb: buildOrb(b)
    case .rasengan: buildRasengan(b)
    case .football: buildFootball(b)
    case .sun: buildSun(b)
    case .earth: buildEarth(b)
    case .bounce: buildBounce(b)
    }
    let look = SkinLook.of(skin, color: self.color)
    shade.colors = [NSColor.clear.cgColor, NSColor.clear.cgColor, look.shadeColor.withAlphaComponent(look.shadeAlpha).cgColor]
    specular.opacity = look.specular
    apply(state, animated: false)
  }

  private func radial(_ frame: CGRect, _ colors: [NSColor], _ locations: [NSNumber], start: CGPoint = CGPoint(x: 0.36, y: 0.70), end: CGPoint = CGPoint(x: 1.15, y: -0.1)) -> CAGradientLayer {
    let g = CAGradientLayer()
    g.frame = frame
    g.type = .radial
    g.startPoint = start
    g.endPoint = end
    g.colors = colors.map(\.cgColor)
    g.locations = locations
    return g
  }

  private func buildOrb(_ b: CGRect) {
    let base = radial(b, [], [0, 0.45, 1])
    skinRoot.addSublayer(base)
    orbBase = base
    for i in 0..<2 {
      let s = CAGradientLayer()
      s.frame = b.insetBy(dx: -diameter * 0.15, dy: -diameter * 0.15)
      s.type = .conic
      s.startPoint = CGPoint(x: 0.5, y: 0.5)
      s.endPoint = CGPoint(x: 0.5, y: i == 0 ? 0 : 1)
      s.compositingFilter = "screenBlendMode"
      s.opacity = i == 0 ? 0.55 : 0.35
      skinRoot.addSublayer(s)
      orbSwirls.append(s)
    }
  }

  private func buildRasengan(_ b: CGRect) {
    let d = diameter
    skinRoot.addSublayer(radial(b, [NSColor(hex: 0xE8FFFF), NSColor(hex: 0x7FDBFF), NSColor(hex: 0x1E6BFF), NSColor(hex: 0x081A5C)], [0, 0.22, 0.6, 1],
                                start: CGPoint(x: 0.5, y: 0.5), end: CGPoint(x: 1, y: 1)))
    // Rotating blades of light, counter-rotating, at different speeds.
    for (i, cfg) in [(0.7, true, 0.9, 4), (1.1, false, 0.7, 5), (1.8, true, 0.6, 3)].enumerated() {
      let c = CAGradientLayer()
      c.frame = b.insetBy(dx: -d * 0.2, dy: -d * 0.2)
      c.type = .conic
      c.startPoint = CGPoint(x: 0.5, y: 0.5)
      c.endPoint = CGPoint(x: 0.5, y: 0)
      let lit = i == 1 ? NSColor(hex: 0x9BE7FF) : NSColor.white
      var cols: [CGColor] = []
      for k in 0..<(cfg.3 * 2) { cols.append(k % 2 == 0 ? lit.withAlphaComponent(0).cgColor : lit.withAlphaComponent(cfg.2).cgColor) }
      cols.append(cols[0])
      c.colors = cols
      c.compositingFilter = "screenBlendMode"
      c.opacity = 0.55
      skinRoot.addSublayer(c)
      spin(c, duration: cfg.0, clockwise: cfg.1)
    }
    // Spiral wind arcs.
    let arcs = CAShapeLayer()
    arcs.frame = b
    let path = CGMutablePath()
    let center = CGPoint(x: b.midX, y: b.midY)
    for k in 0..<4 {
      let r = d * (0.16 + 0.075 * CGFloat(k))
      let start = CGFloat(k) * 1.35
      path.addArc(center: center, radius: r, startAngle: start, endAngle: start + 2.1, clockwise: false)
      path.move(to: CGPoint(x: center.x + cos(start + .pi) * r, y: center.y + sin(start + .pi) * r))
      path.addArc(center: center, radius: r, startAngle: start + .pi, endAngle: start + .pi + 1.6, clockwise: false)
    }
    arcs.path = path
    arcs.strokeColor = NSColor.white.withAlphaComponent(0.75).cgColor
    arcs.fillColor = NSColor.clear.cgColor
    arcs.lineWidth = 1.1
    arcs.lineCap = .round
    arcs.compositingFilter = "screenBlendMode"
    skinRoot.addSublayer(arcs)
    spin(arcs, duration: 0.5, clockwise: true)
    // Bright pulsing core.
    let coreSize = d * 0.44
    let core = radial(CGRect(x: b.midX - coreSize / 2, y: b.midY - coreSize / 2, width: coreSize, height: coreSize),
                      [.white, NSColor.white.withAlphaComponent(0.7), NSColor.white.withAlphaComponent(0)], [0, 0.35, 1],
                      start: CGPoint(x: 0.5, y: 0.5), end: CGPoint(x: 1, y: 1))
    skinRoot.addSublayer(core)
    let pulse = CABasicAnimation(keyPath: "transform.scale")
    pulse.fromValue = 0.85; pulse.toValue = 1.15; pulse.duration = 0.35; pulse.autoreverses = true; pulse.repeatCount = .infinity
    core.add(pulse, forKey: "pulse")
  }

  private func buildFootball(_ b: CGRect) {
    let d = diameter
    skinRoot.addSublayer(radial(b, [.white, NSColor(white: 0.95, alpha: 1), NSColor(hex: 0xC4C9D2)], [0, 0.6, 1]))
    let tex = CALayer()
    tex.frame = b
    tex.contents = renderImage(size: CGSize(width: d, height: d)) { ctx in
      let c = CGPoint(x: d / 2, y: d / 2)
      func pent(_ center: CGPoint, _ r: CGFloat, _ rot: CGFloat) -> [CGPoint] {
        (0..<5).map { k in
          let a = rot + CGFloat(k) * 2 * .pi / 5
          return CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
        }
      }
      func fill(_ pts: [CGPoint]) {
        ctx.beginPath(); ctx.addLines(between: pts); ctx.closePath()
        ctx.setFillColor(NSColor(white: 0.08, alpha: 1).cgColor); ctx.fillPath()
      }
      ctx.addEllipse(in: CGRect(x: 0, y: 0, width: d, height: d)); ctx.clip()
      let r = d * 0.16
      let central = pent(c, r, .pi / 2)
      fill(central)
      var outerCenters: [CGPoint] = []
      var outers: [[CGPoint]] = []
      for k in 0..<5 {
        let a = .pi / 2 + CGFloat(k) * 2 * .pi / 5
        let oc = CGPoint(x: c.x + cos(a) * d * 0.44, y: c.y + sin(a) * d * 0.44)
        let op = pent(oc, r * 0.92, a + .pi)
        fill(op)
        outerCenters.append(oc); outers.append(op)
      }
      ctx.setStrokeColor(NSColor(white: 0.35, alpha: 0.9).cgColor)
      ctx.setLineWidth(d * 0.018)
      func closest(_ pts: [CGPoint], to p: CGPoint) -> CGPoint { pts.min { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) }! }
      for k in 0..<5 {
        let inner = closest(outers[k], to: central[k])
        ctx.move(to: central[k]); ctx.addLine(to: inner)
        let n = (k + 1) % 5
        ctx.move(to: closest(outers[k], to: outerCenters[n])); ctx.addLine(to: closest(outers[n], to: outerCenters[k]))
        for p in outers[k] where hypot(p.x - c.x, p.y - c.y) > d * 0.5 {
          ctx.move(to: p); ctx.addLine(to: CGPoint(x: c.x + (p.x - c.x) * 1.3, y: c.y + (p.y - c.y) * 1.3))
        }
      }
      ctx.strokePath()
    }
    skinRoot.addSublayer(tex)
    spin(tex, duration: 7, clockwise: true)
  }

  private func star(_ center: CGPoint, points n: Int, inner: CGFloat, outer: CGFloat) -> CGPath {
    let p = CGMutablePath()
    for i in 0..<(n * 2) {
      let r = i % 2 == 0 ? outer : inner
      let a = CGFloat(i) * .pi / CGFloat(n)
      let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
      if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    p.closeSubpath()
    return p
  }

  private func buildSun(_ b: CGRect) {
    let d = diameter
    let center = CGPoint(x: b.midX, y: b.midY)
    for cfg in [(16, 0.68, NSColor(hex: 0xFFB703, alpha: 0.55), 24.0, true), (12, 0.61, NSColor(hex: 0xFF7A00, alpha: 0.5), 17.0, false)] {
      let s = CAShapeLayer()
      s.frame = sphere.bounds
      s.path = star(center, points: cfg.0, inner: d * 0.46, outer: d * cfg.1)
      s.fillColor = cfg.2.cgColor
      s.shadowColor = NSColor(hex: 0xFFB703).cgColor; s.shadowRadius = 3; s.shadowOpacity = 0.8; s.shadowOffset = .zero
      behind.addSublayer(s)
      spin(s, duration: cfg.3, clockwise: cfg.4)
    }
    skinRoot.addSublayer(radial(b, [NSColor(hex: 0xFFFDE8), NSColor(hex: 0xFFE066), NSColor(hex: 0xFF9F1C), NSColor(hex: 0xE85D04)], [0, 0.28, 0.7, 1],
                                start: CGPoint(x: 0.45, y: 0.58), end: CGPoint(x: 1.05, y: -0.05)))
    for (i, cfg) in [(16.0, true), (11.0, false)].enumerated() {
      let c = CAGradientLayer()
      c.frame = b.insetBy(dx: -d * 0.15, dy: -d * 0.15)
      c.type = .conic
      c.startPoint = CGPoint(x: 0.5, y: 0.5)
      c.endPoint = CGPoint(x: i == 0 ? 0.5 : 1, y: 0)
      let a = NSColor(hex: 0xFFD60A), o = NSColor(hex: 0xFF6B00)
      c.colors = [a.withAlphaComponent(0), o.withAlphaComponent(0.7), a.withAlphaComponent(0), NSColor(hex: 0xFFB703, alpha: 0.6),
                  a.withAlphaComponent(0), o.withAlphaComponent(0.5), a.withAlphaComponent(0)].map(\.cgColor)
      c.compositingFilter = i == 0 ? "multiplyBlendMode" : "screenBlendMode"
      c.opacity = 0.45
      skinRoot.addSublayer(c)
      spin(c, duration: cfg.0, clockwise: cfg.1)
    }
  }

  private func buildEarth(_ b: CGRect) {
    let d = diameter
    skinRoot.addSublayer(radial(b, [NSColor(hex: 0x8FD3FF), NSColor(hex: 0x2A86E0), NSColor(hex: 0x0E4FA8), NSColor(hex: 0x06224F)], [0, 0.3, 0.7, 1]))
    let tileW = d * 2
    func scrolling(duration: Double, draw: @escaping (CGContext, CGFloat) -> Void) -> CALayer {
      let l = CALayer()
      l.anchorPoint = CGPoint(x: 0, y: 0.5)
      l.bounds = CGRect(x: 0, y: 0, width: tileW * 2, height: d)
      l.position = CGPoint(x: 0, y: d / 2)
      l.contents = renderImage(size: CGSize(width: tileW * 2, height: d), scale: 2.5) { ctx in
        draw(ctx, 0); draw(ctx, tileW)  // two copies so the loop is seamless
      }
      let a = CABasicAnimation(keyPath: "position.x")
      a.fromValue = 0; a.toValue = -tileW; a.duration = duration; a.repeatCount = .infinity
      l.add(a, forKey: "scroll")
      return l
    }
    func ellipse(_ ctx: CGContext, _ ox: CGFloat, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
      ctx.fillEllipse(in: CGRect(x: ox + (x - w) * tileW, y: (y - h) * d, width: 2 * w * tileW, height: 2 * h * d))
    }
    let land = scrolling(duration: 18) { ctx, ox in
      ctx.setFillColor(NSColor(hex: 0x3FA34D).cgColor)
      for e: (CGFloat, CGFloat, CGFloat, CGFloat) in [
        (0.12, 0.66, 0.07, 0.17), (0.16, 0.52, 0.05, 0.12), (0.19, 0.3, 0.035, 0.17), (0.1, 0.76, 0.06, 0.08),
        (0.5, 0.66, 0.11, 0.11), (0.6, 0.72, 0.1, 0.1), (0.52, 0.42, 0.045, 0.17), (0.72, 0.6, 0.07, 0.11), (0.66, 0.5, 0.04, 0.06),
        (0.85, 0.3, 0.045, 0.06), (0.36, 0.8, 0.03, 0.05),
      ] { ellipse(ctx, ox, e.0, e.1, e.2, e.3) }
      ctx.setFillColor(NSColor(hex: 0xA3925A, alpha: 0.85).cgColor)
      for e: (CGFloat, CGFloat, CGFloat, CGFloat) in [(0.55, 0.6, 0.05, 0.05), (0.52, 0.47, 0.025, 0.07), (0.15, 0.6, 0.025, 0.05), (0.85, 0.31, 0.025, 0.035)] {
        ellipse(ctx, ox, e.0, e.1, e.2, e.3)
      }
      ctx.setFillColor(NSColor(white: 0.97, alpha: 0.95).cgColor)
      ctx.fill(CGRect(x: ox, y: d * 0.9, width: tileW, height: d * 0.1))
      ctx.fill(CGRect(x: ox, y: 0, width: tileW, height: d * 0.07))
    }
    skinRoot.addSublayer(land)
    let clouds = scrolling(duration: 11) { ctx, ox in
      ctx.setFillColor(NSColor(white: 1, alpha: 0.7).cgColor)
      for e: (CGFloat, CGFloat, CGFloat, CGFloat) in [(0.08, 0.45, 0.07, 0.03), (0.3, 0.7, 0.09, 0.025), (0.45, 0.25, 0.06, 0.03), (0.7, 0.8, 0.08, 0.02), (0.9, 0.55, 0.06, 0.03), (0.62, 0.4, 0.05, 0.02)] {
        ellipse(ctx, ox, e.0, e.1, e.2, e.3)
      }
    }
    skinRoot.addSublayer(clouds)
  }

  private func buildBounce(_ b: CGRect) {
    skinRoot.addSublayer(radial(b, [NSColor(hex: 0xFFB4A8), NSColor(hex: 0xFF2D2D), NSColor(hex: 0xB00000), NSColor(hex: 0x420000)], [0, 0.35, 0.75, 1]))
    let d = diameter
    let glint = radial(CGRect(x: d * 0.6, y: d * 0.18, width: d * 0.22, height: d * 0.14), [NSColor.white.withAlphaComponent(0.35), NSColor.white.withAlphaComponent(0)], [0, 1],
                       start: CGPoint(x: 0.5, y: 0.5), end: CGPoint(x: 1, y: 1))
    skinRoot.addSublayer(glint)
  }

  // MARK: state

  func apply(_ newState: BallState, animated: Bool = true) {
    state = newState
    let look = SkinLook.of(skin, color: color)
    let p = newState == .idle ? Palette.orb(color) : Palette.of(newState)
    CATransaction.begin()
    CATransaction.setAnimationDuration(animated ? 0.35 : 0)
    if let base = orbBase {
      base.colors = [p.light.cgColor, p.mid.cgColor, p.deep.cgColor]
      orbSwirls.first?.colors = p.swirl.map(\.cgColor)
      orbSwirls.last?.colors = p.swirl.reversed().map(\.cgColor)
    }
    let idleLook = newState == .idle || skin == .orb
    halo.shadowColor = (newState == .idle ? look.glow : p.glow).cgColor
    rim.strokeColor = (idleLook ? look.rim : p.glow.withAlphaComponent(0.95)).cgColor
    rim.lineWidth = idleLook ? look.rimWidth : 2
    CATransaction.commit()

    if skin == .orb {
      let speed: Double = switch newState {
      case .idle, .success: 9
      case .listening: 3.5
      case .transcribing: 1.6
      case .thinking: 2.2
      case .needsApproval: 5
      case .error: 6
      }
      for (i, s) in orbSwirls.enumerated() { spin(s, duration: i == 0 ? speed : speed * 1.6, clockwise: i == 0) }
    }

    halo.removeAnimation(forKey: "pulse")
    let pulseState = newState == .needsApproval || newState == .transcribing || (skin != .orb && newState == .thinking)
    if pulseState || (skin == .sun && newState == .idle) {
      let pulse = CABasicAnimation(keyPath: "shadowRadius")
      pulse.fromValue = pulseState ? 4 : 7
      pulse.toValue = pulseState ? 11 : 12
      pulse.duration = pulseState ? 0.8 : 1.6
      pulse.autoreverses = true; pulse.repeatCount = .infinity
      halo.add(pulse, forKey: "pulse")
    }
    halo.shadowRadius = hovering ? 11 : 7
    updateBounce()
  }

  private func updateBounce() {
    let on = bounce && (state == .idle || state == .success)
    if !on {
      bouncer.removeAnimation(forKey: "bounce")
      ground.removeAnimation(forKey: "bounce")
      return
    }
    guard bouncer.animation(forKey: "bounce") == nil else { return }
    let y = bouncer.position.y
    let times: [NSNumber] = [0, 0.45, 0.88, 0.94, 1]
    let up = CAMediaTimingFunction(name: .easeOut), down = CAMediaTimingFunction(name: .easeIn), lin = CAMediaTimingFunction(name: .linear)
    func kf(_ path: String, _ values: [CGFloat]) -> CAKeyframeAnimation {
      let a = CAKeyframeAnimation(keyPath: path)
      a.values = values; a.keyTimes = times; a.timingFunctions = [up, down, lin, lin]
      return a
    }
    let group = CAAnimationGroup()
    group.animations = [kf("position.y", [y, y + 7, y, y, y]), kf("transform.scale.y", [1, 1.04, 1, 0.84, 1]), kf("transform.scale.x", [1, 0.97, 1, 1.12, 1])]
    group.duration = 0.95
    group.repeatCount = .infinity
    bouncer.add(group, forKey: "bounce")
    let g2 = CAAnimationGroup()
    g2.animations = [kf("transform.scale.x", [1, 0.65, 1, 1.15, 1]), kf("opacity", [1, 0.45, 1, 1, 1])]
    g2.duration = 0.95
    g2.repeatCount = .infinity
    ground.add(g2, forKey: "bounce")
  }

  private func spin(_ l: CALayer, duration: Double, clockwise: Bool) {
    let current = (l.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double) ?? 0
    l.removeAnimation(forKey: "spin")
    let a = CABasicAnimation(keyPath: "transform.rotation.z")
    a.fromValue = current
    a.toValue = current + (clockwise ? -1 : 1) * 2 * .pi
    a.duration = duration
    a.repeatCount = .infinity
    l.add(a, forKey: "spin")
  }

  /// Live microphone level, 0...1. Swells the glow and the sphere slightly.
  func setLevel(_ level: Float) {
    guard state == .listening else { return }
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.08)
    halo.shadowRadius = 6 + CGFloat(level) * 10
    halo.shadowOpacity = 0.6 + level * 0.4
    let s = 1 + CGFloat(level) * 0.06
    sphere.transform = CATransform3DMakeScale(s, s, 1)
    CATransaction.commit()
  }

  private func setHover(_ on: Bool) {
    hovering = on
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.2)
    let s: CGFloat = on ? 1.08 : 1
    sphere.transform = CATransform3DMakeScale(s, s, 1)
    halo.transform = CATransform3DMakeScale(s, s, 1)
    halo.shadowRadius = on ? 11 : 7
    CATransaction.commit()
    onHover(on)
  }

  // MARK: mouse

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    let f = sphereFrame.insetBy(dx: -3, dy: -3)
    return hypot(local.x - f.midX, local.y - f.midY) <= f.width / 2 ? self : nil
  }

  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: sphereFrame, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
  }
  override func mouseEntered(with event: NSEvent) { setHover(true) }
  override func mouseExited(with event: NSEvent) { setHover(false) }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    mouseDownAt = NSEvent.mouseLocation
    windowOriginAtDown = window?.frame.origin
    dragged = false
  }

  override func mouseDragged(with event: NSEvent) {
    guard let start = mouseDownAt, let origin = windowOriginAtDown, let w = window else { return }
    let now = NSEvent.mouseLocation
    if !dragged, hypot(now.x - start.x, now.y - start.y) < 4 { return }
    dragged = true
    w.setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
  }

  override func mouseUp(with event: NSEvent) {
    defer { mouseDownAt = nil }
    guard mouseDownAt != nil else { return }
    if dragged { onDragEnded(); return }
    if event.modifierFlags.contains(.option) { onOptionClick(); return }
    let control = event.modifierFlags.contains(.control)
    if event.clickCount >= 2 { onDoubleClick(control) } else { onClick(control) }
  }

  override func rightMouseDown(with event: NSEvent) { onMenu(event) }
}
