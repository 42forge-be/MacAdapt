import SwiftUI

/// Shared state the onboarding window watches so it can flip to "ready" the
/// moment the Accessibility switch is turned on.
final class AppState: ObservableObject {
    @Published var trusted = false
    /// Screen Recording access, which window previews need.
    @Published var previewsPermitted = false
    @Published var shortcutLabel = "⌘ + key above Tab"
}

struct OnboardingView: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void
    let enablePreviews: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            if state.trusted {
                ready
            } else {
                needsPermission
            }
        }
        .padding(28)
        .frame(width: 440)
        .animation(.easeInOut(duration: 0.25), value: state.trusted)
    }

    private var needsPermission: some View {
        VStack(spacing: 18) {
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tint)

            Text("One switch and you're done")
                .font(.title2.weight(.semibold))

            Text("MacAdapt needs Accessibility access to bring another app's windows to the front. It doesn't read what's in them.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                step(1, "Click the button below.")
                step(2, "Turn on the switch next to MacAdapt.")
                step(3, "Come back here. This window updates by itself.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

            Button(action: openSettings) {
                Text("Open Accessibility Settings")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)

            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Waiting for permission…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var ready: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)

            Text("Ready to go")
                .font(.title2.weight(.semibold))

            VStack(spacing: 8) {
                Text(state.shortcutLabel)
                    .font(.system(.title3, design: .rounded).weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))

                Text("Windows of the app you're in")
                    .foregroundStyle(.secondary)

                Text("⌥ + Tab")
                    .font(.system(.title3, design: .rounded).weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, 6)

                Text("All windows of all apps, like Alt+Tab")
                    .foregroundStyle(.secondary)

                Text("Hold the modifier and tap to pick, let go to switch. Minimized windows are included. ⇧ goes backwards, Esc cancels.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }

            previews

            Text("MacAdapt lives in the menu bar. You can change the keys there.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button(action: done) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
    }

    /// Optional second permission. The app is fully usable without it.
    @ViewBuilder
    private var previews: some View {
        if state.previewsPermitted {
            Label("Window previews are on", systemImage: "rectangle.grid.2x2")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 8) {
                Text("Want a picture of each window instead of a list? That needs Screen Recording access. Pictures stay on this Mac, and macOS will ask you to reopen MacAdapt.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Turn on window previews…", action: enablePreviews)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.callout.weight(.semibold))
                .frame(width: 20, height: 20)
                .background(.tint.opacity(0.18), in: Circle())
            Text(text)
        }
    }
}
