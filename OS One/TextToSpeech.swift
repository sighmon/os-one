//
//  TextToSpeech.swift
//  OS One
//
//  Created by Simon Loffler on 3/4/2023.
//

import Foundation
import AVFoundation

func elevenLabsTextToSpeech(name: String, text: String, completion: @escaping (Result<(audio: Data, timings: [WordTiming]), Error>) -> Void) {
    let text = sanitizeForSpeech(text)
    let elevenLabsApiKey = UserDefaults.standard.string(forKey: "elevenLabsApiKey") ?? ""
    let overrideVoiceID = UserDefaults.standard.string(forKey: "overrideVoiceID") ?? ""

    var body = [
        "text": text,
        "voice_settings": [
            "stability": 0.75,
            "similarity_boost": 0.75
        ]
    ] as [String: Any]

    var voice = "EXAVITQu4vr4xnSDxMaL"  // Bella (Sounds like Samantha from Her)
    if name == "KITT" {
        voice = "JyckQxHjQnwHbX2r0LJw"  // KITT from Knight Rider
    } else if name == "Mr.Robot" {
        voice = "eXLBstyxiNbZ4xNeaP6n"  // Mr.Robot from Mr.Robot
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.35,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "Elliot" {
        voice = "HsecoGZh5BmrNsPYD72I"  // Elliot from Mr.Robot
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.27,
                "similarity_boost": 0.85
            ]
        ] as [String: Any]
    } else if name == "GLaDOS" {
        voice = "uyIpLktH39lMvQZgxr0s"  // GLaDOS from Portal
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.09,
                "similarity_boost": 0.12
            ]
        ] as [String: Any]
    } else if name == "Spock" {
        voice = "D2BIZ9JrDxLJfJy2bvS7"  // Spock from Star Trek
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.75,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "The Oracle" {
        voice = "VKQUIjLDfJWnQZJBvTnz"  // The Oracle from The Matrix
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.20,
                "similarity_boost": 0.60
            ]
        ] as [String: Any]
    } else if name == "Janet" {
        voice = "iHiLXkEnyfX1eoVJeWvG"  // Janet from The Good Place
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.70,
                "similarity_boost": 0.70
            ]
        ] as [String: Any]
    } else if name == "J.A.R.V.I.S." {
        voice = "BzqEIOx7W7jh5lDytq7b"  // J.A.R.V.I.S. from Iron Man
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.75,
                "similarity_boost": 0.65
            ]
        ] as [String: Any]
    } else if name == "J.A.R.V.I.S. 2" {
        voice = "mXhKzyxcYgqJrrLSkO0D"  // J.A.R.V.I.S. from Iron Man
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.35,
                "similarity_boost": 0.90
            ]
        ] as [String: Any]
    } else if name == "Darth Vader" {
        voice = "cmArHk9HUIzliMhLTxzS"  // Darth Vader from Star Wars
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.75,
                "use_speaker_boost": true
            ]
        ] as [String: Any]
    } else if name == "Butler" {
        voice = "14u5PkxqmV3t6WU44Pdj"  // Judith Butler, American philosopher
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.44,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "Chomsky" {
        voice = "wwogi2ZAIiJMkRazlPJg"  // Noam Chomsky, American public intellectual
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.75,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "Davis" {
        voice = "1VZOQI9Uof5TrTv9BDZP"  // Angela Davis, American Marxist and feminist political activist
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.15,
                "similarity_boost": 0.95
            ]
        ] as [String: Any]
    } else if name == "Žižek" {
        voice = "ljatQiPzqDufkN5zAsfE"  // Slavoj Žižek, the Slovenian philosopher
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.20,
                "similarity_boost": 0.92
            ]
        ] as [String: Any]
    } else if name == "Murderbot" {
        voice = "CYwl7vPmbA7BRIRYUDjF"  // Kevin R. Free, being The Murderbot Diaries by Martha Wells
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.75,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "Fei-Fei Li" {
        voice = "7kKufPkt3DsYq6YNTDGq"  // Fei-Fei Li
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.90
            ]
        ] as [String: Any]
    } else if name == "Andrew Ng" {
        voice = "TEYaeB2yGjWEN2ENkczo"  // Andrew Ng
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.40,
                "similarity_boost": 0.90
            ]
        ] as [String: Any]
    } else if name == "Corinna Cortes" {
        voice = "BlzfOkuuQSLOgFpx1IA5"  // Corinna Cortes
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.40,
                "similarity_boost": 0.80
            ]
        ] as [String: Any]
    } else if name == "Andrej Karpathy" {
        voice = "D7Xote9sr8O7HHarQ1s7"  // Andrej Karpathy
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.75
            ]
        ] as [String: Any]
    } else if name == "Penny Wong" {
        voice = "Ic8uf7FVgwzPpwGSu16X"  // Penny Wong
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.20
            ]
        ] as [String: Any]
    } else if name == "Amy Remeikis" {
        voice = "lKxcAePlYqoiKbwzL19U"  // Amy Remeikis
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.70
            ]
        ] as [String: Any]
    } else if name == "Jane Caro" {
        voice = "INa8paCs2TP3Vbzi3mol"  // Jane Caro
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.19
            ]
        ] as [String: Any]
    } else if name == "Johnny Five" {
        voice = "C7R3JFuNgPAGA4Ve0Ynr"  // Johnny Five from Short Circuit
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.61,
                "similarity_boost": 0.22,
                "style": 0.46,
                "use_speaker_boost": true
            ] as [String : Any]
        ] as [String: Any]
    } else if name == "Ava" {
        voice = "TFO1qe26TWEIpmiyZfzR"  // Ava from Ex Machina
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.15,
                "style": 0.0,
                "use_speaker_boost": false
            ] as [String : Any]
        ] as [String: Any]
    } else if name == "Seb Chan" {
        voice = "URHskgjOrZ3nS7aZdPfU"  // Seb Chan from ACMI
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.75,
                "style": 0.0,
                "use_speaker_boost": false
            ] as [String : Any]
        ] as [String: Any]
    } else if name == "Moss" {
        voice = "ueXkvFUg2AcBoMIBr9sa"  // Moss from The IT Crowd
        body = [
            "text": text,
            "voice_settings": [
                "stability": 0.50,
                "similarity_boost": 0.75,
                "style": 0.30,
                "use_speaker_boost": true
            ] as [String : Any]
        ] as [String: Any]
    }

    if !overrideVoiceID.isEmpty {
        voice = overrideVoiceID
    }

    body["model_id"] = "eleven_flash_v2_5"
    let elevenLabsApi = "https://api.elevenlabs.io/v1/text-to-speech/\(voice)/with-timestamps"

    let headers = [
        "accept": "application/json",
        "xi-api-key": elevenLabsApiKey,
        "Content-Type": "application/json"
    ]

    guard let url = URL(string: elevenLabsApi) else {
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
            let responseObject = try JSONDecoder().decode(ElevenLabsTimestampResponse.self, from: data)
            guard let audioData = Data(base64Encoded: responseObject.audio_base64) else {
                completion(.failure(NSError(domain: "", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to decode ElevenLabs audio"])))
                return
            }
            let alignment = responseObject.normalized_alignment ?? responseObject.alignment
            let timings = alignment.map {
                wordTimingsFromCharacterAlignment(
                    text: text,
                    characters: $0.characters,
                    starts: $0.character_start_times_seconds,
                    ends: $0.character_end_times_seconds
                )
            } ?? []
            completion(.success((audio: audioData, timings: timings)))
        } catch {
            completion(.failure(error))
        }
    }
    task.resume()
}

struct ElevenLabsTimestampResponse: Codable {
    let audio_base64: String
    let alignment: ElevenLabsAlignment?
    let normalized_alignment: ElevenLabsAlignment?
}

struct ElevenLabsAlignment: Codable {
    let characters: [String]
    let character_start_times_seconds: [Double]
    let character_end_times_seconds: [Double]
}

func elevenLabsGetUsage(completion: @escaping (Result<Float, Error>) -> Void) {
    let elevenLabsApiKey = UserDefaults.standard.string(forKey: "elevenLabsApiKey") ?? ""
    let elevenLabsApi = "https://api.elevenlabs.io/v1/user/subscription"
    let headers = [
        "accept": "application/json",
        "xi-api-key": elevenLabsApiKey
    ]

    guard let url = URL(string: elevenLabsApi) else {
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
            let responseObject = try JSONDecoder().decode(ElevenLabsUsageResponse.self, from: data)
            let usage = Float(responseObject.character_count) / Float(responseObject.character_limit)
            print("ElevenLabs Usage: \(usage)")
            completion(.success(usage))
        } catch {
            completion(.failure(error))
        }
    }
    task.resume()
}

