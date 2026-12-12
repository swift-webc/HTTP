import Foundation

public enum HTTPParsingError: Error, LocalizedError, Sendable, Equatable {
    case invalidRequestLine(String)
    case invalidStatusLine(String)
    case malformedHeaders
    case invalidContentLength(String)
    case contentLengthTooLarge(value: String, maximumBytes: Int)
    case conflictingContentLength([Int])
    case ambiguousMessageFraming
    case invalidTransferEncoding(String)
    case unsupportedTransferCoding(String)
    case unexpectedContent(bytes: Int)
    case invalidChunkSize(String)
    case invalidChunkTerminator
    case incompleteChunkedBody
    case contentTooLarge(actualBytes: Int, maximumBytes: Int)
    case chunkTrailerSectionTooLarge(maximumBytes: Int)
    case tooManyChunkTrailers(maximumCount: Int)
    case headerSectionTooLarge(maximumBytes: Int)
    case headerLineTooLarge(name: String?, maximumBytes: Int)
    case tooManyHeaders(maximumCount: Int)
    case incompleteRequest
    case incompleteResponse

    public var errorDescription: String? {
        switch self {
        case .invalidRequestLine(let line):
            return "Invalid request line: \(line.debugDescription)"

        case .invalidStatusLine(let line):
            return "Invalid status line: \(line.debugDescription)"

        case .malformedHeaders:
            return "Headers are malformed"

        case .invalidContentLength(let value):
            return "Invalid Content-Length: \(value.debugDescription)"

        case .contentLengthTooLarge(let value, let maximumBytes):
            return "Content-Length exceeds configured maximum: \(value) > \(maximumBytes)"

        case .conflictingContentLength(let values):
            return "Conflicting Content-Length values: \(values)"

        case .ambiguousMessageFraming:
            return "HTTP message contains both Transfer-Encoding and Content-Length"

        case .invalidTransferEncoding(let value):
            return "Invalid Transfer-Encoding: \(value.debugDescription)"

        case .unsupportedTransferCoding(let value):
            return "Transfer coding is not implemented: \(value.debugDescription)"

        case .unexpectedContent(let bytes):
            return "HTTP message carries \(bytes) bytes beyond its framed content"

        case .invalidChunkSize(let value):
            return "Invalid HTTP chunk size: \(value.debugDescription)"

        case .invalidChunkTerminator:
            return "HTTP chunk data is not followed by CRLF"

        case .incompleteChunkedBody:
            return "Chunked HTTP body is incomplete"

        case .contentTooLarge(let actualBytes, let maximumBytes):
            return "HTTP content exceeds configured maximum: \(actualBytes) > \(maximumBytes)"

        case .chunkTrailerSectionTooLarge(let maximumBytes):
            return "HTTP chunk trailer section exceeds configured maximum: \(maximumBytes)"

        case .tooManyChunkTrailers(let maximumCount):
            return "HTTP chunk trailer count exceeds configured maximum: \(maximumCount)"

        case .headerSectionTooLarge(let maximumBytes):
            return "HTTP header section exceeds configured maximum: \(maximumBytes)"

        case .headerLineTooLarge(let name, let maximumBytes):
            return "HTTP header line exceeds configured maximum: \(name ?? "<unknown>") > \(maximumBytes)"

        case .tooManyHeaders(let maximumCount):
            return "HTTP header count exceeds configured maximum: \(maximumCount)"

        case .incompleteRequest:
            return "Request is incomplete"

        case .incompleteResponse:
            return "Response is incomplete"
        }
    }
}
