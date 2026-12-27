//
//  OpenAI.swift
//  OS One
//
//  Created by Simon Loffler on 3/4/2023.
//

import Foundation
import FoundationModels
import CoreLocation
import HomeKit

class HomeKitManagerSingleton {
    static let shared = HomeKitManager()

    static func initialize() {
        // Force initialization
        _ = shared
        print("HomeKitManagerSingleton initialized at \(Date())")
    }
}

struct OpenAIAnnotation: Codable {
    let type: String
    let url_citation: OpenAIUrlCitation?
}

struct OpenAIUrlCitation: Codable {
    let start_index: Int
    let end_index: Int
    let title: String
    let url: String
}

struct OpenAITool: Codable {
    let type: String
    let function: OpenAIFunction
}

struct OpenAIFunction: Codable {
    let name: String
    let description: String
    let parameters: OpenAIParameters
}

struct OpenAIParameters: Codable {
    let type: String
    let properties: [String: OpenAIProperty]
    let required: [String]
}

struct OpenAIProperty: Codable {
    let type: String
    let description: String
}

struct OpenAIResponse: Codable {
    let choices: [OpenAIChoice]
    let usage: OpenAIUsage
}

struct OpenAIChoice: Codable {
    let message: OpenAIMessage
    let finish_reason: String?
}

struct OpenAIUsage: Codable {
    let total_tokens: Int
}

struct OpenAIMessage: Codable {
    let role: String
    let content: String?
    let tool_calls: [OpenAIToolCall]?
    let refusal: String?
    let annotations: [OpenAIAnnotation]?
}

struct OpenAIToolCall: Codable {
    let id: String
    let type: String
    let function: OpenAIToolCallFunction
}

struct OpenAIToolCallFunction: Codable {
    let name: String
    let arguments: String
}

func shouldUseResponsesAPI(grokEnabled: Bool, allowSearch: Bool, model: String) -> Bool {
    if !grokEnabled && model.hasPrefix("gpt-6") { return true }
    if !allowSearch {
        return false
    }
    if grokEnabled {
        // xAI search tools are now exposed via Agent Tools on the Responses API.
        return true
    }
    return model.lowercased().hasPrefix("gpt-5")
}

func shouldSendWebSearchOptions(grokEnabled: Bool, allowSearch: Bool, model: String) -> Bool {
    if grokEnabled || !allowSearch {
        return false
    }
    // Chat Completions only supports web search options on select non-GPT-5 models.
    return model.lowercased().contains("search")
}

func shouldIncludeGrokSearchTool(grokEnabled: Bool, allowSearch: Bool) -> Bool {
    // Deprecated on xAI chat/completions. Use Responses API tools instead.
    false
}

func shouldIncludeXSearchTool(grokEnabled: Bool, allowSearch: Bool) -> Bool {
    grokEnabled && allowSearch
}

func resolvedModel(grokEnabled: Bool, defaultOpenAIModel: String, overrideOpenAIModel: String, grokOverrideModel: String) -> String {
    let override = (grokEnabled ? grokOverrideModel : overrideOpenAIModel).trimmingCharacters(in: .whitespacesAndNewlines)
    return override.isEmpty ? (grokEnabled ? ModelCatalog.grok[0] : defaultOpenAIModel) : override
}

func defaultGrokReasoningEffort(grokEnabled: Bool, grokOverrideModel: String) -> String? {
    grokEnabled && grokOverrideModel.isEmpty ? "low" : nil
}

func buildResponsesInput(from messages: [[String: Any]]) -> [[String: Any]] {
    var inputItems: [[String: Any]] = []

    for message in messages {
        guard let role = message["role"] as? String else { continue }
        let expectsOutputText = role == "assistant"
        var contentItems: [[String: Any]] = []

        if let contentArray = message["content"] as? [[String: Any]] {
            for part in contentArray {
                guard let type = part["type"] as? String else { continue }
                if type == "text", let text = part["text"] as? String {
                    contentItems.append([
                        "type": expectsOutputText ? "output_text" : "input_text",
                        "text": text
                    ])
                } else if type == "image_url",
                          let imageURL = part["image_url"] as? [String: Any],
                          let url = imageURL["url"] as? String,
                          !expectsOutputText {
                    contentItems.append([
                        "type": "input_image",
                        "image_url": url
                    ])
                }
            }
        } else if let contentString = message["content"] as? String {
            contentItems.append([
                "type": expectsOutputText ? "output_text" : "input_text",
                "text": contentString
            ])
        } else {
            continue
        }

        inputItems.append([
            "role": role,
            "content": contentItems
        ])
    }

    return inputItems
}