struct ElevenLabsUsageResponse: Codable {
    let character_count: Int
    let character_limit: Int
}

func elevenLabsGetAudioId(text: String, completion: @escaping (Result<String, Error>) -> Void) {
    let elevenLabsApiKey = UserDefaults.standard.string(forKey: "elevenLabsApiKey") ?? ""
    let elevenLabsApi = "https://api.elevenlabs.io/v1/history?page_size=666"
    let headers = [
        "accept": "application/json",
        "xi-api-key": elevenLabsApiKey
    ]

    guard let url = URL(string: elevenLabsApi) else {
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
            var matchedItemId = ""
            let responseObject = try JSONDecoder().decode(ElevenLabsHistoryResponse.self, from: data)
            for item in responseObject.history {
                if let itemText = item.text, itemText == text {
                    matchedItemId = item.history_item_id
                }
            }
            completion(.success(matchedItemId))
        } catch {
            completion(.failure(error))
        }
    }
    task.resume()
}

struct ElevenLabsHistoryResponse: Codable {
    let history: Array<ElevenLabsHistoryItem>
}

struct ElevenLabsHistoryItem: Codable {
    let history_item_id: String
    let text: String?
}

func elevenLabsGetHistoricAudio(audioId: String, completion: @escaping (Result<Data, Error>) -> Void) {
    let elevenLabsApiKey = UserDefaults.standard.string(forKey: "elevenLabsApiKey") ?? ""
    let elevenLabsApi = "https://api.elevenlabs.io/v1/history/\(audioId)/audio"

    let headers = [
        "accept": "audio/mpeg",
        "xi-api-key": elevenLabsApiKey,
        "Content-Type": "application/json"
    ]

    guard let url = URL(string: elevenLabsApi) else {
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

        completion(.success(data))
    }
    task.resume()
}

