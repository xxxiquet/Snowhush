// Adapted from niazlv/sugrob v1.9, People.swift (MIT). See Resources/ThirdParty/Sugrob-LICENSE.txt.
import AppKit

enum PlayPose: Hashable {
    case dance(Int), sled, brick, held(Int), scramble(Int), run(Int), scoop, pack(Int), windup, thrown, flinch, climb, cheer, stand, wave(Int), down, getUp
}

private struct Look {
    let hatKind: Int
    let girl: Bool
    let kid = false
}

private struct Canvas {
    static let w = 36, h = 34, ox = 18, oy = 26
    var px = [UInt8](repeating: 0, count: Canvas.w * Canvas.h)
    mutating func set(_ x: Int, _ y: Int, _ c: UInt8) {
        let cx = x + Canvas.ox, cy = y + Canvas.oy
        if cx >= 0 && cx < Canvas.w && cy >= 0 && cy < Canvas.h { px[cy * Canvas.w + cx] = c }
    }
    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: UInt8) {
        if w <= 0 || h <= 0 { return }
        for yy in y..<(y + h) { for xx in x..<(x + w) { set(xx, yy, c) } }
    }
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: UInt8) {
        let n = max(abs(x1 - x0), abs(y1 - y0))
        if n == 0 { set(x0, y0, c); return }
        for k in 0...n {
            let f = Float(k) / Float(n)
            set(x0 + Int((Float(x1 - x0) * f).rounded()), y0 + Int((Float(y1 - y0) * f).rounded()), c)
        }
    }
}

private struct Pose {
    var bob = 0
    var crouch = 0
    var lean: Float = 0
    var footA = 0, footB = 0
    var liftA = 0, liftB = 0
    var handA = (0, 4)
    var handB = (0, 4)
    var back = false
    var sit = false
    var mouth = false
    var eyesShut = false
    var lump = 0
    var lumpX = 0, lumpY = 0
}

private let cSkin: UInt8 = 1, cEye: UInt8 = 2, cHat: UInt8 = 3, cHat2: UInt8 = 4, cPom: UInt8 = 5
private let cJacket: UInt8 = 6, cJacketD: UInt8 = 7, cSleeve: UInt8 = 8, cScarf: UInt8 = 9, cMitten: UInt8 = 10
private let cPants: UInt8 = 11, cBoots: UInt8 = 12, cSnow: UInt8 = 13, cSnowD: UInt8 = 14, cMouth: UInt8 = 15
private let cHair: UInt8 = 16


final class DockSprites {
    private var images = Array(repeating: [PlayPose: NSImage](), count: 5)
    private let colors: [[NSColor]] = [
        [0,0xffd5a5,0x211c32,0xffb835,0xc96a21,0xfffce4,0xe7414b,0x941b3c,0xbd2843,
         0x80e4db,0x14536a,0x304569,0x16213a,0xffffff,0x9bc7ea,0x803330,0x623029],
        [0,0xedb487,0x211c32,0xf05169,0xb32e4a,0xffffff,0x1bb8b0,0x14536a,0x208392,
         0xffcd48,0xef773d,0x423958,0x181b32,0xffffff,0x9bc7ea,0x803330,0x432236],
        [0,0xffc493,0x211c32,0x7896ff,0x4251b6,0xffe6bc,0xffa51b,0xb44624,0xf06e20,
         0xa69bff,0x573f94,0x434582,0x161b38,0xffffff,0x9bc7ea,0x803330,0x402035],
        [0,0xcc9468,0x232033,0x9c6fd1,0x6439a0,0xffe6f4,0x55a66c,0x246e52,0x367b61,
         0xffb889,0xb96558,0x444061,0x1e1d32,0xffffff,0x9bc7ea,0x763033,0x282030],
        [0,0xf4bf8d,0x211c32,0x42c7e4,0x2479a7,0xf0faff,0xe46caa,0x93376e,0xb65189,
         0xb9ed9e,0x50876d,0x363b62,0x1d2541,0xffffff,0x9bc7ea,0x8c423e,0x8e5736]
    ].map { palette in palette.map { rgb in
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    } }