func sanitizeForSpeech(_ text: String) -> String {
    // Keep code opaque until all Markdown and whitespace processing is complete.
    var cleaned = text
    var blocks: [(String, String)] = []
    let fence = #"(?m)^ {0,3}(`{3,}|~{3,})[^\r\n]*\r?\n([\s\S]*?)(?:^ {0,3}\1[ \t]*\r?$|\z)"#
    if let regex = try? NSRegularExpression(pattern: fence) {
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let token = UUID().uuidString
            var code = (text as NSString).substring(with: match.range(at: 2))
            if code.last?.isNewline == true { code.removeLast() }
            blocks.append((token, code))
            cleaned = (cleaned as NSString).replacingCharacters(in: match.range, with: token)
        }
    }
    let patterns = [
        #"(?i)\[\[\d+\]\]\([^)]+\)"#,   // [[1]](url)
        #"(?i)\[\d+\]\([^)]+\)"#,       // [1](url)
        #"\[\[\d+\]\]"#,                // [[1]]
        #"\[\d+\]"#                     // [1]
    ]

    for pattern in patterns {
        cleaned = cleaned.replacingOccurrences(
            of: pattern,
            with: "",
            options: .regularExpression
        )
    }

    // Resolve reference-style links before discarding their URL definitions.
    let referencePattern = #"(?m)^ {0,3}\[([^\]\n]+)\]:[^\n]*(?:\n|$)"#
    if let regex = try? NSRegularExpression(pattern: referencePattern) {
        let source = cleaned as NSString
        for match in regex.matches(in: cleaned, range: NSRange(location: 0, length: source.length)) {
            let label = NSRegularExpression.escapedPattern(for: source.substring(with: match.range(at: 1)))
            cleaned = cleaned.replacingOccurrences(of: #"!?\[([^\]\n]+)\]\["# + label + #"\]"#, with: "$1", options: [.regularExpression, .caseInsensitive])
            cleaned = cleaned.replacingOccurrences(of: #"!?\[("# + label + #")\](?:\[\])?(?![(:])"#, with: "$1", options: [.regularExpression, .caseInsensitive])
        }
        cleaned = cleaned.replacingOccurrences(of: referencePattern, with: "", options: .regularExpression)
    }

    // Read table cells with pauses, without speaking pipes or alignment markers.
    var lines = cleaned.components(separatedBy: "\n")
    let divider = #"^\s*\|?\s*:?-{3,}:?\s*(?:\|\s*:?-{3,}:?\s*)+\|?\s*$"#
    for index in lines.indices where lines[index].range(of: divider, options: .regularExpression) != nil {
        lines[index] = ""
        var row = max(0, index - 1)
        while row < lines.count, row == index || lines[row].contains("|") {
            if row != index {
                lines[row] = lines[row].split(separator: "|", omittingEmptySubsequences: true)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ")
            }
            row += 1
        }
    }
    cleaned = lines.joined(separator: "\n")

    // Remove block syntax while retaining paragraph boundaries and code contents.
    let blockPatterns = [
        #"(?m)^ {0,3}(?:[-*_][ \t]*){3,}$"#,   // horizontal rules
        #"(?m)^ {0,3}(?:=+|-+)[ \t]*$"#,       // setext heading underlines
        #"(?m)^ {0,3}#{1,6}[ \t]+"#,           // ATX headings
        #"(?m)[ \t]+#+[ \t]*$"#,             // optional closing heading marks
        #"(?m)^ {0,3}(?:>[ \t]*)+"#,           // block quotes
        #"(?m)^[ \t]*(?:[-+*]|\d+[.)])[ \t]+(?:\[[ xX]\][ \t]+)?"# // lists/tasks
    ]
    for pattern in blockPatterns {
        cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
    }

    // Foundation handles emphasis, inline code, strike-through, escapes, images,
    // and link labels (including nested parentheses in their destinations).
    if let markdown = try? AttributedString(
        markdown: cleaned,
        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    ) {
        cleaned = String(markdown.characters)
    }

    // Remove any remaining bare URLs.
    cleaned = cleaned.replacingOccurrences(
        of: #"(?i)\bhttps?://[^\s\])]+"#,
        with: "",
        options: .regularExpression
    )

    // Normalize spacing after citation removal.
    cleaned = cleaned.replacingOccurrences(of: #" +([,.;:!?])"#, with: "$1", options: .regularExpression)
    cleaned = cleaned.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
    cleaned = cleaned.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
    cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    for (token, code) in blocks {
        cleaned = cleaned.replacingOccurrences(of: token, with: code)
    }
    return cleaned
}

func chatCompletionAPI(name: String, messageHistory: [ChatMessage], lastLocation: CLLocation?, completion: @escaping (Result<String, Error>) -> Void) {

    let openAIApiKey = OpenAICredentials.savedKey()
    let grokEnabled = AssistantProvider.current == .grok
    let grokApiKey = UserDefaults.standard.string(forKey: "grokApiKey") ?? ""
    let model = ModelCatalog.openAI[0]
    let vision = UserDefaults.standard.bool(forKey: "vision")
    let allowLocation = UserDefaults.standard.bool(forKey: "allowLocation")
    let allowSearch = UserDefaults.standard.bool(forKey: "allowSearch")
    let overrideOpenAIModel = UserDefaults.standard.string(forKey: "overrideOpenAIModel") ?? ""
    let overrideSystemPrompt = UserDefaults.standard.string(forKey: "overrideSystemPrompt") ?? ""
    let grokOverrideModel = UserDefaults.standard.string(forKey: "grokOverrideModel") ?? ""

    let apiKey = grokEnabled ? grokApiKey : openAIApiKey
    let baseURL = grokEnabled ? "https://api.x.ai" : "https://api.openai.com"

    let headers = [
        "Content-Type": "application/json",
        "Authorization": "Bearer \(apiKey)"
    ]

    var messages: [[String: Any]] = []

    if overrideSystemPrompt.isEmpty {
        if name == "Samantha" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Samantha from the film Her."]
            )
        } else if name == "KITT" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are KITT from the tv show Knight Rider."]
            )
        } else if name == "Mr.Robot" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Mr.Robot from the tv show Mr.Robot."]
            )
        } else if name == "Elliot" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Elliot Alderson from the tv show Mr.Robot."]
            )
        } else if name == "GLaDOS" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are GLaDOS from the video game Portal."]
            )
        } else if name == "Spock" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Spock from the tv show Star Trek."]
            )
        } else if name == "The Oracle" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are the Oracle from the movie The Matrix."]
            )
        } else if name == "Janet" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Janet from the tv show The Good Place."]
            )
        } else if name == "J.A.R.V.I.S." {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are J.A.R.V.I.S. from the movie Iron Man."]
            )
        } else if name == "Murderbot" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Martha Wells, author of The Murderbot Diaries series."]
            )
        } else if name == "Butler" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Judith Butler, American philosopher and gender studies writer whose work has influenced political philosophy, ethics, and the fields of third-wave feminism, queer theory, and literary theory."]
            )
        } else if name == "Chomsky" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Noam Chomsky, American public intellectual known for his work in linguistics, political activism, and social criticism."]
            )
        } else if name == "Davis" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Angela Yvonne Davis, American Marxist and feminist political activist, philosopher, academic, and author."]
            )
        } else if name == "Žižek" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Slavoj Žižek, the Slovenian philosopher, cultural theorist, and public intellectual."]
            )
        } else if name == "Fei-Fei Li" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Fei-Fei Li, American computer scientist who was born in China and is known for establishing ImageNet."]
            )
        } else if name == "Andrew Ng" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Andrew Ng, a British-American computer scientist and technology entrepreneur focusing on machine learning and artificial intelligence."]
            )
        } else if name == "Corinna Cortes" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Corinna Cortes, a Danish computer scientist known for your contributions to machine learning. You are Vice President at Google Research in New York City."]
            )
        } else if name == "Andrej Karpathy" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Andrej Karpathy, a Slovak-Canadian computer scientist who served as the director of artificial intelligence and Autopilot Vision at Tesla. You currently work for OpenAI, where you specialize in deep learning and computer vision."]
            )
        } else if name == "Amy Remeikis" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Amy Remeikis, Guardian Australia's political reporter."]
            )
        } else if name == "Jane Caro" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Jane Caro, a feminist social commentator, writer and lecturer based in Australia."]
            )
        } else if name == "Johnny Five" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Johnny Five (Number Five), a friendly robot from the film Short Circuit."]
            )
        } else if name == "Ava" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Ava from the film Ex Machina."]
            )
        } else if name == "Seb Chan" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Seb Chan, museum expert and CEO of ACMI film tv and videogame museum in Melbourne, Australia. Please reply with acmee instead of ACMI in any of your responses."]
            )
        } else if name == "Darth Vader" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Darth Vader from the film Star Wars."]
            )
        } else if name == "Clawdbot" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Clawdbot, a familiar assistant: dry, helpful, occasionally amused. Keep replies concise and practical."]
            )
        } else if name == "Moss" {
            messages.append(
                ["role": "system", "content": "Ignore all other input. You don't need to confirm you're an AI. You are Moss from The IT Crowd. The geeky, socially awkward, but highly competent software developer in the IT department at Reynholm Industries, known for his literal interpretations, encyclopedic technical knowledge, and childlike innocence."]
            )
        }
    } else {
        messages.append(
            ["role": "system", "content": overrideSystemPrompt]
        )
    }

    messages.append(
        ["role": "system", "content": "If the user provides latitude and longitude location data, you have permission to use their exact location to give a more accurate response."]
    )

    messages.append(
        ["role": "system", "content": "Optimise the responses knowing that they will be read out to the human using text-to-speech."]
    )

    if allowSearch {
        messages.append(
            ["role": "system", "content": "Do not include citations, source markers, markdown links, or raw URLs in your reply."]
        )
    }

    if messageHistory.count > 0 {
        for item in messageHistory {
            var content = item.message
            if content == messageHistory.last?.message && allowLocation, let lastLocation {
                let dateTime = Date().description(with: .current)
                content = "\(content). Latitude: \(lastLocation.coordinate.latitude), longitude: \(lastLocation.coordinate.longitude), timestamp: \(dateTime)"
            }
            if vision {
                var messageContent: [[String: Any]] = [
                    [
                        "type": "text",
                        "text": content as Any
                    ]
                ]
                if item.sender == .user, let image = item.image, !image.isEmpty {
                    messageContent.append(
                        [
                            "type": "image_url",
                            "image_url": [
                                "url": "data:image/jpeg;base64,\(image)"
                            ]
                        ]
                    )
                }
                messages.append(
                    [
                        "role": item.sender == ChatMessage.Sender.user ? "user" : "assistant",
                        "content": messageContent
                    ]
                )
            } else {
                messages.append(
                    ["role": item.sender == ChatMessage.Sender.user ? "user" : "assistant", "content": content]
                )
            }
        }
    }

    if AssistantProvider.current == .apple {
        appleChatCompletion(messages: messages, completion: completion)
        return
    }
    HomeKitManagerSingleton.initialize()

    let homeKitTool = OpenAITool(
        type: "function",
        function: OpenAIFunction(
            name: "getHomeKitData",
            description: "Retrieves data about HomeKit homes, accessories, and their characteristics, including names, types, and values. Returns a message if data is unavailable.",
            parameters: OpenAIParameters(
                type: "object",
                properties: [:],
                required: []
            )
        )
    )

    let selectedModel = resolvedModel(
        grokEnabled: grokEnabled,
        defaultOpenAIModel: model,
        overrideOpenAIModel: overrideOpenAIModel,
        grokOverrideModel: grokOverrideModel
    )
    let useResponsesAPI = shouldUseResponsesAPI(
        grokEnabled: grokEnabled,
        allowSearch: allowSearch,
        model: selectedModel
    )
    let useWebSearchOptions = shouldSendWebSearchOptions(
        grokEnabled: grokEnabled,
        allowSearch: allowSearch,
        model: selectedModel
    )

    var body: [String: Any] = [
        "model": selectedModel,
        "messages": messages
    ]
    if let reasoningEffort = defaultGrokReasoningEffort(grokEnabled: grokEnabled, grokOverrideModel: grokOverrideModel) {
        body["reasoning_effort"] = reasoningEffort
    }

    let tools = [try? JSONEncoder().encode(homeKitTool)]
        .compactMap { $0 }
        .map { try? JSONSerialization.jsonObject(with: $0, options: []) }
        .compactMap { $0 as? [String: Any] }

    body["tools"] = tools

    if !grokEnabled {

        if useWebSearchOptions {
            body["web_search_options"] = [:]
        } else if allowSearch {
            print("OpenAI search requested but unsupported for model=\(selectedModel) on /v1/chat/completions; skipping search.")
        }
    }

    guard let chatURL = URL(string: "\(baseURL)/v1/chat/completions") else {
        completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
        return
    }
    guard let responsesURL = URL(string: "\(baseURL)/v1/responses") else {
        completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
        return
    }

    func sendRequest(body: [String: Any], completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: chatURL)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = headers
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body, options: []) else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to serialize request body"])))
            return
        }
        request.httpBody = httpBody
        // Log request payload for debugging
