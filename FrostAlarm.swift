import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents
import AVFoundation
import Vision
import UserNotifications
import UIKit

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
    @State private var testAlarmID: UUID?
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
        NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 22) {
            HStack { Image(systemName: "snowflake").font(.largeTitle).foregroundStyle(.cyan); Text("FROST ALARM").font(.title.bold()); Spacer() }
            HStack { stat("Pobudki", streak(completed)); stat("Ice bath", streak(baths)) }
            if active {
                Text("CZAS WSTAĆ").font(.largeTitle.bold()).foregroundStyle(.orange)
                Button("Zrób zdjęcie wanny") { openCamera(false) }.buttonStyle(.borderedProminent).tint(.cyan)
                Button("Zatrzymanie awaryjne", role: .destructive) { emergency = true }.font(.footnote)
            }
            GroupBox("Budzik") { VStack(alignment: .leading, spacing: 12) {
                DatePicker("Godzina", selection: $date, displayedComponents: .hourAndMinute).disabled(active)
                HStack { ForEach(0..<7, id: \.self) { i in
                    let item = (["Pn","Wt","Śr","Cz","Pt","So","Nd"][i], ["2","3","4","5","6","7","1"][i])
                    Button { var s = daySet; if s.contains(item.1) { s.remove(item.1) } else { s.insert(item.1) }; days = s.sorted().joined(separator: ",") } label: { Text(item.0).font(.caption).fixedSize().frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.small).tint(daySet.contains(item.1) ? .cyan : .gray)
                }}.disabled(active)
                Picker("Dźwięk", selection: $sound) { ForEach(sounds, id: \.self) { Text(labels[$0] ?? $0).tag($0) } }.disabled(active)
                Button(player?.isPlaying == true && !active ? "Zatrzymaj odsłuch" : "Odsłuch dźwięku") { if player?.isPlaying == true { player?.stop(); player = nil } else { play(false) } }.disabled(active)
                Button("Zapisz i uzbrój budzik") { Task { await arm() } }.buttonStyle(.borderedProminent).disabled(active || busy || refs.count < 3 || daySet.isEmpty)
                Text(ids.isEmpty ? "Nie uzbrojono" : "Zapisano harmonogram — sprawdź test alarmu").font(.caption)
                Text(alarmStatus).foregroundStyle(.cyan).font(.caption)
                Button("Test alarmu systemowego za 30 sekund") { Task { await testSystemAlarm() } }.disabled(active || busy)
                Button("Anuluj alarm testowy") { if let id = testAlarmID { try? AlarmManager.shared.cancel(id: id); testAlarmID = nil; alarmStatus = "Anulowano test" } }.disabled(testAlarmID == nil)
            }}
            GroupBox("Weryfikacja offline") { VStack(alignment: .leading, spacing: 8) {
                Text("Zdjęcia wzorcowe: \(refs.count). Dodaj minimum 3, w tym po ciemku.")
                Button("Dodaj zdjęcie wzorcowe") { openCamera(true) }.disabled(active || refs.count >= 12)
                Button("Usuń wzorce", role: .destructive) { try? FileManager.default.removeItem(at: folder); refs = [] }.disabled(active || !ids.isEmpty)
                Button("Test rozpoznawania") { openCamera(false) }.disabled(active || busy || refs.count < 3)
                Text(verificationStatus).foregroundStyle(.cyan).font(.caption)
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
                }.buttonStyle(.borderedProminent).disabled(active || bathMinutes * 60 + bathSeconds == 0)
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
        }.padding() }.preferredColorScheme(.dark) }
        .onAppear { load(); checkDue(); if signedAt == 0 { Task { await reminder() } } }
        .onChange(of: phase) { _, p in if p == .active { checkDue() } }
        .fullScreenCover(isPresented: $camera, onDismiss: { if let image = pendingImage { pendingImage = nil; handle(image) } }) { Camera { image in pendingImage = image; camera = false } }
        .alert("Frost Alarm", isPresented: $showResult) { Button("OK", role: .cancel) {} } message: { Text(resultMessage) }
        .alert("Zatrzymać alarm awaryjnie?", isPresented: $emergency) { Button("Zatrzymaj", role: .destructive) { active = false; player?.stop(); UserDefaults.standard.set(today, forKey: "emergencyDay"); Task { await stopToday(); status = "Zatrzymano awaryjnie; bez streaku." } }; Button("Wróć", role: .cancel) {} }
    }
    func stat(_ label: String, _ n: Int) -> some View { VStack { Text("\(n)").font(.system(size: 42, weight: .bold)).foregroundStyle(.cyan); Text(label).font(.caption); Text("dni z rzędu").font(.caption2) }.frame(maxWidth: .infinity).padding().background(.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 16)) }
    func load() { date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date(); refs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { UIImage(contentsOfFile: $0.path).map { reducedImage($0) } } }
    func openCamera(_ ref: Bool) { guard UIImagePickerController.isSourceTypeAvailable(.camera) else { status = "Brak aparatu"; return }; referenceMode = ref; camera = true }
    func play(_ loop: Bool) { do { try AVAudioSession.sharedInstance().setCategory(.playback); try AVAudioSession.sharedInstance().setActive(true); guard let url = Bundle.main.url(forResource: sound, withExtension: "caf") else { status = "Brak pliku dźwięku"; return }; player = try AVAudioPlayer(contentsOf: url); player?.numberOfLoops = loop ? -1 : 0; player?.volume = 0.75; player?.play() } catch { status = error.localizedDescription } }
    func checkDue() { let cal = Calendar.current; guard !ids.isEmpty, daySet.contains(String(cal.component(.weekday, from: Date()))), !completed.split(separator: ",").contains(Substring(today)), UserDefaults.standard.string(forKey: "emergencyDay") != today, let due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: Date()), Date() >= due, Date().timeIntervalSince(due) < 7200 else { return }; active = true; play(true) }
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
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let f = try feature(image)
                let distances = try references.map { ref -> Float in
                    try autoreleasepool { var d: Float = 0; try f.computeDistance(&d, to: feature(ref)); return d }
                }
                guard let best = distances.min() else { throw CocoaError(.fileReadCorruptFile) }
                DispatchQueue.main.async {
                    busy = false
                    let score = String(format: "Odległość Vision: %.3f", best)
                    if best < 0.25 {
                        if active { completed = appendToday(completed); active = false; player?.stop(); Task { await stopToday() }; reportVision(score + " — pobudka zaliczona") }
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
            let alert = AlarmPresentation.Alert(title: "FROST — test", stopButton: .init(text: "Stop", textColor: .white, systemImageName: "stop.circle"))
            let attrs = AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: FrostMetadata(), tintColor: .cyan)
            let config = AlarmManager.AlarmConfiguration.alarm(schedule: .fixed(Date().addingTimeInterval(30)), attributes: attrs, sound: .default)
            let id = UUID(); _ = try await AlarmManager.shared.schedule(id: id, configuration: config); testAlarmID = id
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
        let alert = AlarmPresentation.Alert(title: "FROST — czas wstać", stopButton: .init(text: "Otwórz", textColor: .white, systemImageName: "camera"), secondaryButton: .init(text: "Zdjęcie", textColor: .cyan, systemImageName: "camera"), secondaryButtonBehavior: .custom)
        let attrs = AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: FrostMetadata(), tintColor: .cyan)
        let config = AlarmManager.AlarmConfiguration.alarm(schedule: schedule, attributes: attrs, stopIntent: FrostStop(), secondaryIntent: OpenFrost(), sound: .named(sound + ".caf"))
        let id = UUID(); _ = try await AlarmManager.shared.schedule(id: id, configuration: config); alarmIDs = id.uuidString; reportAlarm("Alarm zapisany. Przetestuj go przed nocą.")
    } catch { let e = error as NSError; reportAlarm("Błąd (\(stage)): \(e.domain), kod \(e.code). Zgoda: \(String(describing: AlarmManager.shared.authorizationState)). \(e.localizedDescription)") } }
    func stopToday() async { if emergency { UserDefaults.standard.set(today, forKey: "emergencyDay") }; for id in ids { try? AlarmManager.shared.stop(id: id) } }
    func reminder() async { signedAt = Date().timeIntervalSince1970; let center = UNUserNotificationCenter.current(); do { guard try await center.requestAuthorization(options: [.alert,.sound]) else { status = "Włącz powiadomienia w ustawieniach"; return }; center.removePendingNotificationRequests(withIdentifiers: ["sign5","sign6"]); for day in [5,6] { let c = UNMutableNotificationContent(); c.title = "Odnów Frost Alarm"; c.body = "Podpis może wygasnąć. Odnów go przed kolejną pobudką."; c.sound = .default; try await center.add(.init(identifier: "sign\(day)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(day)*86400, repeats: false))) }; status = "Przypomnienia ustawione" } catch { status = error.localizedDescription } }
}
struct Camera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.cameraCaptureMode = .photo; c.delegate = context.coordinator; return c }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate { let done: (UIImage?) -> Void; init(_ done: @escaping (UIImage?) -> Void) { self.done = done }; func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }; func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { done(info[.originalImage] as? UIImage) } }
}
