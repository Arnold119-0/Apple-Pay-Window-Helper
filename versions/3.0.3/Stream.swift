import AppKit
import Foundation

final class Stream {
    private let task = Process()
    private let pipe = Pipe()
    var onEvent: ((PayEvent,Int) -> Void)?
    var onEnd: (() -> Void)?

    func start() throws {
        task.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        task.arguments = ["stream", "--style", "ndjson", "--level", "default",
                          "--predicate", PayEvent.predicate]
        task.environment = ["PATH":"/usr/bin:/bin", "NSUnbufferedIO":"YES", "LANG":"en_US.UTF-8"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let output = pipe.fileHandleForReading
        DispatchQueue.global(qos:.utility).async { [weak self] in
            defer { DispatchQueue.main.async { [weak self] in self?.onEnd?() } }
            var buffer = Data()
            var bytes = [UInt8](repeating:0,count:16384)
            while true {
                let count = bytes.withUnsafeMutableBytes { raw in
                    Darwin.read(output.fileDescriptor, raw.baseAddress, raw.count)
                }
                if count < 0 && errno == EINTR { continue }
                if count <= 0 { return }
                buffer.append(contentsOf:bytes.prefix(count))
                while let i = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<i])
                    buffer.removeSubrange(...i)
                    if let event = PayEvent.parse(line) {
                        let data = try? JSONSerialization.jsonObject(with:line) as? [String:Any]
                        let source = data?["processID"] as? Int ?? 0
                        DispatchQueue.main.async { [weak self] in self?.onEvent?(event,source) }
                    }
                }
                if buffer.count > 131072 { buffer.removeAll() }
            }
        }
    }
    func stop() {
        onEnd = nil
        onEvent = nil
        if task.isRunning { task.terminate() }
    }
    deinit { stop() }
}
