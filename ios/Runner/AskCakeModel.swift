import Foundation

#if canImport(Flutter)
import Flutter
#endif

#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(Speech) && os(iOS)
import AVFoundation
import Speech
#endif

/// Thin, model-agnostic wrapper around Apple's on-device Foundation Models.
///
/// It exposes just two primitives to Dart: free-text generation and generation
/// constrained to a small JSON schema. All routing, validation and wallet tool
/// logic lives in Dart (lib/ask_cake), so another backend (for example a
/// downloadable GGUF model) only has to provide these same two primitives.
final class AskCakeModel {
    static let shared = AskCakeModel()

    struct ModelError: Error {
        let code: String
        let message: String
    }

    private var sessions: [String: Any] = [:]
    private let lock = NSLock()

    func availability() -> [String: Any] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            var info: [String: Any] = ["contextSize": model.contextSize]
            if #available(iOS 27.0, macOS 27.0, *) {
                info["model"] = model.variant.displayName
            } else {
                info["model"] = "Apple Foundation Model"
            }
            switch model.availability {
            case .available:
                info["available"] = true
            case .unavailable(let reason):
                info["available"] = false
                switch reason {
                case .deviceNotEligible: info["reason"] = "deviceNotEligible"
                case .appleIntelligenceNotEnabled: info["reason"] = "appleIntelligenceNotEnabled"
                case .modelNotReady: info["reason"] = "modelNotReady"
                @unknown default: info["reason"] = "unknown"
                }
            @unknown default:
                info["available"] = false
                info["reason"] = "unknown"
            }
            return info
        }
        #endif
        return ["available": false, "reason": "osTooOld"]
    }

    /// - Parameter permissive: use Apple's permissive guardrails, meant for sessions that only
    ///   transform text the app supplies (answering from wallet data or docs excerpts). The default
    ///   guardrails randomly refuse ordinary wallet wording such as "back up my wallet".
    func createSession(instructions: String, permissive: Bool = false) throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = permissive
                ? SystemLanguageModel(guardrails: .permissiveContentTransformations)
                : SystemLanguageModel.default
            let session = LanguageModelSession(model: model, instructions: instructions)
            let id = UUID().uuidString
            lock.lock(); sessions[id] = session; lock.unlock()
            return id
        }
        #endif
        throw ModelError(code: "unavailable", message: "Foundation Models need iOS 26 or later")
    }

    private func storedSession(_ id: String) -> Any? {
        lock.lock(); defer { lock.unlock() }
        return sessions[id]
    }

    func disposeSession(_ id: String) {
        lock.lock(); sessions[id] = nil; lock.unlock()
    }

    /// - Parameter schema: optional `{name, properties: [{name, description?, type, values?, optional?}]}`
    ///   where type is one of string, int, bool, enum. With a schema the reply is a JSON object string.
    func respond(sessionId: String, prompt: String, schema: [String: Any]?) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard let session = storedSession(sessionId) as? LanguageModelSession else {
                throw ModelError(code: "noSession", message: "Unknown session")
            }
            let options = GenerationOptions(temperature: 0)
            do {
                if let schema {
                    let generationSchema = try Self.makeSchema(schema)
                    let response = try await session.respond(to: prompt, schema: generationSchema, options: options)
                    return response.content.jsonString
                }
                return try await session.respond(to: prompt, options: options).content
            } catch let error as ModelError {
                throw error
            } catch {
                throw Self.map(error)
            }
        }
        #endif
        throw ModelError(code: "unavailable", message: "Foundation Models need iOS 26 or later")
    }

    #if canImport(Flutter)
    /// Registers the `com.cake_wallet/ask_cake` method channel.
    static func register(messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.cake_wallet/ask_cake", binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            let args = call.arguments as? [String: Any] ?? [:]
            switch call.method {
            case "availability":
                result(shared.availability())
            case "createSession":
                do {
                    result(try shared.createSession(
                        instructions: args["instructions"] as? String ?? "",
                        permissive: args["permissive"] as? Bool ?? false))
                }
                catch let error as ModelError { result(FlutterError(code: error.code, message: error.message, details: nil)) }
                catch { result(FlutterError(code: "generation", message: nil, details: nil)) }
            case "disposeSession":
                shared.disposeSession(args["sessionId"] as? String ?? "")
                result(nil)
            case "respond":
                Task {
                    let outcome: Any?
                    do {
                        outcome = try await shared.respond(
                            sessionId: args["sessionId"] as? String ?? "",
                            prompt: args["prompt"] as? String ?? "",
                            schema: args["schema"] as? [String: Any])
                    } catch let error as ModelError {
                        outcome = FlutterError(code: error.code, message: error.message, details: nil)
                    } catch {
                        outcome = FlutterError(code: "generation", message: nil, details: nil)
                    }
                    DispatchQueue.main.async { result(outcome) }
                }
            case "routerLoad":
                let loadPath = args["path"] as? String
                Task.detached(priority: .userInitiated) {
                    var info: [String: Any] = ["loaded": false, "reason": "osTooOld"]
                    if #available(iOS 18.0, *) { info = await AskCakeRouterModel.shared.load(path: loadPath) }
                    DispatchQueue.main.async { result(info) }
                }
            case "routerGenerate":
                Task {
                    var outcome: Any? = FlutterError(code: "unavailable", message: nil, details: nil)
                    if #available(iOS 18.0, *) {
                        do {
                            outcome = try await AskCakeRouterModel.shared.generate(
                                ids: args["ids"] as? [Int] ?? [],
                                stops: Set(args["stops"] as? [Int] ?? []),
                                maxNew: args["maxNew"] as? Int ?? 80)
                        } catch { outcome = FlutterError(code: "generation", message: String(describing: type(of: error)), details: nil) }
                    }
                    DispatchQueue.main.async { result(outcome) }
                }
            case "speechStart":
                AskCakeSpeech.shared.start(
                    onText: { text, final in
                        DispatchQueue.main.async { channel.invokeMethod("speechText", arguments: ["text": text, "final": final]) }
                    },
                    onEnd: { reason in
                        DispatchQueue.main.async { channel.invokeMethod("speechEnded", arguments: ["reason": reason as Any]) }
                    },
                    completion: { problem in
                        DispatchQueue.main.async { result(["started": problem == nil, "reason": problem as Any]) }
                    })
            case "speechStop":
                AskCakeSpeech.shared.stop()
                result(nil)
            case "routerUnload":
                if #available(iOS 18.0, *) { AskCakeRouterModel.shared.unload() }
                result(nil)
            case "benchStart":
                #if DEBUG
                if #available(iOS 18.0, *) { result(AskCakeBench.shared.start()) } else { result(false) }
                #else
                result(false)
                #endif
            case "benchStatus":
                #if DEBUG
                if #available(iOS 18.0, *) { result(AskCakeBench.shared.snapshot()) } else { result(["running": false, "status": "needs iOS 18", "lines": []]) }
                #else
                result(["running": false, "status": "unavailable", "lines": []])
                #endif
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }
    #endif

    #if canImport(FoundationModels)
    @available(iOS 26.0, macOS 26.0, *)
    private static func makeSchema(_ spec: [String: Any]) throws -> GenerationSchema {
        let name = spec["name"] as? String ?? "Output"
        let properties = (spec["properties"] as? [[String: Any]] ?? []).map { property -> DynamicGenerationSchema.Property in
            let propertyName = property["name"] as? String ?? "value"
            let schema: DynamicGenerationSchema
            switch property["type"] as? String {
            case "int": schema = DynamicGenerationSchema(type: Int.self)
            case "bool": schema = DynamicGenerationSchema(type: Bool.self)
            case "enum":
                schema = DynamicGenerationSchema(name: "\(name)_\(propertyName)", anyOf: property["values"] as? [String] ?? [])
            default: schema = DynamicGenerationSchema(type: String.self)
            }
            return DynamicGenerationSchema.Property(
                name: propertyName,
                description: property["description"] as? String,
                schema: schema,
                isOptional: property["optional"] as? Bool ?? false)
        }
        return try GenerationSchema(root: DynamicGenerationSchema(name: name, properties: properties), dependencies: [])
    }

    @available(iOS 26.0, macOS 26.0, *)
    private static func map(_ error: Error) -> ModelError {
        // Framework error descriptions can echo prompt content; only pass a category on.
        let description = String(describing: error).lowercased()
        if description.contains("unsafe") || description.contains("sensitive") || description.contains("guardrail") || description.contains("refus") {
            return ModelError(code: "guardrail", message: "Blocked by the on-device model's content guardrails")
        }
        if description.contains("context") {
            return ModelError(code: "context", message: "Conversation too long for the model")
        }
        return ModelError(code: "generation", message: String(describing: type(of: error)))
    }
    #endif
}