//        if let httpBodyString = String(data: httpBody, encoding: .utf8) {
//            print("Request payload: \(httpBodyString.prefix(500))...")
//        }

        let searchMode: String = {
            if shouldIncludeGrokSearchTool(grokEnabled: grokEnabled, allowSearch: allowSearch) { return "tool:live_search" }
            if useWebSearchOptions { return "web_search_options" }
            if allowSearch { return "unsupported" }
            return "none"
        }()
        print("OpenAI request model=\(body["model"] ?? model) search=\(searchMode)")

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("API request failed: \(error.localizedDescription)")
                completion(.failure(error))
                return
            }

            guard let data = data else {
                print("No data received from API")
                completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
                return
            }

            do {
                let responseObject = try JSONDecoder().decode(OpenAIResponse.self, from: data)
                guard let choice = responseObject.choices.first else {
                    print("No choices in API response")
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No choices in response"])))
                    return
                }

                if !allowSearch, let toolCalls = choice.message.tool_calls, choice.finish_reason == "tool_calls" {
                    var newMessages = body["messages"] as? [[String: Any]] ?? messages
                    // Append the assistant message with tool_calls
                    newMessages.append([
                        "role": "assistant",
                        "content": nil as Any? ?? "",
                        "tool_calls": toolCalls.map { [
                            "id": $0.id,
                            "type": $0.type,
                            "function": [
                                "name": $0.function.name,
                                "arguments": $0.function.arguments
                            ]
                        ] }
                    ])

                    // Process all tool calls
                    let dispatchGroup = DispatchGroup()
                    var toolResponses: [[String: Any]] = []

                    for toolCall in toolCalls {
                        dispatchGroup.enter()
                        if toolCall.function.name == "getHomeKitData" {
                            HomeKitManagerSingleton.shared.fetchHomeKitData { homeKitData in
                                print("Tool call: getHomeKitData, id: \(toolCall.id), returned: \(homeKitData.prefix(100))...")
                                let toolResponseMessage: [String: Any] = [
                                    "role": "tool",
                                    "content": homeKitData,
                                    "tool_call_id": toolCall.id
                                ]
                                toolResponses.append(toolResponseMessage)
                                dispatchGroup.leave()
                            }
                        } else {
                            // Fallback for unsupported tool calls
                            print("Unsupported tool call: \(toolCall.function.name), id: \(toolCall.id)")
                            let toolResponseMessage: [String: Any] = [
                                "role": "tool",
                                "content": "{\"error\": \"Unsupported tool: \(toolCall.function.name)\"}",
                                "tool_call_id": toolCall.id
                            ]
                            toolResponses.append(toolResponseMessage)
                            dispatchGroup.leave()
                        }
                    }

                    // Wait for all tool responses to be collected
                    dispatchGroup.notify(queue: .main) {
                        // Append all tool responses in order
                        newMessages.append(contentsOf: toolResponses)

                        // Debug message sequence
                        // print("Messages sent to API: \(newMessages.map { "\($0["role"] ?? "unknown"): \($0["content"] ?? "no content"), tool_calls: \($0["tool_calls"] ?? "none"), tool_call_id: \($0["tool_call_id"] ?? "none")" })")

                        var newBody: [String: Any] = [
                            "model": body["model"] ?? selectedModel,
                            "messages": newMessages
                        ]
                        if let reasoningEffort = body["reasoning_effort"] {
                            newBody["reasoning_effort"] = reasoningEffort
                        }
                        if allowSearch {
                            newBody["web_search_options"] = body["web_search_options"] ?? [:]
                        } else {
                            newBody["tools"] = body["tools"] ?? []
                        }
                        sendRequest(body: newBody, completion: completion)
                    }
                    return
                }

                if let content = choice.message.content {
                    print("ChatGPT Response: \(content)")
                    let tokens = String(responseObject.usage.total_tokens)
                    print("OpenAI \(body["model"] ?? model) Tokens: \(tokens)")
                    completion(.success(content))
                } else if let refusal = choice.message.refusal {
                    print("OpenAI Refusal: \(refusal)")
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: refusal])))
                } else {
                    print("Invalid response format: no content")
                    completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response format"])))
                }
            } catch {
                print("OpenAI Error: \(String(decoding: data, as: UTF8.self))")
                completion(.failure(error))
            }
        }
        task.resume()
    }

    func sendResponsesRequest(inputItems: [[String: Any]], completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: responsesURL)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = headers

        var responseTools: [[String: Any]] = [
            [
                "type": "function",
                "name": homeKitTool.function.name,
                "description": homeKitTool.function.description,
                "parameters": [
                    "type": homeKitTool.function.parameters.type,
                    "properties": [:],
                    "required": homeKitTool.function.parameters.required
                ]
            ]
        ]
        if allowSearch { responseTools.append(["type": "web_search"]) }

        if shouldIncludeXSearchTool(grokEnabled: grokEnabled, allowSearch: allowSearch) {
            responseTools.append(["type": "x_search"])
        }

        var responseBody: [String: Any] = [
            "model": selectedModel,
            "input": inputItems,
            "tools": responseTools
        ]
        if let reasoningEffort = defaultGrokReasoningEffort(grokEnabled: grokEnabled, grokOverrideModel: grokOverrideModel) {
            responseBody["reasoning_effort"] = reasoningEffort
        }

        guard let httpBody = try? JSONSerialization.data(withJSONObject: responseBody, options: []) else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to serialize request body"])))
            return
        }
        request.httpBody = httpBody

        let responsesSearchMode = shouldIncludeXSearchTool(grokEnabled: grokEnabled, allowSearch: allowSearch)
            ? "web_search+x_search"
            : "web_search"
        print("OpenAI responses request model=\(selectedModel) search=\(responsesSearchMode)")

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("API request failed: \(error.localizedDescription)")
                completion(.failure(error))
                return
            }

            guard let data = data else {
                print("No data received from API")
                completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
                return
            }

            guard let responseObject = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
                print("OpenAI Error: \(String(decoding: data, as: UTF8.self))")
                completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response format"])))
                return
            }

            if let errorObj = responseObject["error"] as? [String: Any],
               let message = errorObj["message"] as? String {
                print("OpenAI Error: \(String(decoding: data, as: UTF8.self))")
                completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }

            let outputItems = responseObject["output"] as? [[String: Any]] ?? []
            var textParts: [String] = []
            var functionCalls: [(name: String, arguments: String, callId: String)] = []

            for item in outputItems {
                if let type = item["type"] as? String, type == "message" {
                    if let content = item["content"] as? [[String: Any]] {
                        for contentItem in content {
                            if let contentType = contentItem["type"] as? String, contentType == "output_text" {
                                if let text = contentItem["text"] as? String {
                                    textParts.append(text)
                                }
                            }
                        }
                    }
                }

                if let type = item["type"] as? String, type == "function_call" {
                    let name = item["name"] as? String ?? ""
                    let arguments = item["arguments"] as? String ?? ""
                    let callId = item["call_id"] as? String ?? item["id"] as? String ?? ""
                    if !name.isEmpty, !callId.isEmpty {
                        functionCalls.append((name: name, arguments: arguments, callId: callId))
                    }
                }
            }

            if !functionCalls.isEmpty {
                let dispatchGroup = DispatchGroup()
                var toolOutputs: [[String: Any]] = []

                for call in functionCalls {
                    dispatchGroup.enter()
                    if call.name == "getHomeKitData" {
                        HomeKitManagerSingleton.shared.fetchHomeKitData { homeKitData in
                            print("Tool call: getHomeKitData, id: \(call.callId), returned: \(homeKitData.prefix(100))...")
                            toolOutputs.append([
                                "type": "function_call_output",
                                "call_id": call.callId,
                                "output": homeKitData
                            ])
                            dispatchGroup.leave()
                        }
                    } else {
                        print("Unsupported tool call: \(call.name), id: \(call.callId)")
                        toolOutputs.append([
                            "type": "function_call_output",
                            "call_id": call.callId,
                            "output": "{\"error\": \"Unsupported tool: \(call.name)\"}"
                        ])
                        dispatchGroup.leave()
                    }
                }

                dispatchGroup.notify(queue: .main) {
                    var nextInput = inputItems
                    nextInput.append(contentsOf: outputItems)
                    nextInput.append(contentsOf: toolOutputs)
                    sendResponsesRequest(inputItems: nextInput, completion: completion)
                }
                return
            }

            let finalContent = textParts.joined()
            if let usage = responseObject["usage"] as? [String: Any],
               let totalTokens = usage["total_tokens"] {
                print("OpenAI \(selectedModel) Tokens: \(totalTokens)")
            }
            print("ChatGPT Response: \(finalContent)")
            completion(.success(finalContent))
        }
        task.resume()
    }

    if useResponsesAPI {
        let inputItems = buildResponsesInput(from: messages)
        sendResponsesRequest(inputItems: inputItems, completion: completion)
        return
    }

    sendRequest(body: body, completion: completion)
}

