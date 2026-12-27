import AVFoundation
import CarPlay
import Combine
import Speech
import SwiftUI

/// Owns car audio independently of the phone window, including cold launches.
@MainActor
final class CarPlayConnection: ObservableObject {
    static let shared = CarPlayConnection()
    static let willConnect = Notification.Name("OSOneCarPlayWillConnect")
    @Published var isConnected = false
}

enum CarPlayTemplateNavigation {
    static func shouldPopToRoot(templateCount: Int) -> Bool {
        templateCount > 1
    }
}

@MainActor
final class CarPlaySceneDelegate: UIResponder, @preconcurrency CPTemplateApplicationSceneDelegate, CPInterfaceControllerDelegate {
    private var controller: CPInterfaceController?
    private let conversation = CarPlayConversation()
    private var launchID = UUID()
    private var voiceTemplate: CPVoiceControlTemplate?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        guard #available(iOS 26.4, *) else { return }
        NotificationCenter.default.post(name: CarPlayConnection.willConnect, object: nil)
        CarPlayConnection.shared.isConnected = true
        launchID = UUID()
        let launch = launchID
        controller = interfaceController
        interfaceController.delegate = self
        let start = CPListItem(text: "Talk to OS One", detailText: nil, image: UIImage(systemName: "mic.fill"))
        start.handler = { [weak self] _, completion in
            self?.startConversation()
            completion()
        }
        let root = CPListTemplate(title: "OS One", sections: [CPListSection(items: [start])])
        interfaceController.setRootTemplate(root, animated: false) { [weak self] success, _ in
            guard success, self?.launchID == launch else { return }
            self?.startConversation()
        }
    }

    private func startConversation() {
        guard let controller, voiceTemplate == nil else { return }
        guard AssistantProvider.current.isConfigured,
              SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioSession.sharedInstance().recordPermission == .granted else {
            showError("Before driving, open OS One on your iPhone to configure your assistant and allow microphone and speech recognition access.")
            return
        }
        let states = [("listening", "Listening", "mic.fill"), ("thinking", "Thinking", "ellipsis"), ("speaking", "Speaking", "waveform")]
        let template = CPVoiceControlTemplate(voiceControlStates: states.map {
            CPVoiceControlState(identifier: $0.0, titleVariants: [$0.1], image: UIImage(systemName: $0.2), repeats: false)
        })
        voiceTemplate = template
        conversation.onState = { [weak template] state in template?.activateVoiceControlState(withIdentifier: state) }
        conversation.onError = { [weak self] message in self?.showError(message) }
        controller.pushTemplate(template, animated: true) { [weak self] success, _ in
            guard let self, self.voiceTemplate === template else { return }
            if success { self.conversation.start() }
            else { self.voiceTemplate = nil }
        }
    }

    private func showError(_ message: String) {
        conversation.stop()
        let alert = CPAlertTemplate(titleVariants: [message], actions: [CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.controller?.dismissTemplate(animated: true) { _, _ in
                self?.popToRootIfNeeded(animated: true)
            }
        }])
        controller?.presentTemplate(alert, animated: true) { _, _ in }
    }

    /// `popToRootTemplate` fails when the root list is already showing, which is
    /// the usual state after the setup alert. CarPlay throws that failure if the
    /// caller omitted a completion handler.
    private func popToRootIfNeeded(animated: Bool) {
        guard let controller, CarPlayTemplateNavigation.shouldPopToRoot(templateCount: controller.templates.count) else { return }
        controller.popToRootTemplate(animated: animated) { _, _ in }
    }

    func templateWillDisappear(_ aTemplate: CPTemplate, animated: Bool) {
        if aTemplate === voiceTemplate {
            voiceTemplate = nil
            conversation.stop()
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        launchID = UUID()
        conversation.stop()
        // Leaving the app never silently reopens the microphone on return.
        voiceTemplate = nil
        popToRootIfNeeded(animated: false)
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        launchID = UUID()
        conversation.stop()
        controller = nil
        voiceTemplate = nil
        CarPlayConnection.shared.isConnected = false
    }
}

