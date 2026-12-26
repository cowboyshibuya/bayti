import SwiftUI

/// Members, budget, reminders and the account. Opened from the Household tab.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @State private var name = ""
    @State private var budget: Decimal?
    @State private var problem: String?
    @State private var busy = false

    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }
    private var changed: Bool { cleanName != home.info.name || budget?.cents != home.info.budgetCents }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                SyncStatusRow()
                Panel("Family") {
                    ForEach(home.members) { m in
                        MemberRow(member: m).opens(.member(m), if: home.role == .admin)
                        if m.id != home.members.last?.id || home.role == .admin { RowDivider() }
                    }
                    if home.role == .admin {
                        Row(symbol: "plus", title: Text("Invite someone")) { Chevron() }.opens(.invite, if: true)
                    }
                }
                if home.role.canEditMoney { details }
                ReminderSettings()
                VStack(spacing: 10) {
                    BigButton(title: "Sign out", kind: .quiet, onPage: true) { navigator.editing = .signOut }
                    Button(home.members.count == 1 ? "Delete this home" : "Leave this home") { navigator.editing = .leave }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.urgent).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .aboveTabBar()
        .background(Glow())
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: fill)
        .onChange(of: home.info) { fill() }
    }

    private var details: some View {
        Panel("Home") {
            VStack(spacing: 0) {
                SideBySide { Text("Name") } trailing: {
                    TextField("Name of your home", text: $name).multilineTextAlignment(.trailing).fontWeight(.semibold)
                        .onChange(of: name) { name = String(name.prefix(60)) }
                }
                .frame(minHeight: 56)
                RowDivider(inset: 0)
                SideBySide { Text("Monthly budget") } trailing: {
                    TextField("None", value: $budget, format: .currency(code: home.info.currency))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).fontWeight(.semibold)
                }
                .frame(minHeight: 56)
                if changed {
                    BigButton(title: "Save changes", busy: busy, enabled: !cleanName.isEmpty, action: save).padding(.vertical, 14).transition(.blurReplace)
                }
                ProblemText(problem).padding(.bottom, problem == nil ? 0 : 14)
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 18).animation(.morph, value: changed)
        }
    }

    private func fill() { name = home.info.name; budget = home.budget }

    private func save() {
        busy = true; problem = nil; hideKeyboard()
        Task {
            do { try await app.updateHousehold(name: cleanName, budgetCents: budget.flatMap { $0 > 0 ? $0.cents : nil }) } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

private struct MemberRow: View {
    @Environment(Household.self) private var home
    let member: Member
    var body: some View {
        HStack(spacing: 14) {
            Avatar(member: member, size: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(member.name).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                HStack(spacing: 5) {
                    Text(member.role.label)
                    if member.id == home.me?.id { Text(verbatim: "·"); Text("You") }
                }
                .font(.subheadline).foregroundStyle(Color.inkSoft)
            }
            Spacer(minLength: 0)
            if home.role == .admin { Chevron() }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 64)
    }
}

struct SyncStatusRow: View {
    @Environment(SyncEngine.self) private var sync
    var body: some View {
        HStack(spacing: 10) {
            switch sync.status {
            case .syncing: ProgressView().controlSize(.small); Text("Syncing…")
            case .idle: Image(systemName: "checkmark.circle.fill"); Text("Everything is saved and shared")
            case .waiting:
                Image(systemName: "wifi.slash")
                if sync.pendingCount > 0 { Text("Offline. \(sync.pendingCount) changes saved on this phone, waiting to be shared") }
                else { Text("Offline. You can keep using Bayti") }
            }
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(tint)
        .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 22))
        .contentTransition(.opacity).animation(.morph, value: sync.status == .syncing)
    }
    private var tint: Color { switch sync.status { case .syncing: .inkSoft; case .idle: .positive; case .waiting: .accent } }
}

// MARK: Trays

/// One line to choose, with what it means.
private struct RoleChoice: View {
    let role: Role
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(role.label).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(role.explanation).font(.subheadline).foregroundStyle(Color.inkSoft).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.ink : Color.inkSoft.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(16).background(Color.well, in: .rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(on ? Color.ink : .clear, lineWidth: 2) }
        }
        .buttonStyle(.press).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Change what someone may do, or remove them.
struct MemberTray: View {
    @Environment(AppModel.self) private var app
    @Environment(Household.self) private var home
    @Environment(\.closeTray) private var close
    let member: Member
    @State private var role: Role
    @State private var removing = false
    @State private var busy = false
    @State private var problem: String?
    init(member: Member) { self.member = member; _role = State(initialValue: member.role) }

    var body: some View {
        VStack(spacing: 0) {
            TrayHeader(title: Text(verbatim: member.name), back: removing ? { withAnimation(.morph) { removing = false; problem = nil } } : nil)
            if removing {
                Confirm(symbol: "person.badge.minus", title: Text("Remove \(member.name)?"), message: Text("They lose access right away. What they added stays.")) {
                    ProblemText(problem)
                    BigButton(title: "Remove", kind: .danger, busy: busy) { run { try await app.remove(member) } }
                    BigButton(title: "Cancel", kind: .quiet) { withAnimation(.morph) { removing = false; problem = nil } }
                }
                .transition(.blurReplace)
            } else {
                TrayScroll {
                    VStack(spacing: 10) {
                        ForEach(Role.allCases) { r in RoleChoice(role: r, on: r == role) { withAnimation(.morph) { role = r } } }
                        ProblemText(problem)
                        BigButton(title: "Save", busy: busy, enabled: role != member.role) { run { try await app.setRole(role, of: member) } }.padding(.top, 6)
                        if member.id != home.me?.id {
                            Button("Remove from this home") { withAnimation(.morph) { removing = true; problem = nil } }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.urgent).frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
                }
                .transition(.blurReplace)
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; problem = nil
        Task {
            do { try await work(); close() } catch { withAnimation(.morph) { problem = error.localizedDescription } }
            busy = false
        }
    }
}

/// Pick a role, then get a code to share.
struct InviteTray: View {
    @Environment(AppModel.self) private var app
    @Environment(Household.self) private var home
    @State private var role = Role.adult
    @State private var code: String?
    @State private var busy = false
    @State private var problem: String?

    private func spaced(_ c: String) -> String { "\(c.prefix(4))-\(c.suffix(4))" }

    var body: some View {
        VStack(spacing: 0) {
            TrayHeader(title: Text(code == nil ? "Invite someone" : "Their code"), back: code == nil ? nil : { withAnimation(.morph) { code = nil } })
            if let code {
                VStack(spacing: 16) {
                    Text(spaced(code)).font(.system(size: 40, weight: .bold, design: .monospaced)).foregroundStyle(Color.ink)
                        .lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled)
                        .frame(maxWidth: .infinity).padding(.vertical, 36).padding(.horizontal, 12)
                        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Color.inkSoft.opacity(0.4), style: .init(lineWidth: 1.5, dash: [6, 6])) }
                        .accessibilityLabel(Text(verbatim: code.map(String.init).joined(separator: " ")))
                    Text("Works for one person, for 7 days. They choose \"I have a code\" after signing in.").font(.subheadline).foregroundStyle(Color.inkSoft)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
                    ShareLink(item: String(localized: "Join \(home.info.name) on Bayti with this code: \(spaced(code))")) {
                        Label("Share the code", systemImage: "square.and.arrow.up").font(.headline).foregroundStyle(Color.onInk)
                            .frame(maxWidth: .infinity, minHeight: 56).background(Color.ink, in: .capsule)
                    }
                    .buttonStyle(.press)
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
                .transition(.blurReplace)
            } else {
                TrayScroll {
                    VStack(spacing: 10) {
                        ForEach(Role.allCases) { r in RoleChoice(role: r, on: r == role) { withAnimation(.morph) { role = r } } }
                        ProblemText(problem)
                        BigButton(title: "Create invite code", busy: busy) {
                            busy = true; problem = nil
                            Task {
                                do { let new = try await app.invite(as: role); withAnimation(.morph) { code = new } } catch { withAnimation(.morph) { problem = error.localizedDescription } }
                                busy = false
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
                }
                .transition(.blurReplace)
            }
        }
    }
}

struct SignOutTray: View {
    @Environment(AppModel.self) private var app
    @Environment(SyncEngine.self) private var sync
    @Environment(Navigator.self) private var navigator
    @Environment(\.closeTray) private var close
    var body: some View {
        Confirm(symbol: "rectangle.portrait.and.arrow.right", title: Text("Sign out?"),
                message: sync.pendingCount > 0 ? Text("\(sync.pendingCount) changes haven't been sent yet and will be lost.") : Text("Everything is saved. You can sign back in any time."),
                tint: sync.pendingCount > 0 ? .urgent : .ink) {
            BigButton(title: "Sign out", kind: sync.pendingCount > 0 ? .danger : .main) { navigator.reset(); Task { await app.signOut() } }
            BigButton(title: "Cancel", kind: .quiet) { close() }
        }
    }
}

struct LeaveTray: View {
    @Environment(AppModel.self) private var app
    @Environment(Household.self) private var home
    @Environment(Navigator.self) private var navigator
    @Environment(\.closeTray) private var close
    @State private var busy = false
    @State private var problem: String?
    var body: some View {
        let alone = home.members.count == 1
        Confirm(symbol: "house.slash.fill", title: Text(alone ? "Delete this home?" : "Leave this home?"),
                message: Text(alone ? "You're the only member, so everything in it is deleted for good." : "You'll need a new invite to come back.")) {
            ProblemText(problem)
            BigButton(title: alone ? "Delete everything" : "Leave", kind: .danger, busy: busy) {
                guard let me = home.me else { return }
                busy = true; problem = nil
                Task {
                    do { try await app.remove(me); navigator.reset() } catch { withAnimation(.morph) { problem = error.localizedDescription } }
                    busy = false
                }
            }
            BigButton(title: "Cancel", kind: .quiet) { close() }
        }
    }
}