#if canImport(CoreML)
import CoreML
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Developer-only router benchmark. Reads models, pre-tokenised test inputs and a job list from
/// Documents/askcake_bench (copied there with devicectl), runs each job and writes one result file per job.
/// Scoring happens on the Mac from those files, so the phone only produces raw model outputs and timings.
@available(iOS 18.0, *)
final class AskCakeBench {
    static let shared = AskCakeBench()
    private let lock = NSLock()
    private var running = false
    private var status = "idle"
    private var lines: [String] = []

    private var dir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("askcake_bench")
    }

    func snapshot() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return ["running": running, "status": status, "lines": lines]
    }

    private func set(_ text: String) { lock.lock(); status = text; lock.unlock() }
    private func add(_ text: String) { lock.lock(); lines.append(text); lock.unlock() }

    func start() -> Bool {
        lock.lock()
        if running { lock.unlock(); return false }
        running = true; lines = []; status = "starting"
        lock.unlock()
        Task.detached(priority: .userInitiated) {
            await self.runAll()
            self.lock.withLock { self.running = false; self.status = "done" }
        }
        return true
    }

    private static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    private static func deviceName() -> String {
        var sys = utsname(); uname(&sys)
        let machine = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        return machine + " iOS " + ProcessInfo.processInfo.operatingSystemVersionString
    }

    private func json(_ name: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func runAll() async {
        guard let jobs = json("jobs.json")?["jobs"] as? [[String: Any]] else { add("no jobs.json in Documents/askcake_bench"); return }
        for job in jobs {
            let kind = job["kind"] as? String ?? ""
            let name = job["model"] as? String ?? kind
            let units = job["units"] as? String ?? "all"
            let label = (job["label"] as? String) ?? "\(name)-\(units)"
            let limit = job["limit"] as? Int ?? Int.max
            let sets = job["sets"] as? [String]
            set("\(label): loading")
            let baseline = Self.memoryMB()
            var out: [String: Any] = ["model": name, "kind": kind, "units": units, "device": Self.deviceName(), "baseline_mb": baseline]
            do {
                var results: [[String: Any]] = []
                var peak = baseline
                if kind == "afm" {
                    out["afm"] = AskCakeModel.shared.availability()
                    results = try await runAfm(label: label, limit: limit, sets: sets)
                    peak = max(peak, Self.memoryMB())
                } else {
                    #if canImport(CoreML)
                    guard let inputs = json("\(kind)_inputs.json"), var cases = inputs["cases"] as? [[String: Any]] else { throw AskCakeModel.ModelError(code: "inputs", message: "missing inputs") }
                    if let sets { cases = cases.filter { c in sets.contains { (c["k"] as? String ?? "").hasPrefix($0 + ":") } } }
                    let config = MLModelConfiguration()
                    switch units {
                    case "cpuOnly": config.computeUnits = .cpuOnly
                    case "cpuAndGPU": config.computeUnits = .cpuAndGPU
                    case "cpuAndNeuralEngine": config.computeUnits = .cpuAndNeuralEngine
                    default: config.computeUnits = .all
                    }
                    let t0 = Date()
                    let compiled = try await MLModel.compileModel(at: dir.appendingPathComponent("\(name).mlpackage"))
                    out["compile_ms"] = Int(Date().timeIntervalSince(t0) * 1000)
                    let t1 = Date()
                    let model = try MLModel(contentsOf: compiled, configuration: config)
                    out["load_ms"] = Int(Date().timeIntervalSince(t1) * 1000)
                    out["loaded_mb"] = Self.memoryMB()
                    let n = inputs["n"] as? Int ?? 128
                    let pad = Int32(inputs["pad"] as? Int ?? 0)
                    let stops = Set((inputs["stops"] as? [Int] ?? []).map { Int32($0) })
                    let maxNew = inputs["max_new"] as? Int ?? 80
                    let ids = try MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .int32)
                    let att = try MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .int32)
                    let pos = try MLMultiArray(shape: [1], dataType: .int32)
                    let idp = ids.dataPointer.bindMemory(to: Int32.self, capacity: n)
                    let atp = att.dataPointer.bindMemory(to: Int32.self, capacity: n)
                    for (index, c) in cases.prefix(limit).enumerated() {
                        let tokens = (c["ids"] as? [Int] ?? []).map { Int32($0) }
                        for i in 0..<n { idp[i] = i < tokens.count ? tokens[i] : pad; atp[i] = i < tokens.count ? 1 : 0 }
                        let started = Date()
                        var row: [String: Any] = ["k": c["k"] as? String ?? ""]
                        if kind == "enc" {
                            let o = try await model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["ids": MLFeatureValue(multiArray: ids), "att": MLFeatureValue(multiArray: att)]))
                            let picks = o.featureValue(for: "picks")!.multiArrayValue!
                            let tags = o.featureValue(for: "tags")!.multiArrayValue!
                            row["picks"] = (0..<picks.count).map { picks[$0].intValue }
                            row["conf"] = o.featureValue(for: "conf")!.multiArrayValue![0].doubleValue
                            row["tags"] = (0..<min(tokens.count, tags.count)).map { tags[$0].intValue }
                        } else {
                            var length = tokens.count
                            var generated: [Int] = []
                            var passes = 0
                            while generated.count < maxNew && length < n {
                                pos[0] = NSNumber(value: Int32(length - 1))
                                let o = try await model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["ids": MLFeatureValue(multiArray: ids), "pos": MLFeatureValue(multiArray: pos)]))
                                let next = o.featureValue(for: "next")!.multiArrayValue![0].int32Value
                                passes += 1
                                if stops.contains(next) { break }
                                generated.append(Int(next)); idp[length] = next; length += 1
                            }
                            row["gen"] = generated
                            row["passes"] = passes
                        }
                        row["ms"] = Date().timeIntervalSince(started) * 1000
                        results.append(row)
                        if index % 8 == 0 { peak = max(peak, Self.memoryMB()); set("\(label): \(index + 1)/\(min(limit, cases.count))") }
                    }
                    peak = max(peak, Self.memoryMB())
                    #endif
                }
                out["results"] = results
                out["memory_mb"] = peak - baseline
                out["peak_mb"] = peak
                out["thermal"] = ProcessInfo.processInfo.thermalState.rawValue
                let times = results.compactMap { $0["ms"] as? Double }.sorted()
                add("\(label): \(results.count) routes, median \(times.isEmpty ? 0 : Int(times[times.count / 2])) ms, +\(Int(peak - baseline)) MB")
            } catch {
                out["error"] = String(describing: error)
                add("\(label): FAILED \(String(describing: error).prefix(160))")
            }
            if let data = try? JSONSerialization.data(withJSONObject: out) {
                try? data.write(to: dir.appendingPathComponent("result-\(label).json"))
            }
        }
    }

    /// Apple's on-device model on the same cases: pick a capability from the fixed list, then fill its inputs.
    private func runAfm(label: String, limit: Int, sets: [String]?) async throws -> [[String: Any]] {
        guard let spec = json("afm_inputs.json"), var cases = spec["cases"] as? [[String: Any]] else { throw AskCakeModel.ModelError(code: "inputs", message: "missing afm_inputs.json") }
        if let sets { cases = cases.filter { c in sets.contains { (c["k"] as? String ?? "").hasPrefix($0 + ":") } } }
        let instructions = spec["instructions"] as? String ?? ""
        let choice = spec["choice"] as? [String: Any]
        let slotSchemas = spec["slots"] as? [String: [String: Any]] ?? [:]
        var results: [[String: Any]] = []
        for (index, c) in cases.prefix(limit).enumerated() {
            let started = Date()
            var row: [String: Any] = ["k": c["k"] as? String ?? ""]
            var parsed: [String: Any] = [:]
            do {
                let session = try AskCakeModel.shared.createSession(instructions: instructions)
                defer { AskCakeModel.shared.disposeSession(session) }
                var tool = ""
                for turn in c["turns"] as? [String] ?? [] {
                    let raw = try await AskCakeModel.shared.respond(sessionId: session, prompt: "User: \(turn)\nPick the capability.", schema: choice)
                    tool = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])?["tool"] as? String ?? ""
                }
                parsed["tool"] = tool
                if let schema = slotSchemas[tool], c["need_slots"] as? Bool == true {
                    let raw = try await AskCakeModel.shared.respond(sessionId: session, prompt: "Fill in the inputs from what the user wrote. Leave out anything they did not give.", schema: schema)
                    if let slots = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] { for (k, v) in slots { parsed[k] = v } }
                }
            } catch let error as AskCakeModel.ModelError {
                row["error"] = error.code
            } catch {
                row["error"] = "generation"
            }
            row["label"] = parsed
            row["ms"] = Date().timeIntervalSince(started) * 1000
            results.append(row)
            if index % 4 == 0 { set("\(label): \(index + 1)/\(min(limit, cases.count))") }
        }
        return results
    }
}

