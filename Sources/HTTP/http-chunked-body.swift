import Foundation

public enum HTTPChunkedBody {
    public struct Output: Sendable, Equatable {
        public let body: Data
        public let trailers: HTTPHeaders
        public let remainder: Data

        public init(
            body: Data,
            trailers: HTTPHeaders,
            remainder: Data
        ) {
            self.body = body
            self.trailers = trailers
            self.remainder = remainder
        }
    }

    public enum Progress: Sendable, Equatable {
        case incomplete
        case complete(Output)
    }

    /// One incremental result produced while decoding chunked transfer framing.
    ///
    /// Body events contain decoded entity-body bytes with chunk framing removed.
    /// Complete carries only terminal metadata; `finish()` still returns the
    /// complete buffered Output for compatibility with existing consumers.
    public enum StreamEvent: Sendable, Equatable {
        case body(Data)
        case complete(
            trailers: HTTPHeaders,
            remainder: Data
        )
    }

    public struct Decoder: Sendable {
        private enum State: Sendable {
            case size
            case data(Int)
            case trailers
            case complete(Output)
        }

        private var state: State = .size

        /// Received wire bytes; those before `consumed` are decoded already. The
        /// prefix is removed once per `receive` call, not once per line and chunk, so
        /// many small chunks in one segment cost one compaction instead of a memmove
        /// of the rest of the buffer each.
        private var buffer = Data()
        private var consumed = 0
        private var decoded = Data()
        private var trailers = HTTPHeaders()
        private var trailerBytes = 0

        public let maximumDecodedBytes: Int
        public let trailerPolicy: HTTPHeaderPolicy

        public init(
            maximumDecodedBytes: Int = HTTPContentPolicy.default.maximumBytes,
            trailerPolicy: HTTPHeaderPolicy = HTTPHeaderPolicy.response.default
        ) {
            self.maximumDecodedBytes = max(
                0,
                maximumDecodedBytes
            )
            self.trailerPolicy = trailerPolicy
        }

        public mutating func receive(
            _ data: Data
        ) throws -> Progress {
            if case .complete(let output) = state {
                return .complete(
                    output
                )
            }

            if !data.isEmpty {
                buffer.append(
                    data
                )
            }

            return try process()
        }

        /// Decode newly received wire bytes and return body/terminal events.
        ///
        /// Use either this method or `receive(_:)` consistently for one decoder.
        /// The decoder continues retaining the full decoded body so `finish()`
        /// and the existing buffered API preserve their current behavior.
        public mutating func receiveStreaming(
            _ data: Data
        ) throws -> [StreamEvent] {
            if case .complete(_) = state {
                return []
            }

            if !data.isEmpty {
                buffer.append(
                    data
                )
            }

            var events: [StreamEvent] = []

            _ = try process(
                onEvent: { event in
                    events.append(
                        event
                    )
                }
            )

            return events
        }

        /// Bytes the decoder holds: undecoded wire bytes plus the decoded body so far.
        /// A server accounts these against its memory budget while a body arrives.
        public var retainedByteCount: Int {
            buffer.count - consumed + decoded.count
        }

        public func finish() throws -> Output {
            guard case .complete(let output) = state else {
                throw HTTPParsingError.incompleteChunkedBody
            }

            return output
        }

