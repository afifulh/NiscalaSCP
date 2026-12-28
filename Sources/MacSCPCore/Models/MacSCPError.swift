import Foundation

public enum MacSCPError: LocalizedError, Sendable {
    case notConnected
    case connectionFailed(String)
    case authenticationFailed(String)
    case operationFailed(operation: String, message: String)
    case unsupportedOperation(String)
    case invalidConfiguration(String)
    case cancelled
    case ioError(String)
    case httpError(statusCode: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Not connected to any remote server."
        case .connectionFailed(let msg):
            return "Connection failed: \(msg)"
        case .authenticationFailed(let msg):
            return "Authentication failed: \(msg)"
        case .operationFailed(let op, let msg):
            return "\(op) failed: \(msg)"
        case .unsupportedOperation(let msg):
            return "Unsupported operation: \(msg)"
        case .invalidConfiguration(let msg):
            return "Invalid configuration: \(msg)"
        case .cancelled:
            return "Operation was cancelled."
        case .ioError(let msg):
            return "I/O error: \(msg)"
        case .httpError(let status, let msg):
            return "HTTP \(status): \(msg)"
        }
    }
}