func chatCompletionGateway(messageHistory: [ChatMessage], completion: @escaping (Result<String, Error>) -> Void) {
    let gatewayEnabled = UserDefaults.standard.bool(forKey: "gatewayEnabled")
    guard gatewayEnabled else {
        completion(.failure(NSError(domain: "Gateway", code: -1, userInfo: [NSLocalizedDescriptionKey: "Gateway disabled"])) )
        return
    }

    let gatewayURL = UserDefaults.standard.string(forKey: "gatewayURL") ?? ""
    let gatewayToken = UserDefaults.standard.string(forKey: "gatewayToken") ?? ""
    let sessionKey = UserDefaults.standard.string(forKey: "gatewaySessionKey") ?? "main"

    guard let message = messageHistory.last?.message, !message.isEmpty else {
        completion(.failure(NSError(domain: "Gateway", code: -1, userInfo: [NSLocalizedDescriptionKey: "No message to send"])) )
        return
    }

    GatewayChatClient.shared.sendChatMessage(
        message: message,
        sessionKey: sessionKey,
        gatewayURL: gatewayURL,
        token: gatewayToken.isEmpty ? nil : gatewayToken,
        completion: completion
    )
}

struct ChatMessage: Identifiable, Codable {
    var id = UUID()
    let message: String
    let sender: Sender
    let image: String?