        private mutating func process(
            onEvent: ((StreamEvent) -> Void)? = nil
        ) throws -> Progress {
            defer {
                compact()
            }

            while true {
                switch state {
                case .size:
                    guard let line = try readLine(
                        maximumBytes: trailerPolicy.maximumHeaderLineBytes
                    ) else {
                        return .incomplete
                    }

                    let size = try parseChunkSize(
                        line
                    )

                    if size == 0 {
                        state = .trailers
                    } else {
                        guard size <= Int.max - decoded.count else {
                            throw HTTPParsingError.contentTooLarge(
                                actualBytes: Int.max,
                                maximumBytes: maximumDecodedBytes
                            )
                        }

                        let prospectiveCount =
                            decoded.count + size

                        guard prospectiveCount <= maximumDecodedBytes else {
                            throw HTTPParsingError.contentTooLarge(
                                actualBytes: prospectiveCount,
                                maximumBytes: maximumDecodedBytes
                            )
                        }

                        state = .data(
                            size
                        )
                    }

                case .data(let size):
                    guard size <= Int.max - 2 else {
                        throw HTTPParsingError.invalidChunkSize(
                            String(
                                size
                            )
                        )
                    }

                    let needed =
                        size + 2

                    guard buffer.count - consumed >= needed else {
                        return .incomplete
                    }

                    let dataStart =
                        buffer.startIndex + consumed

                    let dataEnd =
                        dataStart + size

                    let terminatorEnd =
                        dataEnd + 2

                    guard buffer[dataEnd] == 0x0D,
                          buffer[dataEnd + 1] == 0x0A
                    else {
                        throw HTTPParsingError.invalidChunkTerminator
                    }

                    let chunk = buffer.subdata(
                        in: dataStart..<dataEnd
                    )

                    decoded.append(
                        chunk
                    )

                    onEvent?(
                        .body(
                            chunk
                        )
                    )

                    consumed =
                        terminatorEnd - buffer.startIndex

                    state = .size

                case .trailers:
                    guard let line = try readLine(
                        maximumBytes: trailerPolicy.maximumHeaderLineBytes
                    ) else {
                        return .incomplete
                    }

                    let lineWireBytes =
                        line.count + 2

                    guard lineWireBytes <= Int.max - trailerBytes else {
                        throw HTTPParsingError.chunkTrailerSectionTooLarge(
                            maximumBytes: trailerPolicy.maximumHeaderBytes
                        )
                    }

                    trailerBytes +=
                        lineWireBytes

                    guard trailerBytes <= trailerPolicy.maximumHeaderBytes else {
                        throw HTTPParsingError.chunkTrailerSectionTooLarge(
                            maximumBytes: trailerPolicy.maximumHeaderBytes
                        )
                    }

                    if line.isEmpty {
                        let remainder = Data(
                            buffer[(buffer.startIndex + consumed)...]
                        )

                        let output = Output(
                            body: decoded,
                            trailers: trailers,
                            remainder: remainder
                        )

                        onEvent?(
                            .complete(
                                trailers: trailers,
                                remainder: remainder
                            )
                        )

                        state = .complete(
                            output
                        )

                        return .complete(
                            output
                        )
                    }

                    guard trailers.count < trailerPolicy.maximumHeaderCount else {
                        throw HTTPParsingError.tooManyChunkTrailers(
                            maximumCount: trailerPolicy.maximumHeaderCount
                        )
                    }

                    guard let lineText = String(
                        data: line,
                        encoding: .utf8
                    ),
                    let field = HTTPGrammar.HeaderField.parse(
                        lineText
                    )
                    else {
                        throw HTTPParsingError.malformedHeaders
                    }

                    let name = field.name.trimmingCharacters(
                        in: .whitespaces
                    )

                    let value = field.value.trimmingCharacters(
                        in: .whitespaces
                    )

                    do {
                        try HTTPWireValidation.validateHeader(
                            name: name,
                            value: value
                        )
                    } catch {
                        throw HTTPParsingError.malformedHeaders
                    }

                    trailers.append(
                        name,
                        value
                    )

                case .complete(let output):
                    return .complete(
                        output
                    )
                }
            }
        }

        private mutating func readLine(
            maximumBytes: Int
        ) throws -> Data? {
            let marker = Data(
                HTTPConstants.crlf.utf8
            )

            let start =
                buffer.startIndex + consumed

            guard let range = buffer.range(
                of: marker,
                in: start..<buffer.endIndex
            ) else {
                guard buffer.count - consumed <= maximumBytes else {
                    throw HTTPParsingError.headerLineTooLarge(
                        name: nil,
                        maximumBytes: maximumBytes
                    )
                }

                return nil
            }

            let line = buffer.subdata(
                in: start..<range.lowerBound
            )

            guard line.count <= maximumBytes else {
                throw HTTPParsingError.headerLineTooLarge(
                    name: nil,
                    maximumBytes: maximumBytes
                )
            }

            consumed =
                range.upperBound - buffer.startIndex

            return line
        }

        /// Drops the decoded prefix: one move of the undecoded rest per call.
        private mutating func compact() {
            guard consumed > 0 else {
                return
            }

            if consumed >= buffer.count {
                buffer.removeAll(
                    keepingCapacity: true
                )
            } else {
                buffer.removeSubrange(
                    buffer.startIndex..<(buffer.startIndex + consumed)
                )
            }

            consumed = 0
        }

