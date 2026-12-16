import Darwin
import Foundation

/// App 内 Unix Domain Socket 服务：接收 `meofind ai` 请求。
final class MeoFindAISocketServer: @unchecked Sendable {
    static let shared = MeoFindAISocketServer()

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var isRunning = false

    private init() {}

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !isRunning else { return }
        AISupportPaths.ensureSupportDirectory()
        let path = AISupportPaths.socketPath
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8CString)
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            return
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { dest in
            pathBytes.withUnsafeBytes { src in
                dest.copyMemory(from: src)
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0, listen(fd, 8) == 0 else {
            close(fd)
            return
        }

        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            self?.acceptConnection()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        acceptSource = source
        isRunning = true
    }

    func stop() {
        lock.lock()
        acceptSource?.cancel()
        acceptSource = nil
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        isRunning = false
        lock.unlock()
        unlink(AISupportPaths.socketPath)
    }

    private func acceptConnection() {
        lock.lock()
        let serverFD = listenFD
        lock.unlock()
        guard serverFD >= 0 else { return }

        var addr = sockaddr_un()
        var len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let client = withUnsafeMutablePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                accept(serverFD, sockPtr, &len)
            }
        }
        guard client >= 0 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            Self.serve(clientFD: client)
        }
    }

    private static func serve(clientFD: Int32) {
        defer { close(clientFD) }
        guard let lineData = readLine(from: clientFD),
              let envelope = try? AISocketJSON.decodeLine(lineData, as: AISocketEnvelope.self),
              envelope.type == .request,
              let request = envelope.request
        else {
            writeEnvelope(AISocketEnvelope.error(id: "unknown", message: "invalid request"), to: clientFD)
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        Task { @MainActor in
            let result = await AICLIRequestHandler.handle(request) { delta in
                writeEnvelope(.delta(id: request.id, text: delta), to: clientFD)
            }
            writeEnvelope(result, to: clientFD)
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 600)
    }

    private static func readLine(from fd: Int32) -> Data? {
        var buffer = Data()
        var byte: UInt8 = 0
        while true {
            let n = read(fd, &byte, 1)
            if n <= 0 { break }
            if byte == 0x0A { break }
            buffer.append(byte)
            if buffer.count > 8 * 1024 * 1024 { return nil }
        }
        return buffer.isEmpty ? nil : buffer
    }

    private static func writeEnvelope(_ envelope: AISocketEnvelope, to fd: Int32) {
        guard let data = try? AISocketJSON.encodeLine(envelope) else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < data.count {
                let n = write(fd, base.advanced(by: written), data.count - written)
                if n <= 0 { break }
                written += n
            }
        }
    }
}