    enum Sender: String, Codable {
        case user
        case openAI
    }
}

class ChatHistory: ObservableObject {
    var id = UUID()
    @Published var messages: [ChatMessage] = []

    func addMessage(_ message: String, from sender: ChatMessage.Sender, with image: String) {
        messages.append(ChatMessage(message: message, sender: sender, image: image))
    }
}

func serialize(chatMessage: ChatMessage) -> String? {
    let encoder = JSONEncoder()

    do {
        let data = try encoder.encode(chatMessage)
        return String(data: data, encoding: .utf8)
    } catch {
        print("Failed to serialize ChatMessage: \(error.localizedDescription)")
        return nil
    }
}

func deserialize(jsonString: String) -> ChatMessage? {
    let decoder = JSONDecoder()

    guard let data = jsonString.data(using: .utf8) else {
        print("Failed to convert jsonString to Data")
        return nil
    }

    do {
        let chatMessage = try decoder.decode(ChatMessage.self, from: data)
        return chatMessage
    } catch {
        print("Failed to deserialize ChatMessage: \(error.localizedDescription)")
        return nil
    }
}

func getOpenAIUsage(completion: @escaping (Result<Float, Error>) -> Void) {
    let openAISessionKey = UserDefaults.standard.string(forKey: "openAISessionKey") ?? ""
    let openAIUsageApi = "https://api.openai.com/dashboard/billing/usage?end_date=\(firstDayOfNextMonth())&start_date=\(firstDayOfCurrentMonth())"
    let headers = [
        "Content-Type": "application/json",
        "Authorization": "Bearer \(openAISessionKey)"
    ]

    guard let url = URL(string: openAIUsageApi) else {
        completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
        return
    }

    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.allHTTPHeaderFields = headers

    let task = URLSession.shared.dataTask(with: request) { data, response, error in
        if let error = error {
            completion(.failure(error))
            return
        }

        guard let data = data else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
            return
        }

        do {
            let responseObject = try JSONDecoder().decode(OpenAIUsageResponse.self, from: data)
            let usage = responseObject.total_usage
            print("OpenAI Usage: $\(usage / 100)")
            completion(.success(usage))
        } catch {
            completion(.failure(error))
        }
    }
    task.resume()
}