    func image(_ id: Int, _ frame: PlayPose) -> NSImage {
        if let image = images[id][frame] { return image }
        var c = Canvas()
        draw(&c, pose(frame), Look(hatKind: [0, 3, 1, 2, 0][id], girl: id == 1 || id == 3), snowHat: false)
        let palette = colors[id]
        let pixels = c.px
        let image = NSImage(size: NSSize(width: Canvas.w * 2, height: Canvas.h * 2), flipped: false) { _ in
            for (i, color) in pixels.enumerated() where color != 0 {
                palette[Int(color)].setFill()
                NSRect(x: (i % Canvas.w) * 2, y: (Canvas.h - 1 - i / Canvas.w) * 2, width: 2, height: 2).fill()
            }
            return true
        }
        images[id][frame] = image
        return image
    }

    private func pose(_ frame: PlayPose) -> Pose {
        var po = Pose()
        var f = 0
        func legs(_ amp: Int) {
            switch f {
            case 0: po.footA = amp; po.footB = -amp
            case 1: po.liftB = 1; po.bob = -1
            case 2: po.footA = -amp; po.footB = amp
            default: po.liftA = 1; po.bob = -1
            }
        }
        func swing(_ amp: Int) {
            let k = f == 0 ? 1 : (f == 2 ? -1 : 0)
            po.handA = (k * amp, 4 - abs(k))
            po.handB = (-k * amp, 4 - abs(k))
        }
        switch frame {
        case .stand: break
        case .dance(let step):
            f = step & 3
            legs(2)
            po.handA = (-5, -2 + f)
            po.handB = (5, 1 - f)
            po.lean = f < 2 ? 1 : -1
            po.mouth = true
        case .sled:
            po.crouch = 4
            po.lean = -1
            po.footA = 5; po.footB = 4
            po.handA = (5, 0); po.handB = (5, 2)
        case .brick:
            po.handA = (5, 0); po.handB = (3, 2)
            po.lump = 3; po.lumpX = 5; po.lumpY = 3
        case .wave(let beat):
            po.handB = (1 + beat * 2, -5 + beat)
            po.mouth = true
        case .down:
            po.handA = (-1, 3)
            po.handB = (2, 3)
            po.eyesShut = true
        case .getUp:
            po.crouch = 2
            po.lean = 1
        case .climb:
            po.handA = (0, -3)
            po.handB = (1, -2)
            po.footA = 2
            po.liftA = 2
        case .scramble(let beat):
            po.handA = (2, -6 + 5 * beat)
            po.handB = (3, -1 - 5 * beat)
            po.footA = 2
            po.footB = 1
            po.liftA = 3 * beat
            po.liftB = 3 - 3 * beat
            po.lean = 1
        case .held(let beat):
            po.handA = (-3, -7)
            po.handB = (3, -7)
            po.footA = beat == 0 ? -3 : -1
            po.footB = beat == 0 ? 1 : 3
            po.liftA = beat * 2
            po.liftB = 2 - beat * 2
            po.mouth = true
        case .cheer:
            po.handA = (-1, -4)
            po.handB = (1, -4)
            po.mouth = true
        case .run(let phase):
            f = phase & 3
            legs(3); swing(2); po.lean = 1
        case .scoop:
            po.crouch = 2; po.lean = 2
            po.footA = 1; po.footB = 1
            po.handA = (6, 4); po.handB = (2, 5)
        case .pack(let beat):
            po.handA = (6, 2); po.handB = (1, 2 - beat)
            po.lump = 2; po.lumpX = 3; po.lumpY = 1
        case .windup:
            po.lean = -1
            po.handA = (5, 1); po.handB = (-2, -4)
            po.lump = 2; po.lumpX = 0; po.lumpY = -6
        case .thrown:
            po.lean = 2
            po.handA = (2, 4); po.handB = (3, 0)
            po.footB = 2; po.footA = -1
        case .flinch:
            po.lean = -2
            po.handA = (4, 0); po.handB = (-1, 1)
            po.eyesShut = true
        }
        return po
    }

