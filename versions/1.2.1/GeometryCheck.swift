import Foundation
@main struct GeometryCheck {
    static func main() {
        for state: Bool? in [true, false, nil] {
            precondition(!PetWindow.canMinimize(writable:false, minimized:state))
            precondition(PetWindow.canMinimize(writable:true, minimized:state) == (state == false))
        }
        print("PASS: unsupported, unknown and pre-hidden windows are left untouched")
        let rect = CGRect(x:-1400,y:65,width:720,height:895)
        precondition(FloatingFrame.close(rect,rect))
        precondition(FloatingFrame.close(rect,rect.offsetBy(dx:2,dy:-1)))
        precondition(!FloatingFrame.close(rect,rect.offsetBy(dx:7,dy:0)))
        precondition(!FloatingFrame.close(rect,CGRect(x:-1400,y:65,width:720,height:960)))
        let matches = [rect,rect].filter { FloatingFrame.close(rect,$0) }
        precondition(matches.count != 1)
        print("PASS: synthetic bounds, high DPI tolerance, mismatched position, other size, duplicate frames")
    }
}
