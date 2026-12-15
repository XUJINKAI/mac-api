import Foundation
import Hummingbird
import MachO

struct Assets: Decodable, Sendable {
    let web: [String: Data]
    let dylib: Data
    let loader: String

    static func bundled() throws -> Assets {
        var size: UInt = 0
        guard let image = _dyld_get_image_header(0),
            let address = getsectiondata(
                UnsafeRawPointer(image).assumingMemoryBound(to: mach_header_64.self),
                "__DATA_CONST", "__mac_api", &size)
        else {
            throw HTTPError(.internalServerError, message: "Missing embedded assets. Run ./build.sh first.")
        }
        return try JSONDecoder().decode(Self.self, from: Data(bytes: address, count: Int(size)))
    }

    func serve(_ path: String) throws -> Response {
        let key = path == "/" ? "/index.html" : path
        guard let data = web[key] else { throw HTTPError(.notFound) }
        let type =
            switch (key as NSString).pathExtension {
            case "css": "text/css"
            case "html": "text/html; charset=utf-8"
            case "js": "text/javascript"
            case "png": "image/png"
            case "svg": "image/svg+xml"
            case "webmanifest": "application/manifest+json"
            default: "application/octet-stream"
            }
        return Response(
            status: .ok, headers: [.contentType: type], body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }
}
