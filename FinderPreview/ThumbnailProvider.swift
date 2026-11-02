import QuickLookThumbnailing
import Quartz
import ImageIO

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        do {
            guard let image = try SavedPreview.image(at: request.fileURL) else { handler(nil,SavedPreview.missing); return }
            handler(QLThumbnailReply(contextSize: request.maximumSize,drawing: { context in
                let side = min(request.maximumSize.width,request.maximumSize.height)
                let rect = CGRect(x: (request.maximumSize.width-side)/2,y: (request.maximumSize.height-side)/2,width: side,height: side)
                context.interpolationQuality = .high; context.draw(image,in: rect); return true
            }),nil)
        } catch { handler(nil,error) }
    }
}
