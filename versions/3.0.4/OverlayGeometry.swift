import Foundation
import CoreGraphics
enum OverlayGeometry {
    static func global(pixels:CGRect,width:Int,height:Int,window:CGRect) -> CGRect? {
        guard width > 0,height > 0,!pixels.isEmpty,!window.isEmpty,
              window.minX.isFinite,window.minY.isFinite,window.width.isFinite,window.height.isFinite,
              CGRect(x:0,y:0,width:width,height:height).contains(pixels) else { return nil }
        let sx = window.width/CGFloat(width), sy = window.height/CGFloat(height)
        guard sx>0, sy>0, abs(sx/sy-1) < 0.025 else { return nil }
        return CGRect(x:window.minX + sx*pixels.minX, y:window.minY + sy*pixels.minY,
                      width:sx*pixels.width,height:sy*pixels.height)
    }
}
