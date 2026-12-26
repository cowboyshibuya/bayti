import SwiftUI

/// Signed in, but not in a household yet: start one or join one.
struct OnboardingView: View {
    enum Path: String, Identifiable { case create, join; var id: Self { self } }
    @Environment(AppModel.self) private var app
    @State private var path: Path?

    var body: some View {
        Landing(title: "Set up your home", text: "Start a new one, or join your family with the code they sent you.") {
            BigButton(title: "Start a new home") { path = .create }
            BigButton(title: "I have a code", kind: .quiet, onPage: true) { path = .join }
            Button("Sign out") { Task { await app.signOut() } }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.inkSoft).frame(minHeight: 44)
        }
        .tray($path) { SetupTray(path: $0) }
    }
}

/// Who you are, then which home, then slide the door open.
private struct SetupTray: View {
    @Environment(AppModel.self) private var app
    let path: OnboardingView.Path
    @State private var second = false
    @State private var name = ""
    @State private var home = ""
    @State private var code = ""
    @State private var busy = false
    @State private var problem: String?
    private enum Field { case name, home }
    @FocusState private var focused: Field?

    private func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var codeLetters: String { code.filter { $0.isLetter || $0.isNumber } }
    private var ready: Bool { path == .create ? !clean(home).isEmpty : codeLetters.count == 8 }

    var body: some View {
        VStack(spacing: 0) {
            TrayHeader(title: Text(!second ? "What's your first name?" : path == .create ? "Name your home" : "Enter your code"),
                       back: second && !busy ? { withAnimation(.morph) { second = false; problem = nil }; focused = .name } : nil)
            TrayScroll {
                VStack(alignment: .leading, spacing: 16) {
                    Text(!second ? "It's how your family will see you." : path == .create ? "Anything your family will recognise." : "Eight letters and numbers, from whoever invited you.")
                        .foregroundStyle(Color.inkSoft).padding(.horizontal, 8).contentTransition(.opacity)
                    if !second {
                        TextField("Your first name", text: $name).textContentType(.givenName)
                            .onChange(of: name) { name = String(name.prefix(40)) }
                            .submitLabel(.continue).onSubmit(next).focused($focused, equals: .name)
                            .font(.title3.weight(.semibold)).inputField().transition(.blurReplace)
                        BigButton(title: "Continue", enabled: !clean(name).isEmpty, action: next).transition(.blurReplace)
                    } else {
                        SwiftUI.Group {
                            if path == .create {
                                TextField("Name of your home", text: $home)
                                    .onChange(of: home) { home = String(home.prefix(60)) }
                                    .font(.title3.weight(.semibold))
                            } else {
                                TextField("Invite code", text: $code)
                                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                                    .font(.system(.title3, design: .monospaced, weight: .bold))
                            }
                        }
                        .submitLabel(.done).focused($focused, equals: .home).inputField().transition(.blurReplace)
                        ProblemText(problem).padding(.horizontal, 8)
                        SlideButton(title: path == .create ? "Slide to open your home" : "Slide to join your home", busy: busy, enabled: ready, action: go)
                            .transition(.blurReplace)
                    }
                }
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 16)
            }
        }
        .onAppear { focused = .name }
        .animation(.morph, value: problem)
    }

    private func next() {
        guard !clean(name).isEmpty else { return }
        withAnimation(.morph) { second = true }
        Task { try? await Task.sleep(for: .milliseconds(50)); focused = .home }
    }

    private func go() {
        guard ready, !busy else { return }
        busy = true; problem = nil
        Task {
            do {
                if path == .create { try await app.createHousehold(named: clean(home), me: clean(name)) }
                else { try await app.joinHousehold(code: codeLetters, me: clean(name)) }
                hideKeyboard()
            } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}