/// The fine-tuned router model (SmolLM2-360M, Core ML). The model package is downloaded by the app on
/// first use (or copied into Documents/askcake_bench by a developer); it is compiled once and the
/// compiled copy is kept in Application Support.
/// Supports Multifunction ANE-native KV-cache (`prefill` [1, N] + `decode` [1, 1] with zero-copy KV
/// handoff), legacy stateless [1, N], and stateful `MLState` packages.
///
/// Loading for the Neural Engine takes a few seconds on first launch, so the model is first loaded
/// for the CPU, which is quick, and used as is; the Neural Engine copy loads in the background and
/// takes over when it is ready.
@available(iOS 18.0, *)
final class AskCakeRouterModel {
    static let shared = AskCakeRouterModel()
    static let packageName = "smollm2-360m-anekv-p6"

    #if canImport(CoreML)
    private var model: MLModel?
    private var decodeModel: MLModel?
    private var isStateful = false
    private var seqLen = 192
    #endif
    private var generation = 0
    private var fastReady = false
    private let lock = NSLock()

    private init() {
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.unload()
        }
        #endif
    }

    func unload() {
        #if canImport(CoreML)
        lock.lock(); model = nil; decodeModel = nil; generation += 1; fastReady = false; isStateful = false; lock.unlock()
        #endif
    }

    /// Whether the Neural Engine copy has taken over from the CPU copy.
    var isFast: Bool { lock.lock(); defer { lock.unlock() }; return fastReady }

    private static func inspect(_ loaded: MLModel) -> (stateful: Bool, seqLen: Int) {
        let desc = loaded.modelDescription
        let stateful = !desc.stateDescriptionsByName.isEmpty
        if stateful,
           let maskShape = desc.inputDescriptionsByName["causalMask"]?.multiArrayConstraint?.shape,
           maskShape.count >= 4, maskShape[3].intValue > 1 {
            return (true, maskShape[3].intValue)
        }
        if let idShape = desc.inputDescriptionsByName["ids"]?.multiArrayConstraint?.shape,
           idShape.count >= 2, idShape[1].intValue > 1 {
            return (false, idShape[1].intValue)
        }
        return (stateful, stateful ? 256 : 192)
    }

    private static func loadMultifunction(compiled: URL, units: MLComputeUnits) async -> (primary: MLModel, decode: MLModel)? {
        let prefillCfg = MLModelConfiguration()
        prefillCfg.computeUnits = units
        prefillCfg.functionName = "prefill"
        let decodeCfg = MLModelConfiguration()
        decodeCfg.computeUnits = units
        decodeCfg.functionName = "decode"
        guard let pre = try? await MLModel.load(contentsOf: compiled, configuration: prefillCfg),
              let dec = try? await MLModel.load(contentsOf: compiled, configuration: decodeCfg) else {
            return nil
        }
        return (pre, dec)
    }

    private static func loadSingle(compiled: URL, units: MLComputeUnits) async throws -> MLModel {
        let cfg = MLModelConfiguration()
        cfg.computeUnits = units
        return try await MLModel.load(contentsOf: compiled, configuration: cfg)
    }

    func load(path: String?) async -> [String: Any] {
        #if canImport(CoreML)
        let (existing, existingDec, curLen, curState) = lock.withLock { (model, decodeModel, seqLen, isStateful) }
        if existing != nil {
            return ["loaded": true, "loadMs": 0, "cached": true, "seqLen": curLen, "stateful": curState, "multifunction": existingDec != nil]
        }
        let fm = FileManager.default
        let package = path.map { URL(fileURLWithPath: $0) } ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("askcake_bench/\(Self.packageName).mlpackage")
        guard fm.fileExists(atPath: package.path) else { return ["loaded": false, "reason": "modelMissing"] }
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("askcake")
        let cacheTag = "\(package.deletingLastPathComponent().lastPathComponent)-\(package.deletingPathExtension().lastPathComponent)"
        let compiled = support.appendingPathComponent("\(cacheTag).mlmodelc")
        let started = Date()
        var compiledNow = false
        do {
            // Recompile when the package's weights are newer than the cached
            // compiled model, so a replaced router is picked up.
            let weights = package.appendingPathComponent("Data/com.apple.CoreML/weights/weight.bin")
            let modified: (URL) -> Date? = { (try? fm.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }
            if let source = modified(weights), let cache = modified(compiled), source > cache {
                try? fm.removeItem(at: compiled)
            }
            if !fm.fileExists(atPath: compiled.path) {
                guard fm.fileExists(atPath: package.path) else { return ["loaded": false, "reason": "modelMissing"] }
                let temporary = try await MLModel.compileModel(at: package)
                try fm.createDirectory(at: support, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: compiled.path) {
                    try fm.moveItem(at: temporary, to: compiled)
                } else {
                    try? fm.removeItem(at: temporary)
                }
                compiledNow = true
            }
            // Multifunction ANE KV-cache packages (prefill + decode) load directly onto the
            // Neural Engine: Core ML's CPU BNNS kernel mis-evaluates grouped 6-bit LUTs, and
            // loading directly avoids double RAM usage and returns in ~220 ms once cached.
            let multiUnits: MLComputeUnits = {
                #if targetEnvironment(simulator)
                return .all
                #else
                return .cpuAndNeuralEngine
                #endif
            }()
            if let multiPair = await Self.loadMultifunction(compiled: compiled, units: multiUnits) {
                let meta = Self.inspect(multiPair.primary)
                lock.withLock {
                    model = multiPair.primary; decodeModel = multiPair.decode
                    isStateful = meta.stateful; seqLen = meta.seqLen
                    fastReady = true
                    generation += 1
                }
                return [
                    "loaded": true,
                    "loadMs": Int(Date().timeIntervalSince(started) * 1000),
                    "compiled": compiledNow,
                    "seqLen": meta.seqLen,
                    "stateful": meta.stateful,
                    "multifunction": true,
                ]
            }

            // Legacy single-function packages (stateless or MLState): quick CPU warm-start,
            // then swap in the fast Neural Engine copy in the background.
            let quick = try await Self.loadSingle(compiled: compiled, units: .cpuOnly)
            let meta = Self.inspect(quick)
            let mine = lock.withLock { () -> Int in
                model = quick; decodeModel = nil
                isStateful = meta.stateful; seqLen = meta.seqLen
                generation += 1
                return generation
            }
            Task.detached(priority: .medium) { [weak self] in
                let fastUnits: MLComputeUnits = meta.stateful ? .cpuAndNeuralEngine : .all
                guard let fast = try? await Self.loadSingle(compiled: compiled, units: fastUnits), let self else { return }
                self.lock.withLock {
                    if self.generation == mine {
                        self.model = fast
                        self.decodeModel = nil
                        self.fastReady = true
                    }
                }
            }
            return [
                "loaded": true,
                "loadMs": Int(Date().timeIntervalSince(started) * 1000),
                "compiled": compiledNow,
                "seqLen": meta.seqLen,
                "stateful": meta.stateful,
                "multifunction": false,
            ]
        } catch {
            return ["loaded": false, "reason": "loadFailed", "detail": String(describing: error).prefix(200).description]
        }
        #else
        return ["loaded": false, "reason": "unsupportedPlatform"]
        #endif
    }

    /// The generated token ids and, when the model reports it, the probability it gave each one.
    func generate(ids: [Int], stops: Set<Int>, maxNew: Int) async throws -> [String: Any] {
        #if canImport(CoreML)
        let (loaded, loadedDecode, stateful, n) = lock.withLock { (model, decodeModel, isStateful, seqLen) }
        guard let loaded, !ids.isEmpty, ids.count < n else {
            throw AskCakeModel.ModelError(code: "router", message: "not loaded or prompt too long")
        }
        var generated: [Int] = []
        var confidence: [Double] = []

        if let decode = loadedDecode {
            // Multifunction ANE-native KV-cache: single prefill [1, N] + zero-copy [1, 1] decode passes.
            let prefillIds = try MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .int32)
            let prefillPos = try MLMultiArray(shape: [1], dataType: .int32)
            let pPtr = prefillIds.dataPointer.bindMemory(to: Int32.self, capacity: n)
            for i in 0..<n { pPtr[i] = i < ids.count ? Int32(ids[i]) : 0 }
            prefillPos[0] = NSNumber(value: Int32(ids.count - 1))
            let preOut = try await loaded.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "ids": MLFeatureValue(multiArray: prefillIds),
                "pos": MLFeatureValue(multiArray: prefillPos),
            ]))
            var next = Int(preOut.featureValue(for: "next")!.multiArrayValue![0].int32Value)
            var conf = preOut.featureValue(for: "conf")?.multiArrayValue?[0].doubleValue ?? 1.0
            var kVal = preOut.featureValue(for: "kOut")!
            var vVal = preOut.featureValue(for: "vOut")!
            var pastLen = ids.count

            let tokArr = try MLMultiArray(shape: [1, 1], dataType: .int32)
            let tokPtr = tokArr.dataPointer.bindMemory(to: Int32.self, capacity: 1)
            let dPos = try MLMultiArray(shape: [1], dataType: .int32)
            let dPosPtr = dPos.dataPointer.bindMemory(to: Int32.self, capacity: 1)
            let cMask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: n)], dataType: .float16)
            let cMaskPtr = cMask.dataPointer.bindMemory(to: Float16.self, capacity: n)
            let uMask = try MLMultiArray(shape: [1, 1, NSNumber(value: n), 1], dataType: .float16)
            let uMaskPtr = uMask.dataPointer.bindMemory(to: Float16.self, capacity: n)
            for i in 0..<n {
                cMaskPtr[i] = (i < pastLen) ? Float16(0.0) : Float16(-1e4)
                uMaskPtr[i] = Float16(0.0)
            }
            var prevUpdateIdx = -1

            while generated.count < maxNew && pastLen < n {
                if stops.contains(next) { break }
                generated.append(next)
                confidence.append(conf)
                if generated.count >= maxNew || pastLen + 1 >= n { break }

                tokPtr[0] = Int32(next)
                dPosPtr[0] = Int32(pastLen)
                cMaskPtr[pastLen] = Float16(0.0)
                if prevUpdateIdx >= 0 { uMaskPtr[prevUpdateIdx] = Float16(0.0) }
                uMaskPtr[pastLen] = Float16(1.0)
                prevUpdateIdx = pastLen

                let decOut = try await decode.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                    "inputIds": MLFeatureValue(multiArray: tokArr),
                    "causalMask": MLFeatureValue(multiArray: cMask),
                    "pos": MLFeatureValue(multiArray: dPos),
                    "updateMask": MLFeatureValue(multiArray: uMask),
                    "kCache": kVal,
                    "vCache": vVal,
                ]))
                next = Int(decOut.featureValue(for: "next")!.multiArrayValue![0].int32Value)
                conf = decOut.featureValue(for: "conf")?.multiArrayValue?[0].doubleValue ?? 1.0
                kVal = decOut.featureValue(for: "kOut")!
                vVal = decOut.featureValue(for: "vOut")!
                pastLen += 1
            }
        } else if !stateful {
            let input = try MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .int32)
            let position = try MLMultiArray(shape: [1], dataType: .int32)
            let pointer = input.dataPointer.bindMemory(to: Int32.self, capacity: n)
            for i in 0..<n { pointer[i] = i < ids.count ? Int32(ids[i]) : 0 }
            var count = ids.count
            while generated.count < maxNew && count < n {
                position[0] = NSNumber(value: Int32(count - 1))
                let output = try await loaded.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                    "ids": MLFeatureValue(multiArray: input), "pos": MLFeatureValue(multiArray: position),
                ]))
                let next = Int(output.featureValue(for: "next")!.multiArrayValue![0].int32Value)
                if stops.contains(next) { break }
                if let conf = output.featureValue(for: "conf")?.multiArrayValue { confidence.append(conf[0].doubleValue) }
                generated.append(next); pointer[count] = Int32(next); count += 1
            }
        } else {
            let state = loaded.makeState()
            func step(_ tokens: [Int], pastLen: Int) async throws -> (Int, Double) {
                let q = tokens.count
                let arr = try MLMultiArray(shape: [1, NSNumber(value: q)], dataType: .int32)
                let ptr = arr.dataPointer.bindMemory(to: Int32.self, capacity: q)
                for i in 0..<q { ptr[i] = Int32(tokens[i]) }
                let mask = try MLMultiArray(shape: [1, 1, NSNumber(value: q), NSNumber(value: n)], dataType: .float16)
                let mptr = mask.dataPointer.bindMemory(to: Float16.self, capacity: q * n)
                for r in 0..<q {
                    let cutoff = pastLen + r
                    let rowBase = r * n
                    for c in 0..<n {
                        mptr[rowBase + c] = (c <= cutoff) ? Float16(0.0) : Float16(-1e4)
                    }
                }
                let pos = try MLMultiArray(shape: [1], dataType: .int32)
                pos[0] = NSNumber(value: Int32(pastLen))
                let out = try await loaded.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                    "inputIds": MLFeatureValue(multiArray: arr),
                    "causalMask": MLFeatureValue(multiArray: mask),
                    "pos": MLFeatureValue(multiArray: pos),
                ]), using: state)
                let next = Int(out.featureValue(for: "next")!.multiArrayValue![0].int32Value)
                let conf = out.featureValue(for: "conf")?.multiArrayValue?[0].doubleValue ?? 1.0
                return (next, conf)
            }
            var (next, conf) = try await step(ids, pastLen: 0)
            var pastLen = ids.count
            while generated.count < maxNew && pastLen < n {
                if stops.contains(next) { break }
                generated.append(next)
                confidence.append(conf)
                if generated.count >= maxNew || pastLen + 1 >= n { break }
                (next, conf) = try await step([next], pastLen: pastLen)
                pastLen += 1
            }
        }
        return ["ids": generated, "conf": confidence, "fast": isFast]
        #else
        throw AskCakeModel.ModelError(code: "unavailable", message: "Core ML missing")
        #endif
    }
}

