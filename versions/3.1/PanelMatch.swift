import Foundation
import CoreGraphics

// The user-selected offset survives a relaunch. A live AX handle and a
// pending recovery, in contrast, are always tied to one exact PanelID.
struct PinRecord {
    let id: PanelID
    let anchor: Anchor?
    let layer: Int?
    let subrole: String?
    let automatic: Bool

    init(id: PanelID, anchor: Anchor, layer: Int, subrole: String?, automatic: Bool) {
        self.id=id
        self.anchor=anchor
        self.layer=layer
        self.subrole=subrole
        self.automatic=automatic
    }

    init?(saved: [String:Any]) {
        guard let owner=saved["owner"] as? Int, let pid=Int32(exactly:owner), pid>0,
              let number=saved["id"] as? Int, let n=UInt32(exactly:number), n>0,
              let launched=saved["launch"] as? Date else { return nil }
        id=PanelID(owner:pid,number:n,launched:launched)
        if let obj=saved["cornerAnchor"] {
            guard let data=obj as? Data, data.count<=4096,
                  let a=try? JSONDecoder().decode(Anchor.self,from:data),
                  a.footprint(in:CGRect(origin:.zero,size:a.size)) != nil else { return nil }
            anchor=a
        } else { anchor=nil } // Old image-only pins may not be reassigned.
        layer=saved["layer"] as? Int
        subrole=saved["subrole"] as? String
        automatic=(saved["automatic"] as? Bool) ?? false
        if let level=layer, level<=0 { return nil }
        if automatic && (layer==nil || anchor==nil) { return nil }
    }

    // 3.0.4 did not record a layer. Learn it ONLY from that exact live
    // process, launch date and window, even while AX permission is pending.
    func upgrading(from w:WindowRow) -> PinRecord? {
        guard !automatic, layer==nil, let a=anchor, w.key==id, w.elevated,
              w.layer>0, a.footprint(in:w.frame) != nil else { return nil }
        return PinRecord(id:id,anchor:a,layer:w.layer,subrole:subrole,automatic:false)
    }

    func dictionary() -> [String:Any]? {
        guard let anchor, let data=try? JSONEncoder().encode(anchor), let layer else { return nil }
        var saved:[String:Any]=["owner":Int(id.owner), "id":Int(id.number), "launch":id.launched,
                                "cornerAnchor":data, "layer":layer, "automatic":automatic]
        if let role=subrole { saved["subrole"]=role }
        return saved
    }
}

// Only visible, positive-alpha windows of the expected bundle are supplied.
// Bounds are always in macOS points. No titles, text or screenshots are used.
struct WindowRow: Equatable {
    let key: PanelID
    let frame: CGRect
    let layer: Int
    let elevated: Bool
}

enum MatchStatus: Equatable {
    case uncalibrated, legacy, waiting, hidden, ambiguous, incompatible, stabilizing
    case needsAccess, checking, notMovable, manual, verified, reconnected
    var label: String {
        switch self {
        case .uncalibrated: return "首次使用请定位 Dot"
        case .legacy: return "旧窗口已关闭 · 需校准一次"
        case .waiting: return "等待 Dot 出现 · 自动重试"
        case .hidden: return "原窗口暂不可见 · 等待显示"
        case .ambiguous: return "多个相似窗口 · 暂不移动"
        case .incompatible: return "窗口特征不匹配 · 自动重试"
        case .stabilizing: return "已找到候选 · 等待窗口稳定"
        case .needsAccess: return "已找到唯一候选 · 待辅助功能核验"
        case .checking: return "正在核对 Dot 悬浮窗"
        case .notMovable: return "暂时无法确认窗口 · 自动重试"
        case .manual: return "已手动定位 · 无需录屏"
        case .verified: return "已核对原窗口 · 重启后自动识别"
        case .reconnected: return "已自动找回 Dot · 无需录屏"
        }
    }
}

enum MatchResult {
    case wait(MatchStatus)
    case unique(WindowRow)