        /// `chunk-size [ chunk-ext ]` (RFC 9112 §7.1, §7.1.1):
        /// `chunk-size = 1*HEXDIG` from the first byte of the line, then only
        /// `*( BWS ";" BWS chunk-ext-name [ BWS "=" BWS chunk-ext-val ] )`.
        /// Extensions are validated and ignored.
        private func parseChunkSize(
            _ line: Data
        ) throws -> Int {
            let bytes = [UInt8](
                line
            )

            func failure() -> HTTPParsingError {
                .invalidChunkSize(
                    String(
                        decoding: bytes,
                        as: UTF8.self
                    )
                )
            }

            var index = 0
            var value = 0

            while index < bytes.count,
                  let digit = Self.hexValue(
                    bytes[index]
                  ) {
                guard index < 16 else {
                    throw failure()
                }

                value =
                    (value << 4) | digit

                index += 1
            }

            guard index > 0,
                  value >= 0
            else {
                throw failure()
            }

            try Self.validateExtensions(
                bytes,
                from: index,
                failure: failure
            )

            return value
        }

        private static func hexValue(
            _ byte: UInt8
        ) -> Int? {
            switch byte {
            case 48...57:
                return Int(
                    byte - 48
                )

            case 65...70:
                return Int(
                    byte - 65
                ) + 10

            case 97...102:
                return Int(
                    byte - 97
                ) + 10

            default:
                return nil
            }
        }

        private static func validateExtensions(
            _ bytes: [UInt8],
            from start: Int,
            failure: () -> HTTPParsingError
        ) throws {
            var index = start

            func skipWhitespace() {
                while index < bytes.count,
                      bytes[index] == 0x20 || bytes[index] == 0x09 {
                    index += 1
                }
            }

            func token() throws {
                let tokenStart = index

                while index < bytes.count,
                      isTokenByte(
                        bytes[index]
                      ) {
                    index += 1
                }

                guard index > tokenStart else {
                    throw failure()
                }
            }

            func quotedString() throws {
                index += 1

                while index < bytes.count {
                    let byte = bytes[index]

                    switch byte {
                    case 0x22:
                        index += 1
                        return

                    case 0x5C:
                        guard index + 1 < bytes.count,
                              isQuotedPairByte(
                                bytes[index + 1]
                              )
                        else {
                            throw failure()
                        }

                        index += 2

                    default:
                        guard isQuotedTextByte(
                            byte
                        ) else {
                            throw failure()
                        }

                        index += 1
                    }
                }

                throw failure()
            }

            // Each pass reads `BWS ";" BWS name [ BWS "=" BWS value ]`; the line ends
            // only directly after the size or an extension, never after whitespace.
            while index < bytes.count {
                skipWhitespace()

                guard index < bytes.count,
                      bytes[index] == 0x3B
                else {
                    throw failure()
                }

                index += 1

                skipWhitespace()
                try token()
                skipWhitespace()

                guard index < bytes.count,
                      bytes[index] == 0x3D
                else {
                    continue
                }

                index += 1

                skipWhitespace()

                if index < bytes.count,
                   bytes[index] == 0x22 {
                    try quotedString()
                } else {
                    try token()
                }
            }
        }

        private static func isTokenByte(
            _ byte: UInt8
        ) -> Bool {
            switch byte {
            case 0x30...0x39,
                 0x41...0x5A,
                 0x61...0x7A:
                return true

            case UInt8(ascii: "!"), UInt8(ascii: "#"), UInt8(ascii: "$"),
                 UInt8(ascii: "%"), UInt8(ascii: "&"), UInt8(ascii: "'"),
                 UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "-"),
                 UInt8(ascii: "."), UInt8(ascii: "^"), UInt8(ascii: "_"),
                 UInt8(ascii: "`"), UInt8(ascii: "|"), UInt8(ascii: "~"):
                return true

            default:
                return false
            }
        }

        /// `qdtext = HTAB / SP / %x21 / %x23-5B / %x5D-7E / obs-text`
        private static func isQuotedTextByte(
            _ byte: UInt8
        ) -> Bool {
            byte == 0x09
                || byte == 0x20
                || byte == 0x21
                || (0x23...0x5B).contains(byte)
                || (0x5D...0x7E).contains(byte)
                || byte >= 0x80
        }

        /// `quoted-pair = "\" ( HTAB / SP / VCHAR / obs-text )`
        private static func isQuotedPairByte(
            _ byte: UInt8
        ) -> Bool {
            byte == 0x09
                || byte == 0x20
                || (0x21...0x7E).contains(byte)
                || byte >= 0x80
        }
    }
}
