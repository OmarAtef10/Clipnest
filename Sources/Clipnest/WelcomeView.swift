import SwiftUI

@Observable final class WelcomeModel {
    var page = 0
    var hasOpenedPanel = false
}

struct WelcomeView: View {
    let app: AppController
    let settings: Settings
    let model: WelcomeModel

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch model.page {
                case 0: hello.transition(page)
                case 1: tryIt.transition(page)
                default: permission.transition(page)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                HStack(spacing: 6) { ForEach(0..<3) { i in Capsule().fill(i == model.page ? Ink.accent : Ink.raised).frame(width: i == model.page ? 20 : 7, height: 7) } }
                Spacer()
                Button(action: next) { Text(["Continue", model.hasOpenedPanel ? "Continue" : "Skip", Paster.isAllowed ? "Done" : "Not now"][min(model.page, 2)]).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 20).padding(.vertical, 9).background(Capsule().fill(Ink.accent.gradient)) }
                    .buttonStyle(Squish()).keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
        .foregroundStyle(Ink.primary)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.13, blue: 0.2), Ink.base], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark).ignoresSafeArea()
    }

    private var page: AnyTransition { Motion.isReduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: 50)), removal: .opacity.combined(with: .offset(x: -50))) }
    private func next() { if model.page < 2 { withAnimation(Motion.slide) { model.page += 1 } } else { app.finishWelcome() } }

    private func words(_ title: String, _ text: String) -> some View {
        VStack(spacing: 9) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(text).font(.system(size: 13.5)).foregroundStyle(Ink.secondary).multilineTextAlignment(.center).lineSpacing(3).frame(width: 390)
        }
    }

    private var hello: some View {
        VStack(spacing: 28) { FallingClips(); words("Welcome to \(AppInfo.name)", "Everything you copy is kept, on this Mac only.\nCopy as you always do and get any of it back in a second.") }.padding(.top, 34)
    }

    private var tryIt: some View {
        VStack(spacing: 28) {
            HStack(spacing: 10) { ForEach(Array(settings.shortcut.keys.enumerated()), id: \.offset) { KeyCap(text: $1, large: true) } }
                .overlay(alignment: .topTrailing) {
                    if model.hasOpenedPanel { Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).symbolRenderingMode(.palette).foregroundStyle(.white, .green).offset(x: 14, y: -14).transition(.scale.combined(with: .opacity)) }
                }
                .animation(Motion.pop, value: model.hasOpenedPanel)
            words(model.hasOpenedPanel ? "That's all there is to it" : "Try it now", "Hold the first key and press the second.\nThe arrow keys choose, Return pastes, Space shows a preview.")
        }
        .padding(.top, 30)
    }

    private var permission: some View {
        VStack(spacing: 24) {
            Image(systemName: "hand.tap.fill").font(.system(size: 46)).foregroundStyle(Ink.accent.gradient)
            words("Let it paste for you", "macOS calls this permission “Accessibility” or “Device Control and Data Access”, and its warning sounds broad. It is used to press ⌘V for you, to see where your text cursor is for the paste animation, and for the double-tap ⌥ shortcut if you choose it.")
            PermissionRow().padding(14).frame(width: 440).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.surface))
        }
        .padding(.top, 30)
    }
}

/// Little cards that drop onto a stack, one after the other.
private struct FallingClips: View {
    @StateObject private var landed = Local(0)
    private let cards: [(String, String, Color)] = [("link", "example.com", .blue), ("photo", "Holiday photo", .pink), ("chevron.left.forwardslash.chevron.right", "let answer = 42", .green), ("text.alignleft", "See you at 10:30", .indigo)]
    var body: some View {
        ZStack {
            ForEach(cards.indices, id: \.self) { i in
                let isDown = i < landed.value, depth = Double(max(landed.value - 1 - i, 0))
                HStack(spacing: 10) {
                    Image(systemName: cards[i].0).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(cards[i].2.gradient))
                    Text(cards[i].1).font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(11).frame(width: 230)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 0.17, green: 0.18, blue: 0.25)).shadow(color: .black.opacity(0.35), radius: 10, y: 6))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.raised))
                .scaleEffect(1 - depth * 0.07).offset(y: isDown ? 34 - depth * 21 : -120).opacity(isDown ? 1 - depth * 0.16 : 0).zIndex(Double(i))
            }
        }
        .frame(height: 130)
        .task {
            for i in 1...cards.count {
                if !Motion.isReduced { try? await Task.sleep(for: .milliseconds(330)) }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.68)) { landed.value = i }
            }
        }
    }
}
