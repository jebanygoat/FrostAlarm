import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents
import AVFoundation
import Vision
import UserNotifications
import UIKit
import Combine

struct FrostMetadata: AlarmMetadata {}
struct OpenFrost: LiveActivityIntent {
    static var title: LocalizedStringResource = "Otwórz Frost"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}
struct FrostStop: LiveActivityIntent {
    static var title: LocalizedStringResource = "Otwórz zadanie"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult { .result() }
}
@main struct FrostApp: App { var body: some Scene { WindowGroup { FrostView() } } }

private struct FrostCardStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            configuration.label.font(.headline.weight(.semibold)).foregroundStyle(.white)
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.075, green: 0.12, blue: 0.19)))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}
private struct FrostPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .foregroundStyle(enabled ? Color(red: 0.03, green: 0.12, blue: 0.19) : .white.opacity(0.4))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 15).fill(enabled ? Color(red: 0.43, green: 0.85, blue: 0.98) : Color.gray.opacity(0.15)))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct FrostView: View {
    @AppStorage("hour") var hour = 6
    @AppStorage("minute") var minute = 0
    @AppStorage("sound") var sound = "Siren"
    @AppStorage("days") var days = "1,2,3,4,5,6,7"
    @AppStorage("completed") var completed = ""
    @AppStorage("baths") var baths = ""
    @AppStorage("bathHistory") var bathHistory = ""
    @State private var bathMinutes = 0
    @State private var bathSeconds = 30
    @AppStorage("alarmIDs") var alarmIDs = ""
    @AppStorage("signedAt") var signedAt = 0.0
    @State private var date = Date()
    @State private var refs: [UIImage] = []
    @State private var camera = false
    @State private var pendingImage: UIImage?
    @State private var resultMessage = ""
    @State private var showResult = false
    @State private var verificationStatus = ""
    @State private var alarmStatus = ""
    @AppStorage("testAlarmUUID") private var testAlarmUUID = ""
    @AppStorage("testDueAt") private var testDueAt = 0.0
    @AppStorage("visionThresholdV6") private var visionThreshold = 1.5
    @State private var lastDistance: Double?
    @State private var activeTest = false
    private var testAlarmID: UUID? { UUID(uuidString: testAlarmUUID) }
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var referenceMode = false
    @State private var status = ""
    @State private var player: AVAudioPlayer?
    @State private var busy = false
    @State private var active = false
    @State private var emergency = false
    @Environment(\.scenePhase) var phase
    let sounds = ["Siren", "Buzzer", "Glitch", "Pulse", "Metal"]
    let labels = ["Siren":"Syrena", "Buzzer":"Brzęczyk", "Glitch":"Cyfrowy chaos", "Pulse":"Puls alarmowy", "Metal":"Metaliczny zgrzyt"]
    var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("References") }
    var ids: [UUID] { alarmIDs.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
    var daySet: Set<String> { Set(days.split(separator: ",").map(String.init)) }
    func key(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: d) }
    var today: String { key(Date()) }
    func streak(_ values: String) -> Int {
        let set = Set(values.split(separator: ",").map(String.init)); let cal = Calendar.current
        var d = cal.startOfDay(for: Date()); if !set.contains(key(d)) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0; while set.contains(key(d)) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }; return n
    }
    func appendToday(_ values: String) -> String { Set(values.split(separator: ",").map(String.init)).union([today]).sorted().joined(separator: ",") }
    var body: some View {
        NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "snowflake").font(.system(size: 26, weight: .semibold)).foregroundStyle(.cyan)
                    .frame(width: 50, height: 50).background(.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 3) {
                    Text("FROST").font(.system(size: 28, weight: .heavy, design: .rounded)).tracking(3)
                    Text("MORNING RITUAL").font(.caption2.weight(.medium)).tracking(2).foregroundStyle(.secondary)
                }
                Spacer()
                Text("v0.7").font(.caption2.monospaced()).foregroundStyle(.secondary)
            }
            if active {
                Text(activeTest ? "TEST — ZRÓB ZDJĘCIE" : "CZAS WSTAĆ").font(.largeTitle.bold()).foregroundStyle(.orange)
                Button("Zrób zdjęcie wanny") { openCamera(false) }.buttonStyle(FrostPrimary()).tint(.cyan)
                Button("Zatrzymanie awaryjne", role: .destructive) { emergency = true }.font(.footnote)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("GODZINA POBUDKI").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(.cyan)
                    Spacer()
                    Image(systemName: ids.isEmpty ? "alarm" : "checkmark.shield.fill").foregroundStyle(.cyan)
                }
                Text(String(format: "%02d:%02d", hour, minute)).font(.system(size: 64, weight: .light, design: .rounded)).monospacedDigit()
                Label(ids.isEmpty ? "Nie uzbrojono" : "Harmonogram zapisany", systemImage: ids.isEmpty ? "circle" : "checkmark.circle.fill").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(red: 0.10, green: 0.29, blue: 0.40), Color(red: 0.065, green: 0.11, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.cyan.opacity(0.20), lineWidth: 1))
            HStack { stat("Pobudki", streak(completed)); stat("Ice bath", streak(baths)) }
            GroupBox("Budzik") { VStack(alignment: .leading, spacing: 12) {
                DatePicker("Godzina", selection: $date, displayedComponents: .hourAndMinute).disabled(active)
                HStack(spacing: 5) { ForEach(0..<7, id: \.self) { i in
                    let item = (["Pn","Wt","Śr","Cz","Pt","So","Nd"][i], ["2","3","4","5","6","7","1"][i])
                    Button { var s = daySet; if s.contains(item.1) { s.remove(item.1) } else { s.insert(item.1) }; days = s.sorted().joined(separator: ",") } label: { Text(item.0).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).frame(height: 40).foregroundStyle(daySet.contains(item.1) ? Color.cyan : Color.secondary).background(daySet.contains(item.1) ? Color.cyan.opacity(0.16) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain)
                }}.disabled(active)
                Picker("Dźwięk", selection: $sound) { ForEach(sounds, id: \.self) { Text(labels[$0] ?? $0).tag($0) } }.disabled(active)
                Button(player?.isPlaying == true && !active ? "Zatrzymaj odsłuch" : "Odsłuch dźwięku") { if player?.isPlaying == true { player?.stop(); player = nil } else { play(false) } }.disabled(active)
                Button("Zapisz i uzbrój budzik") { Task { await arm() } }.buttonStyle(FrostPrimary()).disabled(active || busy || refs.count < 3 || daySet.isEmpty)
                Text(ids.isEmpty ? "Nie uzbrojono" : "Zapisano harmonogram — sprawdź test alarmu").font(.caption)
                Text(alarmStatus).foregroundStyle(.cyan).font(.caption)
                Text("Głośność: Ustawienia iOS → Dźwięki i haptyka → Dzwonek i alerty. Wyłącz Zmieniaj przyciskami. System nadal pozwala zatrzymać alarm; nie zalicza to pobudki.").font(.caption)
                Button("Test alarmu systemowego za 30 sekund") { Task { await testSystemAlarm() } }.disabled(active || busy || refs.count < 3)
                Button("Anuluj alarm testowy") { if let id = testAlarmID { try? AlarmManager.shared.cancel(id: id); testAlarmUUID = ""; testDueAt = 0; alarmStatus = "Anulowano test" } }.disabled(testAlarmID == nil || active)
            }}
            GroupBox("Weryfikacja offline") { VStack(alignment: .leading, spacing: 8) {
                Text("Zdjęcia wzorcowe: \(refs.count). Dodaj minimum 3, w tym po ciemku.")
                Button("Dodaj zdjęcie wzorcowe") { openCamera(true) }.disabled(active || refs.count >= 12)
                Button("Usuń wzorce", role: .destructive) { try? FileManager.default.removeItem(at: folder); refs = [] }.disabled(active || !ids.isEmpty)
                Button("Test rozpoznawania") { openCamera(false) }.disabled(active || busy || refs.count < 3)
                Text(verificationStatus).foregroundStyle(.cyan).font(.caption)
                Text("Tolerancja zdjęcia: \(visionThreshold, specifier: "%.2f")").font(.caption)
                Slider(value: $visionThreshold, in: 0.25...2.0, step: 0.05).disabled(active || busy)
                Text("Domyślnie wysoka tolerancja (1,50). Wyższa wartość zwiększa ryzyko akceptacji innych przedmiotów. Sprawdź zdjęcie wanny oraz zdjęcie innego przedmiotu.").font(.caption)
                if let distance = lastDistance, !active {
                    Button("Dopasuj próg do ostatniego zdjęcia") {
                        visionThreshold = min(2.0, max(0.25, distance + 0.1))
                        verificationStatus = "Próg zmieniony. Sprawdź także zdjęcie innego przedmiotu."
                    }.disabled(busy)
                }
                if completed.split(separator: ",").contains(Substring(today)) {
                    Button("Potwierdzam dzisiejszą kąpiel") { baths = appendToday(baths) }.disabled(baths.split(separator: ",").contains(Substring(today)))
                }
                Text("Zdjęcie potwierdza dotarcie, nie wejście do wody. Kąpiel rejestrujesz osobno.").font(.caption)
            }}
            GroupBox("Historia ice bath") { VStack(alignment: .leading, spacing: 10) {
                Text("Zapisz rzeczywisty czas po wyjściu z wody. Nie jest to cel do pobicia.").font(.caption)
                Stepper("Minuty: \(bathMinutes)", value: $bathMinutes, in: 0...59)
                Stepper("Sekundy: \(bathSeconds)", value: $bathSeconds, in: 0...59)
                Button("Zapisz czas kąpieli") {
                    let duration = bathMinutes * 60 + bathSeconds
                    guard duration > 0 else { return }
                    let entry = "\(ISO8601DateFormatter().string(from: Date()))|\(duration)"
                    bathHistory = ([entry] + bathHistory.split(separator: "\n").map(String.init)).joined(separator: "\n")
                    baths = appendToday(baths)
                    status = "Zapisano czas kąpieli"
                }.buttonStyle(FrostPrimary()).disabled(active || bathMinutes * 60 + bathSeconds == 0)
                ForEach(Array(bathHistory.split(separator: "\n").enumerated()), id: \.offset) { _, entry in
                    let parts = entry.split(separator: "|")
                    if parts.count == 2, let duration = Int(parts[1]), let when = ISO8601DateFormatter().date(from: String(parts[0])) {
                        HStack { Text(when.formatted(date: .abbreviated, time: .shortened)); Spacer(); Text(String(format: "%d:%02d", duration / 60, duration % 60)).monospacedDigit() }.font(.subheadline)
                    }
                }
            }}
            GroupBox("Podpis aplikacji") { VStack(alignment: .leading, spacing: 8) {
                Text(signedAt == 0 ? "Ustaw datę po instalacji" : "Szacowane wygaśnięcie: \(Date(timeIntervalSince1970: signedAt + 7*86400).formatted(date: .abbreviated, time: .shortened))")
                Button("Właśnie odnowiłem podpis") { Task { await reminder() } }
                Text("Przypomnienia po 5 i 6 dniach; nie odczytują rzeczywistej daty profilu.").font(.caption)
            }}
            Text(status).foregroundStyle(.cyan).font(.footnote)
        }.padding(.horizontal, 16).padding(.vertical, 16) }
            .background(Color(red: 0.025, green: 0.045, blue: 0.085).ignoresSafeArea())
            .groupBoxStyle(FrostCardStyle()).tint(.cyan).preferredColorScheme(.dark) }
        .onAppear { load(); checkDue(); if signedAt == 0 { Task { await reminder() } } }
        .onChange(of: phase) { _, p in if p == .active { checkDue() } }
        .onReceive(ticker) { _ in if phase == .active { checkDue() } }
        .fullScreenCover(isPresented: $camera, onDismiss: { if let image = pendingImage { pendingImage = nil; handle(image) } }) { Camera { image in pendingImage = image; camera = false } }
        .alert("Frost Alarm", isPresented: $showResult) { Button("OK", role: .cancel) {} } message: { Text(resultMessage) }
        .alert("Zatrzymać alarm awaryjnie?", isPresented: $emergency) { Button("Zatrzymaj", role: .destructive) { let wasTest = activeTest; active = false; activeTest = false; player?.stop(); if wasTest { clearTest() } else { UserDefaults.standard.set(today, forKey: "emergencyDay"); Task { await stopToday() } }; status = "Zatrzymano awaryjnie; bez streaku." }; Button("Wróć", role: .cancel) {} }
    }
    func stat(_ label: String, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: label == "Pobudki" ? "alarm.fill" : "drop.fill").font(.title3).foregroundStyle(.cyan)
            Text("\(n)").font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).font(.subheadline.weight(.semibold))
            Text("dni z rzędu").font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.075, green: 0.12, blue: 0.19)))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
    func load() { date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date(); refs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { UIImage(contentsOfFile: $0.path).map { reducedImage($0) } } }
    func openCamera(_ ref: Bool) { guard UIImagePickerController.isSourceTypeAvailable(.camera) else { status = "Brak aparatu"; return }; referenceMode = ref; camera = true }
    func play(_ loop: Bool) { do { try AVAudioSession.sharedInstance().setCategory(.playback); try AVAudioSession.sharedInstance().setActive(true); guard let url = Bundle.main.url(forResource: sound, withExtension: "caf") else { status = "Brak pliku dźwięku"; return }; player = try AVAudioPlayer(contentsOf: url); player?.numberOfLoops = loop ? -1 : 0; player?.volume = 0.75; player?.play() } catch { status = error.localizedDescription } }
    func clearTest() { if let id = testAlarmID { try? AlarmManager.shared.stop(id: id); try? AlarmManager.shared.cancel(id: id) }; testAlarmUUID = ""; testDueAt = 0 }
    func checkDue() { guard !active else { return }; let now = Date().timeIntervalSince1970
        if testDueAt > 0, now >= testDueAt, now - testDueAt < 600, testAlarmID != nil { activeTest = true; active = true; play(true); return }
        if testDueAt > 0, now - testDueAt >= 600 { clearTest() }
        let cal = Calendar.current; guard !ids.isEmpty, daySet.contains(String(cal.component(.weekday, from: Date()))), !completed.split(separator: ",").contains(Substring(today)), UserDefaults.standard.string(forKey: "emergencyDay") != today, let due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: Date()), Date() >= due, Date().timeIntervalSince(due) < 7200 else { return }; active = true; play(true) }
    func reportAlarm(_ message: String) { alarmStatus = message; status = message; resultMessage = message; showResult = true }
    func reportVision(_ message: String) { verificationStatus = message; status = message; resultMessage = message; showResult = true }
    func reducedImage(_ image: UIImage) -> UIImage {
        let scale = min(1, 768 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let reduced = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return reduced
    }
    func feature(_ image: UIImage) throws -> VNFeaturePrintObservation {
        let reduced = reducedImage(image)
        let r = VNGenerateImageFeaturePrintRequest()
        guard let cg = reduced.cgImage else { throw CocoaError(.fileReadCorruptFile) }
        try VNImageRequestHandler(cgImage: cg).perform([r])
        guard let result = r.results?.first as? VNFeaturePrintObservation else { throw CocoaError(.fileReadCorruptFile) }; return result
    }
    func handle(_ image: UIImage) {
        if referenceMode { do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); guard let data = image.jpegData(compressionQuality: 0.8) else { throw CocoaError(.fileReadCorruptFile) }; try data.write(to: folder.appendingPathComponent(UUID().uuidString + ".jpg")); refs.append(reducedImage(image)); verificationStatus = "Dodano wzorzec" } catch { reportVision(error.localizedDescription) }; return }
        busy = true; verificationStatus = "Analizuję zdjęcie…"
        let references = refs
        let threshold = visionThreshold
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let f = try feature(image)
                let distances = try references.map { ref -> Float in
                    try autoreleasepool { var d: Float = 0; try f.computeDistance(&d, to: feature(ref)); return d }
                }
                guard let best = distances.min() else { throw CocoaError(.fileReadCorruptFile) }
                DispatchQueue.main.async {
                    busy = false
                    lastDistance = Double(best)
                    let score = String(format: "Odległość Vision: %.3f / próg %.2f", Double(best), threshold)
                    if Double(best) <= threshold {
                        if active { let wasTest = activeTest; active = false; activeTest = false; player?.stop(); if wasTest { clearTest(); reportVision(score + " — test alarmu zaliczony (bez streaku)") } else { completed = appendToday(completed); Task { await stopToday() }; reportVision(score + " — pobudka zaliczona") } }
                        else { reportVision(score + " — test zaliczony") }
                    } else { reportVision(score + " — brak zgodności, spróbuj ponownie") }
                }
            } catch { DispatchQueue.main.async { busy = false; reportVision("Błąd rozpoznawania: " + error.localizedDescription) } }
        }
    }
    func testSystemAlarm() async {
        busy = true; defer { busy = false }
        do {
            guard let description = Bundle.main.object(forInfoDictionaryKey: "NSAlarmKitUsageDescription") as? String, !description.isEmpty else { reportAlarm("Brak opisu uprawnienia w Info.plist"); return }
            if AlarmManager.shared.authorizationState != .authorized {
                guard try await AlarmManager.shared.requestAuthorization() == .authorized else { reportAlarm("Brak zgody na alarmy w ustawieniach iOS"); return }
            }
            if let id = testAlarmID { try? AlarmManager.shared.cancel(id: id) }
            let alert = AlarmPresentation.Alert(title: "FROST — test", stopButton: .init(text: "Stop", textColor: .white, systemImageName: "stop.circle"), secondaryButton: .init(text: "Zdjęcie", textColor: .cyan, systemImageName: "camera"), secondaryButtonBehavior: .custom)
            let attrs = AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: FrostMetadata(), tintColor: .cyan)
            let due = Date().addingTimeInterval(30)
            let config = AlarmManager.AlarmConfiguration.alarm(schedule: .fixed(due), attributes: attrs, stopIntent: FrostStop(), secondaryIntent: OpenFrost(), sound: .named(sound + ".caf"))
            let id = UUID(); _ = try await AlarmManager.shared.schedule(id: id, configuration: config); testAlarmUUID = id.uuidString; testDueAt = due.timeIntervalSince1970
            reportAlarm("Test zapisany. Zablokuj ekran. Alarm powinien zadzwonić za 30 sekund.")
        } catch { let e = error as NSError; reportAlarm("Test systemowy: \(e.domain), kod \(e.code). Zgoda: \(String(describing: AlarmManager.shared.authorizationState)). \(e.localizedDescription)") }
    }
    func arm() async { busy = true; defer { busy = false }; var stage = "uprawnienia"; do {
        guard let description = Bundle.main.object(forInfoDictionaryKey: "NSAlarmKitUsageDescription") as? String, !description.isEmpty else { reportAlarm("Brak NSAlarmKitUsageDescription w Info.plist."); return }
        let authorization = AlarmManager.shared.authorizationState
        if authorization != .authorized { guard try await AlarmManager.shared.requestAuthorization() == .authorized else { reportAlarm("Brak zgody na alarmy. Sprawdź Ustawienia iPhone’a → Aplikacje → FrostAlarm."); return } }
        stage = "planowanie alarmu"
        for id in ids { try? AlarmManager.shared.cancel(id: id) }; alarmIDs = ""
        let cal = Calendar.current; hour = cal.component(.hour, from: date); minute = cal.component(.minute, from: date)
        let weekdays: [Locale.Weekday] = [.sunday,.monday,.tuesday,.wednesday,.thursday,.friday,.saturday]
        let selected = weekdays.enumerated().filter { daySet.contains(String($0.offset + 1)) }.map { $0.element }
        let schedule = Alarm.Schedule.relative(.init(time: .init(hour: hour, minute: minute), repeats: .weekly(selected)))
        let alert = AlarmPresentation.Alert(title: "FROST — czas wstać", stopButton: .init(text: "Stop", textColor: .white, systemImageName: "stop.circle"), secondaryButton: .init(text: "Zdjęcie", textColor: .cyan, systemImageName: "camera"), secondaryButtonBehavior: .custom)
        let attrs = AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: FrostMetadata(), tintColor: .cyan)
        let config = AlarmManager.AlarmConfiguration.alarm(schedule: schedule, attributes: attrs, stopIntent: FrostStop(), secondaryIntent: OpenFrost(), sound: .named(sound + ".caf"))
        let id = UUID(); _ = try await AlarmManager.shared.schedule(id: id, configuration: config); alarmIDs = id.uuidString; reportAlarm("Alarm zapisany. Przetestuj go przed nocą.")
    } catch { let e = error as NSError; reportAlarm("Błąd (\(stage)): \(e.domain), kod \(e.code). Zgoda: \(String(describing: AlarmManager.shared.authorizationState)). \(e.localizedDescription)") } }
    func stopToday() async { for id in ids { try? AlarmManager.shared.stop(id: id) } }
    func reminder() async { signedAt = Date().timeIntervalSince1970; let center = UNUserNotificationCenter.current(); do { guard try await center.requestAuthorization(options: [.alert,.sound]) else { status = "Włącz powiadomienia w ustawieniach"; return }; center.removePendingNotificationRequests(withIdentifiers: ["sign5","sign6"]); for day in [5,6] { let c = UNMutableNotificationContent(); c.title = "Odnów Frost Alarm"; c.body = "Podpis może wygasnąć. Odnów go przed kolejną pobudką."; c.sound = .default; try await center.add(.init(identifier: "sign\(day)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(day)*86400, repeats: false))) }; status = "Przypomnienia ustawione" } catch { status = error.localizedDescription } }
}
struct Camera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.cameraCaptureMode = .photo; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate { let done: (UIImage?) -> Void; init(_ done: @escaping (UIImage?) -> Void) { self.done = done }; func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }; func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { done(info[.originalImage] as? UIImage) } }
}