    private func draw(_ c: inout Canvas, _ po: Pose, _ look: Look, snowHat: Bool) {
        let legLen = look.kid ? 3 : 4, rows = look.kid ? 4 : 5
        let hip = (po.sit ? 0 : -legLen + po.crouch) + po.bob
        func leg(_ hx: Int, _ foot: Int, _ lift: Int, toe: Int) {
            if po.sit {
                c.rect(hx + foot, hip, 2, 3, cPants)
                c.rect(hx + foot, hip + 3, 2, 1, cBoots)
                return
            }
            let boot = -1 - lift
            let n = boot - hip
            if n > 0 {
                for k in 0..<n {
                    c.rect(hx + Int((Float(foot) * Float(k + 1) / Float(n + 1)).rounded()), hip + k, 2, 1, cPants)
                }
            }
            c.rect(hx + foot, boot, 2 + toe, 1, cBoots)
        }
        leg(-2, po.footA, po.liftA, toe: 0)
        leg(0, po.footB, po.liftB, toe: po.back ? 0 : 1)

        let top = hip - rows
        let lx = Int(po.lean.rounded())
        func arm(_ sx: Int, _ hand: (Int, Int)) {
            let ex = sx + hand.0, ey = top + hand.1
            c.line(sx, top, ex, ey, cSleeve)
            c.set(ex, ey, cMitten)
        }
        arm(-4 + lx, po.handA)

        for k in 0..<rows {
            let y = hip - 1 - k
            let sx = Int((po.lean * Float(k) / Float(rows - 1)).rounded())
            c.rect(-3 + sx, y, 6, 1, k == 0 ? cJacketD : cJacket)
            c.set(2 + sx, y, cJacketD)
        }
        if look.girl && !po.sit {
            c.rect(-3, hip - 1, 6, 1, cJacket)
            c.rect(-3, hip, 6, 1, cJacketD)
        }
        c.rect(-3 + lx, top - 1, 6, 1, cScarf)
        if po.back { c.rect(lx, top, 1, 2, cScarf) } else { c.rect(-4 + lx, top - 1, 1, 2, cScarf) }

        let hx = Int((po.lean * 1.25).rounded())
        c.rect(-3 + hx, top - 5, 6, 4, cSkin)
        if po.back {
            c.rect(-3 + hx, top - 5, 6, 3, look.hatKind == 2 ? cJacket : cHat)
            if look.girl { c.rect(-3 + hx, top - 3, 6, 2, cHair); c.rect(-1 + hx, top - 1, 2, 3, cHair) }
        } else {
            c.set(-1 + hx, top - 3, po.eyesShut ? cHair : cEye)
            c.set(1 + hx, top - 3, po.eyesShut ? cHair : cEye)
            if po.mouth { c.set(hx, top - 2, cMouth) }
            if look.girl {
                c.rect(-4 + hx, top - 4, 1, 4, cHair)
                c.rect(3 + hx, top - 4, 1, 4, cHair)
            }
        }
        switch look.hatKind {
        case 1:
            c.rect(-3 + hx, top - 7, 6, 2, cHat)
            c.rect(-3 + hx, top - 5, 6, 1, cHat2)
            c.rect(-4 + hx, top - 5, 1, 3, cHat)
            c.rect(3 + hx, top - 5, 1, 3, cHat)
        case 2:
            c.rect(-3 + hx, top - 7, 6, 2, cJacket)
            c.rect(-4 + hx, top - 6, 1, 5, cJacket)
            c.rect(3 + hx, top - 6, 1, 5, cJacketD)
            c.rect(-3 + hx, top - 5, 6, 1, cJacketD)
            c.set(-3 + hx, top - 7, 0); c.set(2 + hx, top - 7, 0)
        case 3:
            c.rect(-3 + hx, top - 7, 6, 2, cHat)
            c.rect(-3 + hx, top - 6, 6, 1, cScarf)
            c.rect(-3 + hx, top - 5, 6, 1, cHat2)
            c.set(-3 + hx, top - 7, 0); c.set(2 + hx, top - 7, 0)
        default:
            c.rect(-3 + hx, top - 7, 6, 2, cHat)
            c.rect(-3 + hx, top - 5, 6, 1, cHat2)
            c.set(-3 + hx, top - 7, 0); c.set(2 + hx, top - 7, 0)
            c.rect(-1 + hx, top - 8, 2, 1, cPom)
        }
        if snowHat { c.rect(-2 + hx, top - 8, 4, 1, cSnow) }

        arm(3 + lx, po.handB)
        if po.lump > 0 {
            let w = po.lump, h = max(2, po.lump - 1)
            c.rect(po.lumpX + lx, top + po.lumpY, w, h, cSnow)
            c.rect(po.lumpX + lx, top + po.lumpY + h - 1, w, 1, cSnowD)
        }
    }
}