@MainActor
final class CarPlayConversation: NSObject, @preconcurrency AVSpeechSynthesizerDelegate, @preconcurrency AVAudioPlayerDelegate {
    var onState: ((String) -> Void)?
    var onError: ((String) -> Void)?
    private(set) var isActive = false
    private var generation = UUID()
    private let recognizer = SpeechRecognizer(requestPermissions: false, carPlay: true)
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private let history = ChatHistory()
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        synthesizer.delegate = self
        recognizer.setOnTimeoutHandler { [weak self] text in self?.submit(text) }
        recognizer.setErrorHandler { [weak self] _ in
            guard let self, self.isActive else { return }
            self.fail("Speech recognition is unavailable. Please try again when connected.")
        }
        for event in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification, AVAudioSession.mediaServicesWereResetNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { [weak self] notification in
                if notification.name == AVAudioSession.routeChangeNotification,
                   (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) != AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { return }
                if notification.name == AVAudioSession.interruptionNotification,
                   (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) != AVAudioSession.InterruptionType.began.rawValue { return }
                Task { @MainActor in
                    guard let self, self.isActive else { return }
                    self.fail("Conversation paused. Start again when you’re ready.")
                }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func start() {
        stop()
        isActive = true
        listen()
    }

    func stop() {
        isActive = false
        generation = UUID()
        recognizer.stopTranscribing()
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func listen() {
        guard isActive else { return }
        onState?("listening")
        recognizer.transcribe()
    }

    private func submit(_ text: String) {
        guard isActive else { return }
        onState?("thinking")
        history.addMessage(text, from: .user, with: "")
        let token = generation
        let completion: (Result<String, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self, self.isActive, self.generation == token else { return }
                switch result {
                case .success(let response):
                    self.history.addMessage(response, from: .openAI, with: "")
                    self.speak(response, token: token)
                case .failure:
                    self.fail("Your assistant couldn’t respond. Please try again.")
                }
            }
        }
        if AssistantProvider.current == .gateway {
            chatCompletionGateway(messageHistory: history.messages, completion: completion)
        } else {
            chatCompletionAPI(name: UserDefaults.standard.string(forKey: "name") ?? "Samantha", messageHistory: history.messages, lastLocation: nil, completion: completion)
        }
    }

    private func speak(_ text: String, token: UUID) {
        let defaults = UserDefaults.standard
        let completion: (Result<Data, Error>) -> Void = { [weak self] result in
            Task { @MainActor in
                guard let self, self.isActive, self.generation == token else { return }
                do {
                    let data = try result.get()
                    try self.activateAudio()
                    self.player = try AVAudioPlayer(data: data)
                    self.player?.delegate = self
                    self.onState?("speaking")
                    if self.player?.play() != true { self.fail("Audio playback is unavailable.") }
                } catch { self.fail("Voice playback failed. Please try again.") }
            }
        }
        if defaults.bool(forKey: "elevenLabs") {
            elevenLabsTextToSpeech(name: defaults.string(forKey: "name") ?? "Samantha", text: text) { completion($0.map { $0.audio }) }
        } else if defaults.bool(forKey: "grokVoice") {
            Task {
                do { completion(.success(try await GrokSpeechAPI.speech(text: text, voiceID: defaults.string(forKey: "grokVoiceID") ?? "eve", apiKey: defaults.string(forKey: "grokApiKey") ?? ""))) }
                catch { completion(.failure(error)) }
            }
        } else if defaults.bool(forKey: "openAIVoice") {
            openAItextToSpeechAPI(name: defaults.string(forKey: "openAIVoiceID") ?? "nova", text: text, completion: completion)
        } else {
            do {
                try activateAudio()
                onState?("speaking")
                synthesizer.speak(AVSpeechUtterance(string: sanitizeForSpeech(text)))
            } catch { fail("Audio playback is unavailable.") }
        }
    }

    private func activateAudio() throws {
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
        try AVAudioSession.sharedInstance().setActive(true)
    }

    private func fail(_ message: String) {
        guard isActive else { return }
        stop()
        onError?(message)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { listen() }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        if flag { listen() } else { fail("Audio playback failed. Please try again.") }
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { fail("Audio playback failed. Please try again.") }
}

/// Phone setup remains available when CarPlay launches before permissions are granted.
struct CarPlayPhoneView: View {
    @State private var showingSettings = false
    @State private var permissionMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "car.fill").font(.largeTitle)
            Text("OS One is connected to CarPlay").font(.headline)
            Text("Complete setup on your iPhone before driving.")
            Button("Settings") { showingSettings = true }
            Button("Enable voice access") {
                Task { @MainActor in
                    let speechAllowed = await SFSpeechRecognizer.hasAuthorizationToRecognize()
                    let microphoneAllowed = await AVAudioSession.sharedInstance().hasPermissionToRecord()
                    permissionMessage = speechAllowed && microphoneAllowed
                        ? "Voice access is ready. Choose Talk to OS One in CarPlay."
                        : "Allow microphone and speech recognition access for OS One in iPhone Settings."
                }
            }
            if let permissionMessage { Text(permissionMessage) }
        }
        .multilineTextAlignment(.center)
        .padding()
        .sheet(isPresented: $showingSettings) { SettingsView() }
    }
}