/// Voice input for the chat, using the system's speech recognition.
///
/// Recognition is required to run on the device: if this phone or language has
/// no on-device recogniser, voice input is reported as unavailable instead of
/// sending audio to Apple. Listening stops by itself after a short silence.
final class AskCakeSpeech {
    static let shared = AskCakeSpeech()

    #if canImport(Speech) && os(iOS)
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var onEnd: ((String?) -> Void)?
    private var sessionGen = 0
    #endif

    func start(onText: @escaping (String, Bool) -> Void, onEnd: @escaping (String?) -> Void,
               completion: @escaping (String?) -> Void) {
        #if canImport(Speech) && os(iOS)
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return completion("speechDenied") }
            AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                guard allowed else { return completion("microphoneDenied") }
                DispatchQueue.main.async { completion(self.begin(onText: onText, onEnd: onEnd)) }
            }
        }
        #else
        completion("unsupportedPlatform")
        #endif
    }

    #if canImport(Speech) && os(iOS)
    /// Returns nil once listening, or the reason it could not start.
    private func begin(onText: @escaping (String, Bool) -> Void, onEnd: @escaping (String?) -> Void) -> String? {
        finish(reason: nil, notify: false)
        sessionGen += 1
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else { return "recognizerUnavailable" }
        guard recognizer.supportsOnDeviceRecognition else { return "onDeviceUnavailable" }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            self.request = request
            self.onEnd = onEnd
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 && format.channelCount > 0 else {
                finish(reason: nil, notify: false)
                return "audioFailed"
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let result {
                    onText(result.bestTranscription.formattedString, result.isFinal)
                    DispatchQueue.main.async { self?.restartSilenceTimer() }
                }
                if error != nil || result?.isFinal == true {
                    // An error before any words means the recogniser could not run here at all.
                    let reason = (error != nil && result == nil) ? "recognitionFailed" : nil
                    DispatchQueue.main.async { self?.finish(reason: reason, notify: true) }
                }
            }
            restartSilenceTimer(after: 6)
            return nil
        } catch {
            finish(reason: nil, notify: false)
            return "audioFailed"
        }
    }

    /// A second and a half without a new word ends the turn (six before the first word).
    /// The chat sends the message at that point.
    private func restartSilenceTimer(after seconds: TimeInterval = 1.5) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.stop() }
    }

    private func finish(reason: String?, notify: Bool) {
        silence?.invalidate(); silence = nil
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request?.endAudio(); request = nil
        task?.cancel(); task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let ended = onEnd; onEnd = nil
        if notify { ended?(reason) }
    }
    #endif

    func stop() {
        #if canImport(Speech) && os(iOS)
        // Let the recogniser deliver what it has: stop feeding audio and wait for its final result.
        silence?.invalidate(); silence = nil
        guard engine.isRunning else { return finish(reason: nil, notify: true) }
        let mine = sessionGen
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.sessionGen == mine else { return }
            self.finish(reason: nil, notify: true)
        }
        #endif
    }
}