    // A hidden original is not a lost original. A drag, a different Space,
    // or two overlapping instances at relaunch must not transfer ownership.
    static func find(_ record: PinRecord, in rows: [WindowRow],
                     screens: [CGRect], original: Observation) -> Self {
        guard let anchor=record.anchor else { return .wait(.uncalibrated) }
        if case .unavailable=original { return .wait(.hidden) }
        if case .gone=original, record.layer==nil { return .wait(.legacy) }
        let floating=rows.filter { $0.elevated && $0.layer>0 }
        let candidates=floating.filter {
            if case .frame=original, !record.automatic, $0.key != record.id { return false }
            return sameSize($0.frame.size,anchor.size)
        }
        guard !candidates.isEmpty else { return .wait(floating.isEmpty ? .waiting : .incompatible) }
        guard candidates.count == 1, let w=candidates.first else { return .wait(.ambiguous) }
        if case .frame(let old)=original {
            guard w.key==record.id, nearly(w.frame,old,tolerance:1) else { return .wait(.hidden) }
        }
        guard record.layer==nil || w.layer==record.layer,
              let pet=anchor.footprint(in:w.frame),
              MovePlan.make(box:FloatBox(key:w.key,frame:w.frame),pet:pet,screens:screens) != nil
        else { return .wait(.incompatible) }
        return .unique(w)
    }
}

// Main-thread state machine. Two independent samples, then one read-only AX
// lookup off the main thread, then a final observation before committing.
struct PanelSearch {
    struct Ticket {
        let serial: UInt64
        let row: WindowRow
        let previous: PanelID
    }
    private(set) var status: MatchStatus = .uncalibrated
    private var sample: WindowRow?
    private var firstSeen=0.0
    private var serial: UInt64=0
    private var retryAt=0.0
    private var failures=0

    mutating func reset(_ state: MatchStatus) {
        serial &+= 1
        sample=nil
        failures=0
        retryAt=0
        status=state
    }
    mutating func consider(_ result: MatchResult, record: PinRecord,
                           trusted: Bool, now: Double) -> Ticket? {
        switch result {
        case .wait(let why): reset(why); return nil
        case .unique(let w):
            guard trusted else { reset(.needsAccess); return nil }
            guard let s=sample, w.key==s.key, w.layer==s.layer,
                  nearly(w.frame,s.frame,tolerance:1) else {
                reset(.stabilizing)
                sample=w
                firstSeen=now
                return nil
            }
            guard status != .checking, now-firstSeen>=0.35, now>=retryAt else { return nil }
            status = .checking
            serial &+= 1
            return Ticket(serial:serial,row:w,previous:record.id)
        }
    }
    func current(_ ticket: Ticket) -> Bool {
        status == .checking && serial==ticket.serial
    }
    mutating func finish(_ ticket:Ticket, record:PinRecord, latest:MatchResult,
                         movable:Bool, subrole:String?, now:Double) -> PinRecord? {
        guard current(ticket) else { return nil }
        guard record.id==ticket.previous, let anchor=record.anchor else { reset(.waiting); return nil }
        guard case .unique(let final)=latest else {
            if case .wait(let why)=latest { reset(why) }
            return nil
        }
        guard final.key==ticket.row.key, final.layer==ticket.row.layer,
              nearly(final.frame,ticket.row.frame,tolerance:1) else {
            reset(.stabilizing)
            return nil
        }
        guard record.id==final.key || record.layer==final.layer else {
            reset(.legacy)
            return nil
        }
        guard movable, record.subrole==nil || subrole==record.subrole else {
            failures=min(4,failures+1)
            retryAt=now+Double(1 << failures)
            status = .notMovable
            return nil
        }
        let rebound=record.automatic || record.id != final.key
        reset(rebound ? .reconnected : .verified)
        return PinRecord(id:final.key,anchor:anchor,layer:final.layer,subrole:subrole,automatic:rebound)
    }
}
