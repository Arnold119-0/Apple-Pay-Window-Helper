import Foundation
@main enum VisionFlowCheck {
    static func main() {
        let f=VisionFlow()
        for close in [PayEvent.cancel,.stop,.success] {
            let t=f.start(51,now:0)!
            precondition(f.markIssued(t) && !f.markIssued(t))
            precondition(!f.forward(.blocked,source:51))
            precondition(!f.forward(.cancel,source:9))
            precondition(f.start(51,now:0.1) == nil)
            precondition(!f.forward(close,source:51))
            precondition(f.finish(t,now:0.2) == nil && !f.valid(t,now:0.2))
            let t2=f.start(51,now:2)!
            precondition(!f.forward(.blocked,source:51) && !f.forward(.clear,source:51))
            precondition(f.finish(t2,now:2.7)?.1 == .clear)
            precondition(f.finish(t2,now:2.8) == nil && f.start(51,now:2.9) == nil)
            precondition(f.forward(close,source:51) && f.source == nil)
        }
        let t=f.start(17,now:2)!
        precondition(!f.valid(t,now:3) && f.expire(3)?.0 == 17)
        precondition(f.finish(t,now:3.1) == nil && f.expire(4) == nil)
        f.reset()
        let p=f.start(VisionFlow.preview,now:5)!
        precondition(f.markIssued(p) && f.finish(p,now:5.1) != nil && f.source == nil)
        print("Vision flow checks passed (one capture, delayed signals, cancellations and preview).")
    }
}
