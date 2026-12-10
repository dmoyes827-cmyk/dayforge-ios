import SwiftData
import SwiftUI

struct InvoicesView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var store: StoreManager
    @Query(sort: \Invoice.issueDate, order: .reverse) private var invoices: [Invoice]
    @State private var editing: Invoice?

    private var outstanding: Double { invoices.filter { $0.status == .sent }.reduce(0) { $0 + $1.total } }
    private var paid: Double { invoices.filter { $0.status == .paid }.reduce(0) { $0 + $1.total } }
    private var currency: String { invoices.first?.currencyCode ?? "USD" }

    var body: some View {
        NavigationStack {
            ZStack {
                DFBackground()
                if !store.isAllowed(.invoices) {
                    LockedView(feature: .invoices)
                } else if invoices.isEmpty {
                    EmptyState(symbol: "doc.text.fill", title: "Get paid faster",
                               message: "Create a polished invoice in under a minute, export it as a PDF and track who has paid.",
                               actionTitle: "Create invoice") { editing = newInvoice() }
                } else {
                    List {
                        HStack(spacing: 12) {
                            StatTile(title: "Outstanding", value: outstanding.formatted(.currency(code: currency)), tint: .orange)
                            StatTile(title: "Paid", value: paid.formatted(.currency(code: currency)), tint: .green)
                        }
                        .cardRowBackground()
                        ForEach(invoices) { invoice in
                            Button { editing = invoice } label: { InvoiceRow(invoice: invoice) }
                                .buttonStyle(.plain)
                                .cardRowBackground()
                                .swipeActions {
                                    Button(role: .destructive) { context.delete(invoice) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Invoices")
            .toolbar {
                if store.isAllowed(.invoices) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Haptics.tap(); editing = newInvoice() } label: { Image(systemName: "plus.circle.fill") }
                            .accessibilityLabel("New invoice")
                    }
                }
            }
            .sheet(item: $editing) { invoice in InvoiceEditorView(invoice: invoice) }
        }
    }

    private func newInvoice() -> Invoice {
        let invoice = Invoice(number: InvoiceMath.nextNumber(existing: invoices.map(\.number)), clientName: "",
                              currencyCode: UserDefaults.standard.string(forKey: "currencyCode") ?? "USD")
        invoice.lines = [InvoiceLine()]
        invoice.taxRatePercent = UserDefaults.standard.double(forKey: "defaultTaxRate")
        context.insert(invoice)
        return invoice
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var tint: Color

    var body: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(value).font(.title3.weight(.heavy)).foregroundStyle(tint).minimumScaleFactor(0.6).lineLimit(1)
            }
        }
    }
}

struct StatusPill: View {
    var invoice: Invoice

    var body: some View {
        let (text, color): (String, Color) = invoice.isOverdue ? ("Overdue", .red) :
            invoice.status == .paid ? ("Paid", .green) : invoice.status == .sent ? ("Sent", .orange) : ("Draft", .gray)
        Text(text).font(.caption2.weight(.heavy)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule()).foregroundStyle(color)
    }
}

struct InvoiceRow: View {
    var invoice: Invoice

    var body: some View {
        Card(padding: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(invoice.clientName.isEmpty ? "No client" : invoice.clientName).font(.body.weight(.semibold))
                    Text("\(invoice.number) · due \(invoice.dueDate.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(invoice.total.formatted(.currency(code: invoice.currencyCode))).font(.body.weight(.bold))
                    StatusPill(invoice: invoice)
                }
            }
        }
    }
}

struct InvoiceEditorView: View {
    @Bindable var invoice: Invoice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.presentPaywall) private var presentPaywall
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \Client.name) private var clients: [Client]
    @State private var lines: [InvoiceLine] = []
    @State private var pdfURL: URL?
    @State private var pdfError = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Client") {
                    TextField("Client name", text: $invoice.clientName)
                    if !clients.isEmpty {
                        Menu("Pick from clients") {
                            ForEach(clients) { client in
                                Button(client.displayName) { invoice.clientName = client.name; invoice.clientID = client.id }
                            }
                        }
                    }
                }
                Section("Details") {
                    TextField("Number", text: $invoice.number)
                    DatePicker("Due", selection: $invoice.dueDate, displayedComponents: .date)
                    Picker("Status", selection: Binding(get: { invoice.status }, set: { invoice.status = $0 })) {
                        ForEach(InvoiceStatus.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Line items") {
                    ForEach($lines) { $line in
                        VStack(alignment: .leading) {
                            TextField("Description", text: $line.details)
                            HStack {
                                TextField("Qty", value: $line.quantity, format: .number).keyboardType(.decimalPad).frame(width: 60)
                                Text("×").foregroundStyle(.secondary)
                                TextField("Price", value: $line.unitPrice, format: .number).keyboardType(.decimalPad)
                                Spacer()
                                Text(line.amount.formatted(.currency(code: invoice.currencyCode))).font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    .onDelete { lines.remove(atOffsets: $0) }
                    Button { lines.append(InvoiceLine()) } label: { Label("Add line", systemImage: "plus") }
                }
                Section {
                    HStack { Text("Tax %"); Spacer(); TextField("0", value: $invoice.taxRatePercent, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80) }
                    LabeledContent("Subtotal", value: InvoiceMath.subtotal(lines).formatted(.currency(code: invoice.currencyCode)))
                    LabeledContent("Total", value: InvoiceMath.total(lines, taxRatePercent: invoice.taxRatePercent).formatted(.currency(code: invoice.currencyCode)))
                        .font(.headline)
                }
                Section {
                    if store.isAllowed(.pdfExport) {
                        if let pdfURL {
                            ShareLink(item: pdfURL) { Label("Share PDF", systemImage: "square.and.arrow.up") }
                        } else {
                            Button { exportPDF() } label: { Label("Create PDF", systemImage: "arrow.down.doc.fill") }
                        }
                    } else {
                        Button { presentPaywall(.pdfExport) } label: { Label("Export PDF", systemImage: "lock.fill") }
                    }
                }
            }
            .navigationTitle(invoice.number)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { save(); dismiss() } } }
            .alert("Couldn't create the PDF", isPresented: $pdfError) { Button("OK", role: .cancel) {} }
            .onAppear { lines = invoice.lines }
            .onChange(of: lines) { _, _ in pdfURL = nil }
        }
    }

    private func save() { invoice.lines = lines }

    private func exportPDF() {
        save()
        do {
            pdfURL = try InvoicePDF.render(invoice, businessName: settings.businessName,
                                           businessDetails: settings.businessDetails, template: settings.invoiceTemplate)
            Haptics.success()
        } catch { pdfError = true }
    }
}
