import Foundation
import MLX
import MLXLMCommon

//* stands in for the three MLX types MLXClient names, so its prompts, parsing and edits run as they are while each raw reply is kept
nonisolated enum Probe {
    struct Reply: Encodable {
        var raw = ""
        var calls: [ToolCall] = []
        var promptTokens = 0
        var replyTokens = 0
        var promptSeconds = 0.0
        var replySeconds = 0.0
        var stop = ""
        var cap = 0
    }

    //* a llama-server address, which gets the prompts in place of MLX
    static let server = ProcessInfo.processInfo.environment["SERVER"].flatMap(URL.init(string:))
    static let isThinking = ProcessInfo.processInfo.environment["THINK"] == "1"
    static let extraTokens = isThinking ? 6000 : 0
    nonisolated(unsafe) static var replies: [Reply] = []
}

nonisolated enum ProbeContainer: Sendable {
    case mlx(ModelContainer)
    case server(URL)
}

actor ProbeModelCache {
    static let shared = ProbeModelCache()

    func container(modelName: String, configuration: MLXConfiguration) async throws -> ProbeContainer {
        if let server = Probe.server { return .server(server) }
        return .mlx(try await MLXModelCache.shared.container(modelName: modelName, configuration: configuration))
    }

    func download(
        modelName: String, configuration: MLXConfiguration, progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)?
    ) async throws {
        try await MLXModelCache.shared.download(modelName: modelName, configuration: configuration, progressHandler: progressHandler)
    }

    func isModelDownloaded(modelName: String, configuration: MLXConfiguration) async -> Bool {
        if Probe.server != nil { return true }
        return await MLXModelCache.shared.isModelDownloaded(modelName: modelName, configuration: configuration)
    }

    func removeModel(modelName: String, configuration: MLXConfiguration) async throws -> Bool { false }
}

nonisolated final class ProbeSession: @unchecked Sendable {
    private let container: ProbeContainer
    private let instructions: String
    private let parameters: GenerateParameters
    private let tools: [ToolSpec]?
    private let cap: Int

    init(
        _ container: ProbeContainer, instructions: String, generateParameters: GenerateParameters,
        additionalContext: [String: any Sendable]?, tools: [ToolSpec]? = nil
    ) {
        self.container = container
        self.instructions = instructions
        self.tools = tools
        cap = generateParameters.maxTokens ?? 0
        var parameters = generateParameters
        parameters.maxTokens = cap + Probe.extraTokens
        self.parameters = parameters
    }

    func streamResponse(to prompt: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    for try await item in self.streamDetails(to: prompt, images: [], videos: []) {
                        if let text = item.chunk { continuation.yield(text) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
        }
    }

    //* reads the raw text with the parser mlx-swift-lm picks for qwen3_5, one chunk at a time as it does
    func streamDetails(to prompt: String, images: [UserInput.Image], videos: [UserInput.Video]) -> AsyncThrowingStream<Generation, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    var reply = Probe.Reply(cap: self.cap)
                    let processor = ToolCallProcessor(format: .xmlFunction)
                    for try await item in try await self.rawStream(to: prompt) {
                        if let info = item.info {
                            reply.promptTokens = info.promptTokenCount
                            reply.replyTokens = info.generationTokenCount
                            reply.promptSeconds = info.promptTime
                            reply.replySeconds = info.generateTime
                            reply.stop = "\(info.stopReason)"
                        }
                        guard let chunk = item.chunk else { continue }
                        reply.raw += chunk
                        if let text = processor.processChunk(chunk) { continuation.yield(.chunk(text)) }
                        if let call = processor.toolCalls.popLast() {
                            reply.calls.append(call)
                            continuation.yield(.toolCall(call))
                        }
                    }
                    processor.processEOS()
                    for call in processor.toolCalls {
                        reply.calls.append(call)
                        continuation.yield(.toolCall(call))
                    }
                    Probe.replies.append(reply)
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
        }
    }

    private func rawStream(to prompt: String) async throws -> AsyncThrowingStream<Generation, Error> {
        switch container {
        case .mlx(let container):
            // a format whose tag the model never writes lets the text of each call through
            let format: ToolCallFormat = tools == nil ? .xmlFunction : .mistral
            await container.update { $0.configuration.toolCallFormat = format }
            let session = ChatSession(
                container, instructions: instructions, generateParameters: parameters,
                additionalContext: ["enable_thinking": Probe.isThinking], tools: tools
            )
            return session.streamDetails(to: prompt, images: [], videos: [])
        case .server(let address):
            return try await serverStream(address, prompt)
        }
    }

    //* the plain completion endpoint, since the chat one holds calls to a grammar and would hide broken ones
    private func serverStream(_ address: URL, _ prompt: String) async throws -> AsyncThrowingStream<Generation, Error> {
        var chat: [String: Any] = [
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": prompt]],
            "chat_template_kwargs": ["enable_thinking": Probe.isThinking]
        ]
        if let tools { chat["tools"] = tools }
        let (rendered, _) = try await URLSession.shared.data(for: request(address, "apply-template", chat))
        guard let text = (try JSONSerialization.jsonObject(with: rendered) as? [String: Any])?["prompt"] as? String else {
            throw NSError(domain: "llama-server", code: 1, userInfo: [NSLocalizedDescriptionKey: String(decoding: rendered, as: UTF8.self)])
        }
        let (bytes, _) = try await URLSession.shared.bytes(for: request(address, "completion", [
            "prompt": text, "stream": true, "n_predict": parameters.maxTokens ?? -1, "temperature": parameters.temperature,
            "top_p": parameters.topP, "top_k": 0, "min_p": 0, "repeat_penalty": parameters.repetitionPenalty ?? 1,
            "repeat_last_n": parameters.repetitionContextSize, "preserved_tokens": ["<tool_call>", "</tool_call>", "<think>", "</think>"]
        ]))
        return AsyncThrowingStream { continuation in
            Task {
                do {
                    for try await line in bytes.lines where line.hasPrefix("data: ") {
                        guard let item = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any] else { continue }
                        if let chunk = item["content"] as? String, !chunk.isEmpty { continuation.yield(.chunk(chunk)) }
                        guard item["stop"] as? Bool == true, let times = item["timings"] as? [String: Any] else { continue }
                        func number(_ key: String) -> Double { (times[key] as? NSNumber)?.doubleValue ?? 0 }
                        continuation.yield(.info(GenerateCompletionInfo(
                            promptTokenCount: Int(number("prompt_n")), generationTokenCount: Int(number("predicted_n")),
                            promptTime: number("prompt_ms") / 1000, generationTime: number("predicted_ms") / 1000,
                            stopReason: item["stop_type"] as? String == "limit" ? .length : .stop
                        )))
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
        }
    }

    private func request(_ address: URL, _ path: String, _ body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: address.appendingPathComponent(path), timeoutInterval: 600)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }
}
