import Foundation
import Quartz
import UniformTypeIdentifiers

/// Space-bar Quick Look reuses the embedded image; no second render or model decode.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest,completionHandler handler: @escaping (QLPreviewReply?, Error?) -> Void) {
        let reply = QLPreviewReply(dataOfContentType: .png,contentSize: CGSize(width: 256,height: 256)) { _ in
            guard let data = try ProjectThumbnail.read(from: request.fileURL),
                  SavedPreview.image(data: data) != nil else { throw SavedPreview.missing }
            return data
        }
        handler(reply,nil)
    }
}
