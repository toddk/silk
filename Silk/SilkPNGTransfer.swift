import CoreTransferable
import Foundation
import UniformTypeIdentifiers

nonisolated struct SilkPNGTransfer: Equatable, Sendable, Transferable {
    let pngData: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { transfer in
            transfer.pngData
        }
    }
}
