import Darwin
import Foundation
import MacSCPCore
import Observation

@MainActor
@Observable
public final class SerialTerminalSession {
    public private(set) var isConnected = false
    public private(set) var connectedPortPath = ""
    public private(set) var connectedBaudRate = 115200
    public var errorMessage: String?

    private var fd: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var outputHandler: ((ArraySlice<UInt8>) -> Void)?

    public init() {}

    public func setOutputHandler(_ handler: @escaping (ArraySlice<UInt8>) -> Void) {
        self.outputHandler = handler
    }

    public func connect(portPath: String, baudRate: Int) {
        disconnect()
        errorMessage = nil

        guard SerialPortScanner.isAllowedDevicePath(portPath) else {
            errorMessage = "Device path '\(portPath)' is not an allowed /dev/cu.* serial port."
            return
        }

        let openedFD = Darwin.open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard openedFD >= 0 else {
            errorMessage = "Unable to open \(portPath): \(String(cString: strerror(errno)))"
            return
        }

        // Request exclusive access so another process cannot interleave bytes
        _ = Darwin.ioctl(openedFD, UInt(TIOCEXCL))

        var options = termios()
        guard Darwin.tcgetattr(openedFD, &options) == 0 else {
            let err = String(cString: strerror(errno))
            Darwin.close(openedFD)
            errorMessage = "tcgetattr failed: \(err)"
            return
        }

        cfmakeraw(&options)
        let speed = speed_t(baudRate)
        cfsetispeed(&options, speed)
        cfsetospeed(&options, speed)
        options.c_cflag |= tcflag_t(CLOCAL | CREAD | CS8)
        options.c_cflag &= ~tcflag_t(PARENB | CSTOPB)

        guard Darwin.tcsetattr(openedFD, TCSANOW, &options) == 0 else {
            let err = String(cString: strerror(errno))
            Darwin.close(openedFD)
            errorMessage = "tcsetattr failed: \(err)"
            return
        }

        self.fd = openedFD
        self.isConnected = true
        self.connectedPortPath = portPath
        self.connectedBaudRate = baudRate

        let source = DispatchSource.makeReadSource(fileDescriptor: openedFD, queue: .global(qos: .userInteractive))
        source.setEventHandler { [weak self] in
            var buf = [UInt8](repeating: 0, count: 4096)
            let n = Darwin.read(openedFD, &buf, buf.count)
            if n > 0 {
                let bytes = Array(buf[0..<n])
                Task { @MainActor [weak self] in
                    self?.outputHandler?(bytes[...])
                }
            } else if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) {
                Task { @MainActor [weak self] in
                    self?.disconnect()
                }
            }
        }
        source.setCancelHandler {
            Darwin.close(openedFD)
        }
        self.readSource = source
        source.resume()
    }

    public func send(_ data: ArraySlice<UInt8>) {
        guard fd >= 0, !data.isEmpty else { return }
        let copy = Array(data)
        copy.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < copy.count {
                let n = Darwin.write(fd, base.advanced(by: written), copy.count - written)
                if n <= 0 { break }
                written += n
            }
        }
    }

    public func sendBreak() {
        guard fd >= 0 else { return }
        _ = Darwin.tcsendbreak(fd, 0)
    }

    public func disconnect() {
        isConnected = false
        connectedPortPath = ""
        if let src = readSource {
            readSource = nil
            fd = -1
            src.cancel()
        } else if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }
}
