import Foundation
import CoreGraphics

// All rectangles use global AX coordinates (origin at the main display's
// upper left). The actual pet can be far from its clear window's origin.
func nearly(_ a: CGRect, _ b: CGRect, tolerance t: CGFloat = 2) -> Bool {
    abs(a.minX - b.minX) <= t && abs(a.minY - b.minY) <= t &&
    abs(a.width - b.width) <= t && abs(a.height - b.height) <= t
}
func sameSize(_ a: CGSize, _ b: CGSize) -> Bool {
    abs(a.width-b.width) <= 1 && abs(a.height-b.height) <= 1
}
private func valid(_ r: CGRect) -> Bool {
    !r.isNull && !r.isInfinite && r.size.width > 0 && r.size.height > 0 &&
    [r.minX,r.minY,r.maxX,r.maxY].allSatisfy { $0.isFinite && abs($0) < 1_000_000 }
}

struct PanelID: Codable, Equatable {
    let owner: Int32
    let number: UInt32
    let launched: Date
}
struct FloatBox {
    let key: PanelID
    let frame: CGRect
    var owner: Int32 { key.owner }
    var number: UInt32 { key.number }
}

// A point chosen by the user is stored relative to this one panel. Reject
// the calibration if its size changes or the original process is replaced.
struct Anchor: Codable {
    let size: CGSize
    let offset: CGPoint
    init?(point: CGPoint, panel: CGRect) {
        guard valid(panel), panel.contains(point) else { return nil }
        size = panel.size
        offset = CGPoint(x:point.x-panel.minX, y:point.y-panel.minY)
    }
    func footprint(in panel: CGRect) -> CGRect? {
        guard valid(panel), sameSize(panel.size, size) else { return nil }
        let p = CGPoint(x:panel.minX+offset.x, y:panel.minY+offset.y)
        guard panel.contains(p) else { return nil }
        // Allow for the head, feet, drag handle and small errors in pointing.
        let area = CGRect(x:p.x-52,y:p.y-52,width:104,height:104).intersection(panel)
        return area.width >= 48 && area.height >= 48 ? area : nil
    }
}

struct MovePlan: Codable {
    let key: PanelID
    let home: CGRect
    let pet: CGRect
    let screen: CGRect
    let corner: CGRect
    var landed: CGRect?
    var parked: CGRect { landed ?? corner }
    var atCorner: Bool { nearly(home,corner) }
    func petAt(_ frame: CGRect) -> CGRect {
        pet.offsetBy(dx:frame.minX-home.minX, dy:frame.minY-home.minY)
    }
    /// A small correction is allowed only for a repeatable measured
    /// offset. The reference plan and the journal always keep the real home.
    func returnTarget(_ correction:CGPoint)->CGRect? {
        guard correction.x.isFinite,correction.y.isFinite,
              abs(correction.x)<=40,abs(correction.y)<=40 else { return nil }
        if correction == .zero { return home }
        let target=home.offsetBy(dx:correction.x,dy:correction.y)
        guard screen.contains(CGPoint(x:pet.midX+correction.x,y:pet.midY+correction.y)) else { return nil }
        return target
    }
    func fits(_ frame: CGRect) -> Bool {
        valid(frame) && sameSize(frame.size, home.size) &&
        screen.insetBy(dx:2,dy:2).contains(petAt(frame))
    }
    func plausible(on screens: [CGRect]) -> Bool {
        guard let expected = Self.make(box:FloatBox(key:key,frame:home),pet:pet,screens:screens),
              nearly(expected.corner,corner,tolerance:0.5), nearly(expected.screen,screen,tolerance:0.5),
              sameSize(parked.size, home.size), valid(parked) else { return false }
        return true
    }
    // A changed Dock or menu bar can alter the usable bounds between
    // departure and return. Preserve the original coordinates if safe.
    func allowsReturn(on screens: [CGRect]) -> Bool {
        guard plausible(on:[screen]), let current=Self.make(box:FloatBox(key:key,frame:home),
              pet:pet,screens:screens) else { return false }
        return current.screen.contains(CGPoint(x:screen.midX,y:screen.midY))
    }
    static func make(box: FloatBox, pet: CGRect, screens: [CGRect]) -> MovePlan? {
        let panel = box.frame
        guard valid(panel), valid(pet), panel.width >= 75, panel.height >= 75,
              pet.width >= 14, pet.height >= 14, pet.width <= 340, pet.height <= 340,
              panel.insetBy(dx:-1,dy:-1).contains(pet) else { return nil }
        let center = CGPoint(x:pet.midX,y:pet.midY)
        let displays = screens.filter { valid($0) && $0.contains(center) }
        guard displays.count == 1, let screen = displays.first,
              screen.width >= pet.width+40, screen.height >= pet.height+40,
              screen.intersection(pet).width >= pet.width*0.65,
              screen.intersection(pet).height >= pet.height*0.65 else { return nil }
        // Translate the visible outline, not the entire transparent panel.
        // An oversized panel may have a negative origin even at the starting point.
        let x = (panel.minX + screen.minX + 20 - pet.minX).rounded()
        let y = (panel.minY + screen.minY + 20 - pet.minY).rounded()
        let corner = CGRect(origin:CGPoint(x:x,y:y),size:panel.size)
        let route = MovePlan(key:box.key,home:panel,pet:pet,screen:screen,corner:corner)
        guard route.fits(corner) else { return nil }
        return route
    }
}

enum WriteResult { case refused, submitted, uncertain }
enum Observation { case frame(CGRect), gone, unavailable }
protocol PanelControl: AnyObject {
    var dragging: Bool { get }
    func observe(_ key: PanelID) -> Observation
    // The implementation verifies identity, geometry, position and screen
    // again at write time. No other app or window is used as a fallback.
    func move(_ plan: MovePlan, from: CGRect, returning: Bool, correction: CGPoint) -> WriteResult
}

protocol RecoveryStore: AnyObject {
    func save(_ plan: MovePlan) -> Bool
    func clear()
}

// Write before moving; never write a screenshot, a payment ID, or event data.
final class Journal: RecoveryStore {
    let file: URL
    init(directory: URL = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("WindowHelper-Vision",isDirectory:true)) {
        file = directory.appendingPathComponent("pending-position.json")
    }
    func save(_ plan: MovePlan) -> Bool {
        do {
            let data = try JSONEncoder().encode(plan)
            let fm = FileManager.default
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,
                                   attributes:[.posixPermissions:0o700])
            try data.write(to:file,options:.atomic)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
            return true
        } catch { return false }
    }
    func load() -> MovePlan? {
        guard let data=try? Data(contentsOf:file), data.count < 8192 else { return nil }
        return try? JSONDecoder().decode(MovePlan.self,from:data)
    }
    func clear() { try? FileManager.default.removeItem(at:file) }
}