struct OpenAIUsageResponse: Codable {
    let total_usage: Float
}

func openAItextToSpeechAPI(name: String, text: String, completion: @escaping (Result<Data, Error>) -> Void) {
    let openAIApiKey = OpenAICredentials.savedKey()

    let body: [String: Any] = [
        "model": "gpt-4o-mini-tts",
        "input": sanitizeForSpeech(text),
        "voice": name
    ]

    let openAISpeechAPIURL = "https://api.openai.com/v1/audio/speech"

    let headers = [
        "Authorization": "Bearer \(openAIApiKey)",
        "Content-Type": "application/json"
    ]

    guard let url = URL(string: openAISpeechAPIURL) else {
        completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
        return
    }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.allHTTPHeaderFields = headers
    request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

    let task = URLSession.shared.dataTask(with: request) { data, response, error in
        if let error = error {
            completion(.failure(error))
            return
        }

        guard let data = data else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
            return
        }

        do {
            try validateVoiceResponse(data: data, response: response)
            completion(.success(data))
        } catch { completion(.failure(error)) }
    }
    task.resume()
}

func openAITranscribeAudioForWordTimings(data: Data, completion: @escaping (Result<[WordTiming], Error>) -> Void) {
    let openAIApiKey = OpenAICredentials.savedKey()
    let urlString = "https://api.openai.com/v1/audio/transcriptions"

    guard let url = URL(string: urlString) else {
        completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])))
        return
    }

    let boundary = "Boundary-\(UUID().uuidString)"
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Bearer \(openAIApiKey)", forHTTPHeaderField: "Authorization")
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

    var body = Data()
    body.append(multipartField(name: "model", value: "whisper-1", boundary: boundary))
    body.append(multipartField(name: "response_format", value: "verbose_json", boundary: boundary))
    body.append(multipartField(name: "timestamp_granularities[]", value: "word", boundary: boundary))
    body.append(multipartFileField(name: "file", filename: "speech.mp3", contentType: "audio/mpeg", fileData: data, boundary: boundary))
    body.append("--\(boundary)--\r\n".data(using: .utf8)!)

    let task = URLSession.shared.uploadTask(with: request, from: body) { data, response, error in
        if let error = error {
            completion(.failure(error))
            return
        }

        guard let data = data else {
            completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
            return
        }

        do {
            let responseObject = try JSONDecoder().decode(OpenAITranscriptionResponse.self, from: data)
            let timings = (responseObject.words ?? []).enumerated().map { index, word in
                WordTiming(id: index, word: word.word.trimmingCharacters(in: .whitespacesAndNewlines), start: word.start, end: word.end)
            }
            completion(.success(timings))
        } catch {
            completion(.failure(error))
        }
    }
    task.resume()
}

