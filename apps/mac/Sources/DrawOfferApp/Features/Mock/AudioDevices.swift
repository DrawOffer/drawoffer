import AudioToolbox
@preconcurrency import AVFoundation
import CoreAudio
import DrawOfferCore

/// 这台 Mac 上的麦克风和扬声器。没有单独选过时跟随系统默认设备；选过的只在这次打开应用期间有效，设备拔掉后回到系统默认。
struct AudioDevice: Identifiable, Equatable {
    enum Direction { case input, output }
    /// 设备的唯一编号（CoreAudio UID）
    let id: String
    let name: String
    fileprivate let object: AudioObjectID

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return (value?.takeRetainedValue() as String?)?.nonEmptyValue
    }
    private init?(object: AudioObjectID) {
        guard let id = Self.text(object, kAudioDevicePropertyDeviceUID), let name = Self.text(object, kAudioObjectPropertyName) else { return nil }
        self.id = id; self.name = name; self.object = object
    }

    static func list(_ direction: Direction) -> [AudioDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var devices = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &objects) == noErr else { return [] }
        return objects.compactMap { object in
            var streams = address(kAudioDevicePropertyStreams, direction == .input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput), bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(object, &streams, 0, nil, &bytes) == noErr, bytes > 0, let device = AudioDevice(object: object) else { return nil }
            // 录音时系统替应用临时拼出来的设备，不给用户选
            return device.id.hasPrefix("CADefaultDevice") || device.name.hasPrefix("CADefaultDevice") ? nil : device
        }
    }

    static func system(_ direction: Direction) -> AudioDevice? {
        var address = address(direction == .input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
        var object = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &object) == noErr, object != kAudioObjectUnknown else { return nil }
        return AudioDevice(object: object)
    }
}

/// 面试用哪只麦克风、从哪个扬声器出声。
@MainActor enum AudioRoute {
    static var input: String?
    static var output: String?

    /// 用户选过、现在还连着、并且不是系统默认的那个设备
    static func chosen(_ direction: AudioDevice.Direction) -> AudioDevice? {
        guard let id = direction == .input ? input : output, id != AudioDevice.system(direction)?.id else { return nil }
        return AudioDevice.list(direction).first { $0.id == id }
    }

    /// 让录音引擎用选好的麦克风，返回它的录音格式；没有可用的麦克风时为 nil。必须在装采集回调之前调用。
    static func prepare(_ engine: AVAudioEngine) -> AVAudioFormat? {
        let node = engine.inputNode
        var format = node.outputFormat(forBus: 0)
        if let device = chosen(.input), let unit = node.audioUnit {
            var object = device.object
            if AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &object, UInt32(MemoryLayout<AudioObjectID>.size)) == noErr {
                // 换设备后输出端还留着原设备的采样率，采集要按新设备自己的格式
                format = node.inputFormat(forBus: 0)
            }
        }
        return format.sampleRate > 0 && format.channelCount > 0 ? format : nil
    }
}

/// 设备检查的试听（Web `useSpeakerTest`）：语音只取一次并留着反复用，点图标是暂停、继续或重播。准备题目期间就开始取，到检查设备时可以马上播放。
@MainActor @Observable
final class SpeakerTest: NSObject, AVAudioPlayerDelegate {
    enum State { case idle, loading, playing, paused, played, failed }
    private(set) var state: State = .idle
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var request: Task<Void, Never>?
    /// 语音取到后是否要马上播放；只是提前取的时候为 false
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var load: (() async throws -> Data)?

    func prepare(_ load: @escaping () async throws -> Data) {
        self.load = load
        fetch()
    }
    private func fetch() {
        guard player == nil, request == nil, let load else { return }
        request = Task { [weak self] in
            do {
                let data = try await load()
                guard !Task.isCancelled, let self else { return }
                self.request = nil
                let player = try AVAudioPlayer(data: data)
                player.delegate = self
                player.currentDevice = AudioRoute.chosen(.output)?.id
                self.player = player
                if self.wanted { self.run() }
            } catch { if !Task.isCancelled { self?.fail() } }
        }
    }
    private func run() { if player?.play() == true { state = .playing } else { fail() } }
    /// 取不到或放不出来：丢掉这段，下次点击重新取；还没轮到播放时不提示
    private func fail() {
        discard()
        if wanted { state = .failed }
        wanted = false
    }
    private func discard() { request?.cancel(); request = nil; player?.stop(); player = nil }

    func play() {
        wanted = true
        if player != nil { run() } else { state = .loading; fetch() }
    }
    func toggle() {
        switch state {
        case .loading: return
        case .playing: player?.pause(); state = .paused
        default: play()
        }
    }
    /// 离开检查设备：停止播放，取到一半的也不再播
    func stop() { wanted = false; discard(); state = .idle }

    /// 换扬声器后用新设备从头放一遍
    func select(_ id: String) {
        AudioRoute.output = id
        if let player {
            player.stop()
            player.currentDevice = AudioRoute.chosen(.output)?.id
            player.currentTime = 0
        }
        play()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in if self.state == .playing { self.state = .played } }
    }
}