struct SpeechVoice: Identifiable, Codable, Equatable {
    let id: String
    let name: String

    static let openAI: [SpeechVoice] = [
        "alloy", "ash", "ballad", "coral", "echo", "fable", "nova",
        "onyx", "sage", "shimmer", "verse", "marin", "cedar"
    ].map { SpeechVoice(id: $0, name: $0.capitalized) }
}

enum VoiceAPIError: LocalizedError {
    case missingKey
    case http(Int)
    case invalidResponse
    case noVoices

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Add an API key to use this voice provider."
        case .http(401), .http(403): return "The voice provider rejected the API key or its permissions. Check the key in Models."
        case .http(429): return "The voice provider's rate or usage limit was reached. Try again later."
        case .http(let code): return "The voice provider returned HTTP \(code). Try again later."
        case .invalidResponse: return "The voice provider returned an invalid response."
        case .noVoices: return "No voices were returned by the provider."
        }
    }
}

enum GrokSpeechAPI {
    static func request(path: String, apiKey: String) throws -> URLRequest {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw VoiceAPIError.missingKey }
        var request = URLRequest(url: URL(string: "https://api.x.ai/v1/tts" + path)!)
        request.timeoutInterval = 60
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func voices(apiKey: String, session: URLSession = .shared) async throws -> [SpeechVoice] {
        let request = try request(path: "/voices", apiKey: apiKey)
        let (data, response) = try await session.data(for: request)
        try validateVoiceResponse(data: data, response: response)
        struct VoiceList: Decodable {
            struct Voice: Decodable {
                let voice_id: String
                let name: String
            }
            let voices: [Voice]
        }
        let result = try JSONDecoder().decode(VoiceList.self, from: data)
        var seen = Set<String>()
        let voices = result.voices.filter { !$0.voice_id.isEmpty && seen.insert($0.voice_id).inserted }
            .map { SpeechVoice(id: $0.voice_id, name: $0.name.isEmpty ? $0.voice_id : $0.name) }
        guard !voices.isEmpty else { throw VoiceAPIError.noVoices }
        return voices
    }

    static func speechRequest(text: String, voiceID: String, apiKey: String) throws -> URLRequest {
        var request = try request(path: "", apiKey: apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "text": sanitizeForSpeech(text), "voice_id": voiceID, "language": "auto",
            "output_format": ["codec": "mp3"]
        ])
        return request
    }

    static func speech(text: String, voiceID: String, apiKey: String, session: URLSession = .shared) async throws -> Data {
        let request = try speechRequest(text: text, voiceID: voiceID, apiKey: apiKey)
        let (data, response) = try await session.data(for: request)
        try validateVoiceResponse(data: data, response: response)
        guard (response as? HTTPURLResponse)?.mimeType?.hasPrefix("audio/") == true else {
            throw VoiceAPIError.invalidResponse
        }
        return data
    }
}

func validateVoiceResponse(data: Data, response: URLResponse?) throws {
    guard let response = response as? HTTPURLResponse else { throw VoiceAPIError.invalidResponse }
    guard (200..<300).contains(response.statusCode) else { throw VoiceAPIError.http(response.statusCode) }
    guard !data.isEmpty else { throw VoiceAPIError.invalidResponse }
}