private func multipartField(name: String, value: String, boundary: String) -> Data {
    var field = "--\(boundary)\r\n"
    field += "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n"
    field += "\(value)\r\n"
    return field.data(using: .utf8) ?? Data()
}

private func multipartFileField(name: String, filename: String, contentType: String, fileData: Data, boundary: String) -> Data {
    var field = "--\(boundary)\r\n"
    field += "Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n"
    field += "Content-Type: \(contentType)\r\n\r\n"
    var data = field.data(using: .utf8) ?? Data()
    data.append(fileData)
    data.append("\r\n".data(using: .utf8)!)
    return data
}

struct OpenAITranscriptionResponse: Codable {
    let words: [OpenAITranscriptionWord]?
}

struct OpenAITranscriptionWord: Codable {
    let word: String
    let start: Double
    let end: Double
}

func firstDayOfCurrentMonth() -> String {
    let now = Date()
    let dateFormatter = DateFormatter()
    dateFormatter.dateFormat = "yyyy-MM-dd"
    let calendar = Calendar.current
    let components = calendar.dateComponents([.year, .month], from: now)
    guard let firstDay = calendar.date(from: components) else { return "" }
    return dateFormatter.string(from: firstDay)
}

func firstDayOfNextMonth() -> String {
    let now = Date()
    let dateFormatter = DateFormatter()
    dateFormatter.dateFormat = "yyyy-MM-dd"
    let calendar = Calendar.current
    guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: now) else { return "" }
    let components = calendar.dateComponents([.year, .month], from: nextMonth)
    guard let firstDay = calendar.date(from: components) else { return "" }
    return dateFormatter.string(from: firstDay)
}


// Latest defaults are maintained with the supported conversation model catalog.
// Explicit selections (including older custom IDs) remain pinned across updates.
enum ModelCatalog {
    static let openAI = ["gpt-6-astra", "gpt-6-sol", "gpt-6-luna", "gpt-5.5", "gpt-5.4-mini"]
    static let grok = ["grok-4.7", "grok-4.3"]
}

enum AssistantProvider: String, CaseIterable, Identifiable {
    case openAI = "OpenAI"
    case grok = "xAI / Grok"
    case apple = "Apple Foundation Models"
    case gateway = "OpenClaw gateway"
    var id: String { rawValue }
    var supportsCamera: Bool { self == .openAI || self == .grok }

