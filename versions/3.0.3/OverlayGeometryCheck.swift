import Foundation
import CoreGraphics
@main enum Check {
    static func main() {
        let f = CGRect(x:-599,y:-460,width:1138,height:1867)
        let pet = CGRect(x:620,y:600,width:115,height:180)
        for factor in [1,2] {
            let px = pet.applying(CGAffineTransform(scaleX:CGFloat(factor),y:CGFloat(factor)))
            let r = OverlayGeometry.global(pixels:px,width:1138*factor,height:1867*factor,window:f)
            precondition(r == CGRect(x:21,y:140,width:115,height:180))
        }
        precondition(OverlayGeometry.global(pixels:pet,width:1200,height:640,window:f) == nil)
        precondition(OverlayGeometry.global(pixels:pet,width:120,height:180,window:f) == nil)
        print("Overlay coordinate checks passed.")
    }
}
