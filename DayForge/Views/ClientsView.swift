import SwiftData
import SwiftUI

struct ClientsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: StoreManager
    @Query(sort: \Client.name) private var clients: [Client]
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ZStack {
                DFBackground()
                if !store.isAllowed(.clientCRM) {
                    LockedView(feature: .clientCRM)
                } else if clients.isEmpty {
                    EmptyState(symbol: "person.2.fill", title: "Your clients live here",
                               message: "Add a client and set how often to check in. DayForge nudges you before they go cold.",
                               actionTitle: "Add a client") { showAdd = true }
                } else {
                    List {
                        ForEach(clients) { client in
                            NavigationLink { ClientDetailView(client: client) } label: { ClientRow(client: client) }
                                .cardRowBackground()
                                .swipeActions {
                                    Button(role: .destructive) { context.delete(client) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Clients")
            .toolbar {
                if store.isAllowed(.clientCRM) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Haptics.tap(); showAdd = true } label: { Image(systemName: "plus.circle.fill") }
                            .accessibilityLabel("Add client")
                    }
                }
            }
            .sheet(isPresented: $showAdd) { AddClientView() }
        }
    }
}

struct Avatar: View {
    var name: String
    var size: CGFloat = 44
    @Environment(\.theme) private var theme

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.45, weight: .heavy, design: .rounded))
            .foregroundStyle(theme.onAccent)
            .frame(width: size, height: size)
            .background(theme.gradient, in: Circle())
            .accessibilityHidden(true)
    }
}

struct ClientRow: View {
    var client: Client
    @Environment(\.theme) private var theme
    @State private var bellRung = false

    var body: some View {
        Card(padding: 12) {
            HStack(spacing: 12) {
                Avatar(name: client.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(client.displayName).font(.body.weight(.semibold))
                    if let next = client.nextFollowUp {
                        Text(client.isFollowUpDue() ? "Follow-up due" : "Next: \(next.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(client.isFollowUpDue() ? .red : .secondary)
                    }
                }
                Spacer()
                if client.isFollowUpDue() {
                    Image(systemName: "bell.badge.fill").foregroundStyle(.red)
                        .symbolEffect(.bounce, value: bellRung)
                        .onAppear { bellRung = true }
                }
            }
        }
    }
}

struct ClientDetailView: View {
    @Bindable var client: Client
    @Environment(\.modelContext) private var context
    @Query private var invoices: [Invoice]

    private var clientInvoices: [Invoice] { invoices.filter { $0.clientID == client.id } }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Avatar(name: client.name, size: 56)
                    VStack(alignment: .leading) {
                        Text(client.name).font(.title3.weight(.bold))
                        if !client.company.isEmpty { Text(client.company).foregroundStyle(.secondary) }
                    }
                }
            }
            Section("Contact") {
                TextField("Name", text: $client.name)
                TextField("Company", text: $client.company)
                TextField("Email", text: $client.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("Phone", text: $client.phone).keyboardType(.phonePad)
                if let url = URL(string: "tel:\(client.phone.filter { $0.isNumber || $0 == "+" })"), !client.phone.isEmpty {
                    Link(destination: url) { Label("Call", systemImage: "phone.fill") }
                }
                if !client.email.isEmpty, let url = URL(string: "mailto:\(client.email)") {
                    Link(destination: url) { Label("Email", systemImage: "envelope.fill") }
                }
            }
            Section("Follow-ups") {
                Stepper("Check in every \(client.followUpEveryDays) days", value: $client.followUpEveryDays, in: 1...180)
                if let last = client.lastContacted {
                    LabeledContent("Last contacted", value: last.formatted(date: .abbreviated, time: .omitted))
                }
                if let next = client.nextFollowUp {
                    LabeledContent("Next follow-up", value: next.formatted(date: .abbreviated, time: .omitted))
                }
                Button {
                    Haptics.success()
                    withAnimation { client.logContact() }
                } label: { Label("Log contact now", systemImage: "checkmark.circle.fill") }
            }
            if !clientInvoices.isEmpty {
                Section("Invoices") {
                    ForEach(clientInvoices) { invoice in
                        LabeledContent(invoice.number, value: invoice.total.formatted(.currency(code: invoice.currencyCode)))
                    }
                }
            }
            Section("Notes") {
                TextField("Notes", text: $client.notes, axis: .vertical).lineLimit(2...8)
            }
        }
        .navigationTitle(client.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AddClientView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var company = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var days = 14

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Company", text: $company)
                TextField("Email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("Phone", text: $phone).keyboardType(.phonePad)
                Stepper("Check in every \(days) days", value: $days, in: 1...180)
            }
            .navigationTitle("New client")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        context.insert(Client(name: name, company: company, email: email, phone: phone, followUpEveryDays: days))
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
