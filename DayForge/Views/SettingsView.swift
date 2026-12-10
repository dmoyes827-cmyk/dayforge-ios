import SwiftUI

struct SettingsView: View {
    @Environment(\.presentPaywall) private var presentPaywall
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.theme) private var theme

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { presentPaywall(nil) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "flame.fill").font(.title2).foregroundStyle(theme.gradient)
                            VStack(alignment: .leading) {
                                Text("DayForge \(store.tier.title)").font(.headline)
                                Text(store.tier == .business ? "Everything unlocked" : "Tap to see what you can unlock")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.aiCredits > 0 { Text("\(store.aiCredits) AI").font(.caption.weight(.bold)).foregroundStyle(theme.accent) }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                }

                Section("Appearance") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(AppTheme.allCases) { option in themeChip(option) }
                        }
                        .padding(.vertical, 6)
                    }
                    Toggle("Haptics", isOn: $settings.hapticsEnabled)
                }

                Section("Your day") {
                    Stepper("Work starts \(hourLabel(settings.workStartHour))", value: $settings.workStartHour, in: 4...12)
                    Stepper("Work ends \(hourLabel(settings.workEndHour))", value: $settings.workEndHour, in: 13...23)
                    if !calendar.hasAccess {
                        Button(calendar.isDenied ? "Calendar access is off. Open Settings" : "Connect calendar") {
                            if calendar.isDenied, let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            } else { Task { await calendar.requestAccess() } }
                        }
                    } else {
                        Label("Calendar connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }

                Section("Business profile") {
                    TextField("Business name", text: $settings.businessName)
                    TextField("Address, email, ABN/VAT", text: $settings.businessDetails, axis: .vertical).lineLimit(2...5)
                    TextField("Currency code", text: $settings.currencyCode).textInputAutocapitalization(.characters)
                    HStack { Text("Default tax %"); Spacer(); TextField("0", value: $settings.defaultTaxRate, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80) }
                    Picker("Invoice template", selection: $settings.invoiceTemplateRaw) {
                        ForEach(InvoiceTemplate.allCases) { template in
                            Text(template.title + (template.isPremium && !store.ownsTemplatePack ? " 🔒" : "")).tag(template.rawValue)
                        }
                    }
                    .onChange(of: settings.invoiceTemplateRaw) { _, new in
                        if let template = InvoiceTemplate(rawValue: new), template.isPremium, !store.ownsTemplatePack {
                            settings.invoiceTemplateRaw = InvoiceTemplate.classic.rawValue
                            presentPaywall(nil)
                        }
                    }
                }

                if store.developerOverrideAvailable {
                    Section {
                        Picker("Unlock tier", selection: $store.developerOverrideRaw) {
                            Text("Off (real purchases)").tag(-1)
                            Text("Pro").tag(Tier.pro.rawValue)
                            Text("Business").tag(Tier.business.rawValue)
                        }
                    } header: { Text("Developer") } footer: {
                        Text("Test paid features without paying. Visible in Debug and TestFlight builds only.")
                    }
                }

                Section("About") {
                    Button("Restore purchases") { Task { await store.restore() } }
                    Link("Privacy policy", destination: URL(string: "https://github.com/dmoyes827-cmyk/dayforge-ios/blob/main/docs/privacy-policy.md")!)
                    Link("Support", destination: URL(string: "https://github.com/dmoyes827-cmyk/dayforge-ios/blob/main/docs/support.md")!)
                    LabeledContent("Version", value: version)
                }
            }
            .scrollContentBackground(.hidden)
            .background(DFBackground())
            .navigationTitle("More")
        }
    }

    private func themeChip(_ option: AppTheme) -> some View {
        let locked = option.isPremium && !store.ownsThemePack
        let selected = settings.themeRaw == option.rawValue
        return Button {
            Haptics.tap()
            if locked { presentPaywall(nil) } else { withAnimation(.spring) { settings.themeRaw = option.rawValue } }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(option.gradient).frame(width: 46, height: 46)
                    if locked { Image(systemName: "lock.fill").font(.caption).foregroundStyle(option.onAccent) }
                    if selected { Image(systemName: "checkmark").font(.headline.weight(.bold)).foregroundStyle(option.onAccent) }
                }
                .overlay(Circle().strokeBorder(selected ? option.accent : .clear, lineWidth: 3).padding(-4))
                Text(option.title).font(.caption2.weight(.semibold))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.title) theme\(locked ? ", locked" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
