import QuickLookThumbnailing
import Quartz
import ImageIO

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        do {
            guard let image = try SavedPreview.image(at: request.fileURL) else { handler(nil,SavedPreview.missing); return }
            let side = min(request.maximumSize.width,request.maximumSize.height)
            let size = CGSize(width: side,height: side)
            handler(QLThumbnailReply(contextSize: size,drawing: { context in
                // QuickLook's CGContext backing store is sized in pixels (contextSize * scale) without always scaling
                // the CTM, so use the clip bounds in user space to fill the entire icon at both 1x and Retina scales.
                let clip = context.boundingBoxOfClipPath
                let rect = (clip.isEmpty || clip.isInfinite)
                    ? CGRect(origin: .zero,size: CGSize(width: side * request.scale,height: side * request.scale))
                    : clip
                context.interpolationQuality = .high
                context.draw(image,in: rect)
                return true
            }),nil)
        } catch { handler(nil,error) }
    }
}
