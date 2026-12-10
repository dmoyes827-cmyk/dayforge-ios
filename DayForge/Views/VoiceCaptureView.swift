import SwiftData
import SwiftUI

struct VoiceCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: StoreManager
    @StateObject private var recorder = SpeechRecorder()
    @State private var typed = ""
    @State private var intents: [VoiceIntent] = []
    @State private var included: Set<UUID> = []
    @Query private var invoices: [Invoice]
    @Query private var clients: [Client]

    private var isRecording: Bool { recorder.state == .recording }
    private var text: String { recorder.transcript.isEmpty ? typed : recorder.transcript }

    var body: some View {
        NavigationStack {
            ZStack {
                DFBackground()
                ScrollView {
                    VStack(spacing: 18) {
                        micOrb
                        statusText
                        TextField("...or type it", text: $typed, axis: .vertical)
                            .lineLimit(2...5)
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .onChange(of: typed) { _, _ in reparse() }
                        if !text.isEmpty { Card { Text(text) } }
                        ForEach(intents) { intent in intentRow(intent) }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { recorder.stop(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(included.count)") { commit() }.disabled(included.isEmpty)
                }
            }
            .onChange(of: recorder.transcript) { _, _ in reparse() }
        }
    }

    private var micOrb: some View {
        Button {
            Haptics.thud()
            Task { await recorder.toggle() }
        } label: {
            ZStack {
                Circle().fill(theme.accent.opacity(0.18))
                    .scaleEffect(isRecording ? 1 + CGFloat(recorder.level) * 0.8 : 1)
                    .animation(.easeOut(duration: 0.12), value: recorder.level)
                PulseRings(color: theme.accent, active: isRecording).frame(width: 96, height: 96)
                Circle().fill(theme.gradient).frame(width: 96, height: 96)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                    .shadow(color: theme.accent.opacity(0.5), radius: 16, y: 8)
                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 36, weight: .bold)).foregroundStyle(theme.onAccent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 170, height: 170)
        }
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
    }

    @ViewBuilder
    private var statusText: some View {
        switch recorder.state {
        case .recording: Text("Listening... say it all, then tap stop.").foregroundStyle(.secondary)
        case .denied: Text("Microphone or speech access is off. Enable it in Settings, or type below.").foregroundStyle(.red).multilineTextAlignment(.center)
        case .unavailable: Text("Speech recognition isn't available right now. Type below instead.").foregroundStyle(.secondary).multilineTextAlignment(.center)
        case .idle:
            Text(intents.isEmpty ? "Try: \"Call Sam tomorrow 3pm, invoice Acme 450 dollars, follow up with Priya Friday\"" : "Review what I heard")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func intentRow(_ intent: VoiceIntent) -> some View {
        let on = included.contains(intent.id)
        return Button {
            Haptics.tap()
            if on { included.remove(intent.id) } else { included.insert(intent.id) }
        } label: {
            Card(padding: 12) {
                HStack(spacing: 12) {
                    Image(systemName: symbol(intent.kind)).font(.title3).foregroundStyle(theme.accent).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(intent.title).font(.body.weight(.semibold))
                        Text(detail(intent)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2)
                        .foregroundStyle(on ? theme.accent : .secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .transition(.scale.combined(with: .opacity))
    }

    private func symbol(_ kind: VoiceIntent.Kind) -> String {
        switch kind {
        case .task: return "checklist"
        case .followUp: return "person.crop.circle.badge.clock"
        case .invoice: return "doc.text.fill"
        }
    }

    private func detail(_ intent: VoiceIntent) -> String {
        var parts: [String] = [intent.kind == .task ? "Task" : intent.kind == .followUp ? "Follow-up" : "Invoice draft"]
        if let client = intent.clientName { parts.append(client) }
        if let amount = intent.amount { parts.append(amount.formatted(.currency(code: "USD"))) }
        if let due = intent.dueDate { parts.append(due.formatted(date: .abbreviated, time: .shortened)) }
        if intent.kind == .invoice && !store.isAllowed(.invoices) { parts.append("saved as a task (Business)") }
        return parts.joined(separator: " · ")
    }

    private func reparse() {
        let result = VoiceParser().parse(text)
        withAnimation(.spring) {
            intents = result
            included = Set(result.map(\.id))
        }
    }

    private func commit() {
        var count = 0
        var numbers = invoices.map(\.number)
        for intent in intents where included.contains(intent.id) {
            let clientID = intent.clientName.flatMap { name in clients.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.id }
            switch intent.kind {
            case .invoice where store.isAllowed(.invoices):
                let number = InvoiceMath.nextNumber(existing: numbers)
                numbers.append(number)
                let amount = intent.amount ?? 0
                let invoice = Invoice(number: number, clientName: intent.clientName ?? "", clientID: clientID,
                                      lines: [InvoiceLine(details: intent.title, quantity: 1, unitPrice: amount)],
                                      currencyCode: UserDefaults.standard.string(forKey: "currencyCode") ?? "USD")
                context.insert(invoice)
            case .followUp where store.isAllowed(.clientCRM):
                if let id = clientID, let client = clients.first(where: { $0.id == id }) {
                    client.nextFollowUp = intent.dueDate ?? client.nextFollowUp
                }
                context.insert(TaskItem(title: intent.title, dueDate: intent.dueDate, durationMinutes: intent.durationMinutes,
                                        priority: intent.priority, clientID: clientID, source: .voice))
            default:
                context.insert(TaskItem(title: intent.title, dueDate: intent.dueDate, durationMinutes: intent.durationMinutes,
                                        priority: intent.priority, clientID: clientID, source: .voice))
            }
            count += 1
        }
        context.insert(VoiceNote(transcript: text, itemCount: count))
        Haptics.success()
        recorder.stop()
        dismiss()
    }
}
