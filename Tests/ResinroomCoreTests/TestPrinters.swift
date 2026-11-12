import Foundation
import ResinroomCore

// The two shipped printers by name, so tests read like before the move to printer definitions.
extension PrinterDefinition {
    static var photonP1: PrinterDefinition { named("Anycubic Photon P1")! }
    static var saturn4Ultra16K: PrinterDefinition { named("Elegoo Saturn 4 Ultra 16K")! }
}
extension PrinterProfile {
    static var photonP1: PrinterProfile { try! of(.photonP1) }
    static var saturn4Ultra16K: PrinterProfile { try! of(.saturn4Ultra16K) }
    /// A Workshop P1 export as the template.
    init(template: PP1File) throws { try self.init(template: template, definition: .photonP1) }
    func materials(version _: String) throws -> [MaterialProfile] { try materials() }
}
extension MaterialProfile {
    static let photonP1 = "Anycubic Photon P1", saturn4Ultra16K = "Elegoo Saturn 4 Ultra 16K"
}
enum ElegooResins {
    static var saturn4Ultra16K: [MaterialProfile] { try! PrinterProfile.saturn4Ultra16K.materials() }
}
extension WorkshopProfiles {
    /// A P1 library.
    static func read(_ data: Data, version: String) throws -> [MaterialProfile] {
        try read(data, version: version, printer: MaterialProfile.photonP1, suffix: "pp1")
    }
}
