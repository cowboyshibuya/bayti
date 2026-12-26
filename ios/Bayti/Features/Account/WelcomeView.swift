import SwiftUI

struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var path: AccountTray.Path?
    var body: some View {
        Landing(title: "Welcome home", text: "Your home's money, plans and lists, shared with your family.") {
            BigButton(title: "Create an account") { path = .create }
            BigButton(title: "I already have an account", kind: .quiet, onPage: true) { path = .signIn }
            #if DEBUG
            if app.isLocal {
                Button("Use the test account") { Task { try? await app.signIn(email: AppModel.testAccount.email, password: AppModel.testAccount.password) } }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.inkSoft).frame(minHeight: 44)
            }
            #endif
        }
        .tray($path) { AccountTray(path: $0) }
    }
}

struct AccountTray: View {
    enum Path: String, Identifiable { case create, signIn; var id: Self { self } }
    @Environment(AppModel.self) private var app
    @State var path: Path
    @State private var email = ""
    @State private var password = ""
    @State private var shown = false
    @State private var busy = false
    @State private var problem: String?
    private enum Field { case email, password }
    @FocusState private var focused: Field?

    private var isNew: Bool { path == .create }
    private var cleanEmail: String { email.trimmingCharacters(in: .whitespaces).lowercased() }
    private var canContinue: Bool {
        cleanEmail.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil && (isNew ? password.count >= AppModel.shortestPassword : !password.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            TrayHeader(title: Text(isNew ? "Create an account" : "Welcome back"), back: nil)
            TrayScroll {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress).textContentType(.username)
                        .submitLabel(.next).onSubmit { focused = .password }
                        .focused($focused, equals: .email).font(.title3.weight(.semibold)).inputField()
                    HStack(spacing: 8) {
                        SwiftUI.Group {
                            if shown { TextField("Password", text: $password) } else { SecureField("Password", text: $password) }
                        }
                        // Not .newPassword: the strong password iOS offers there covers the field and swallows what's typed.
                        .textContentType(.password)
                        .submitLabel(.go).onSubmit(go).focused($focused, equals: .password).font(.title3.weight(.semibold))
                        Button { shown.toggle(); focused = .password } label: {
                            Image(systemName: shown ? "eye.slash" : "eye").foregroundStyle(Color.inkSoft).frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityLabel(shown ? "Hide password" : "Show password")
                    }
                    .inputField()
                    if isNew {
                        Text("At least \(AppModel.shortestPassword) characters. Keep it somewhere safe: it can't be reset by email yet.")
                            .font(.footnote).foregroundStyle(Color.inkSoft).padding(.horizontal, 8).transition(.blurReplace)
                    }
                    ProblemText(problem).padding(.horizontal, 8)
                    BigButton(title: isNew ? "Create my account" : "Sign in", busy: busy, enabled: canContinue, action: go).padding(.top, 4)
                    Button(isNew ? "I already have an account" : "Create an account") {
                        withAnimation(.morph) { path = isNew ? .signIn : .create; problem = nil }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accent).frame(maxWidth: .infinity, minHeight: 44).disabled(busy)
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(Color.ink)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 12)
            }
        }
        .onAppear { focused = .email }
        .animation(.morph, value: problem)
    }

    private func go() {
        guard canContinue, !busy else { return }
        busy = true; problem = nil
        Task {
            do {
                if isNew { try await app.signUp(email: cleanEmail, password: password) }
                else { try await app.signIn(email: cleanEmail, password: password) }
                hideKeyboard()
            } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}