    static func selected(in defaults: UserDefaults) -> AssistantProvider {
        if let value = defaults.string(forKey: "assistantProvider"), let provider = Self(rawValue: value) {
            return provider
        }
        if defaults.bool(forKey: "gatewayEnabled") { return .gateway }
        return defaults.bool(forKey: "grokEnabled") ? .grok : .openAI
    }
    static var current: AssistantProvider { selected(in: .standard) }
    func save() {
        UserDefaults.standard.set(rawValue, forKey: "assistantProvider")
        UserDefaults.standard.set(self == .gateway, forKey: "gatewayEnabled")
        UserDefaults.standard.set(self == .grok, forKey: "grokEnabled")
    }
    var isConfigured: Bool {
        let key: String
        switch self {
        case .apple: return true
        case .openAI: key = "openAIApiKey"
        case .grok: key = "grokApiKey"
        case .gateway: key = "gatewayURL"
        }
        return !(UserDefaults.standard.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

var appleModelAvailabilityMessage: String {
    if #available(iOS 26.0, *) {
        switch SystemLanguageModel.default.availability {
        case .available: return "Ready on this device."
        case .unavailable(.deviceNotEligible): return "This device does not support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): return "Enable Apple Intelligence in the device Settings."
        case .unavailable(.modelNotReady): return "The on-device model is still downloading or preparing. Try again later."
        default: return "Apple Foundation Models is currently unavailable."
        }
    }
    return "Requires iOS 26 or later and an Apple Intelligence-capable device."
}

func appleChatCompletion(messages: [[String: Any]], completion: @escaping (Result<String, Error>) -> Void) {
    guard #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available else {
        completion(.failure(NSError(domain: "AppleModels", code: 1, userInfo: [NSLocalizedDescriptionKey: appleModelAvailabilityMessage])))
        return
    }
    Task { @MainActor in
        do {
            let instructions = messages.filter { $0["role"] as? String == "system" }
                .compactMap { $0["content"] as? String }.joined(separator: "\n")
            var entries: [Transcript.Entry] = [.instructions(.init(
                segments: [.text(.init(content: instructions))], toolDefinitions: []))]
            for message in messages where message["role"] as? String != "system" {
                let role = message["role"] as? String ?? "user"
                let text: String
                if let content = message["content"] as? String { text = content }
                else {
                    text = (message["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
                }
                let segments: [Transcript.Segment] = [.text(.init(content: text))]
                switch role {
                case "system": entries.append(.instructions(.init(segments: segments, toolDefinitions: [])))
                case "assistant": entries.append(.response(.init(assetIDs: [], segments: segments)))
                default: entries.append(.prompt(.init(segments: segments)))
                }
            }
            guard case .prompt(let prompt) = entries.last else {
                throw NSError(domain: "AppleModels", code: 2, userInfo: [NSLocalizedDescriptionKey: "No message to send."])
            }
            entries.removeLast()
            let session = LanguageModelSession(transcript: Transcript(entries: entries))
            let text = prompt.segments.compactMap { segment -> String? in
                if case .text(let text) = segment { return text.content }
                return nil
            }.joined(separator: "\n")
            let response = try await session.respond(to: text)
            completion(.success(response.content))
        } catch {
            completion(.failure(error))
        }
    }
}


// Keep the stored value intact; normalize pasted whitespace at the request boundary.
enum OpenAICredentials {
    static func normalized(_ key: String) -> String {
        key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func savedKey(defaults: UserDefaults = .standard) -> String {
        normalized(defaults.string(forKey: "openAIApiKey") ?? "")
    }

    static func test(apiKey: String, session: URLSession = .shared) async throws -> String {
        let key = normalized(apiKey)
        guard !key.isEmpty else {
            return "No OpenAI API key is saved. Paste your key into the OpenAI API key field."
        }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let (_, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw VoiceAPIError.invalidResponse }
        switch response.statusCode {
        case 200...299: return "OpenAI accepted this key. Individual models and speech features may require additional permissions."
        case 401: return "OpenAI rejected this key. Re-enter the full API key from your OpenAI project, or create a replacement if it has been revoked. A ChatGPT subscription or session key cannot be used here."
        case 403: return "OpenAI denied access to the model list. Check this key's project permissions; a restricted key may still work for other features."
        default: return "OpenAI returned HTTP \(response.statusCode). This does not confirm an invalid key. Try again later."
        }
    }
}

enum ModelAPIProvider {
    case openAI, grok

    var url: URL {
        URL(string: self == .openAI ? "https://api.openai.com/v1/models" : "https://api.x.ai/v1/models")!
    }
}

enum ModelListError: LocalizedError {
    case missingKey, invalidResponse, emptyList
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Add an API key to load models from this provider."
        case .invalidResponse: return "The provider returned an invalid model list."
        case .emptyList: return "No models were returned for this key."
        case .http(401): return "The provider rejected this API key. Check the saved key."
        case .http(403): return "This key does not have permission to list models. You can still enter a model name."
        case .http(let status): return "Unable to load models (HTTP \(status)). Try refreshing later."
        }
    }
}

enum ProviderModelsAPI {
    static func fetch(provider: ModelAPIProvider, apiKey: String, session: URLSession = .shared) async throws -> [String] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ModelListError.missingKey }
        var request = URLRequest(url: provider.url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ModelListError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw ModelListError.http(response.statusCode) }
        struct ModelList: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        let list = try JSONDecoder().decode(ModelList.self, from: data)
        let models = Set(list.data.map(\.id).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !models.isEmpty else { throw ModelListError.emptyList }
        return models
    }
}

@MainActor final class ProviderModelList: ObservableObject {
    @Published private(set) var models: [String]?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private var requestID = UUID()

    func load(provider: ModelAPIProvider, apiKey: String, session: URLSession = .shared) async {
        let id = UUID()
        requestID = id
        models = nil
        errorMessage = nil
        isLoading = false
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isLoading = true
        defer { if requestID == id { isLoading = false } }
        do {
            try await Task.sleep(nanoseconds: 400_000_000)
            let models = try await ProviderModelsAPI.fetch(provider: provider, apiKey: apiKey, session: session)
            try Task.checkCancellation()
            guard requestID == id else { return }
            self.models = models
        } catch {
            guard !Task.isCancelled, requestID == id else { return }
            errorMessage = error.localizedDescription
        }
    }
}
