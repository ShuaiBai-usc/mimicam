// Owner: P1. Task card: Docs/tasks/P1-05.md
// Figma: 00 Onboarding (125:1030): Welcome (125:1032) and Steps 1 to 4.
// Keep the type name: RootView shows it on first launch.
//
// The step illustrations are flat exports of the Figma "Visual" frames
// (125:1070, 125:1115, 125:1175, 125:1216) at 3x.

import SwiftUI

struct OnboardingView: View {
    /// Shared with RootView: once true, onboarding never shows again.
    @AppStorage(OnboardingView.doneKey) private var isDone = false
    /// 0 is Welcome, 1 to 4 are the steps. Optional because `scrollPosition` needs it;
    /// nil until the first swipe, which is Welcome.
    @State private var page: Int?

    static let doneKey = "hasOnboarded"

    private var current: Int { page ?? 0 }

    var body: some View {
        // A paging scroll view, so pages follow the finger and slide the way you swipe.
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                WelcomePage { go(to: 1) }
                    .containerRelativeFrame(.horizontal)
                    .id(0)
                ForEach(OnboardingStep.all) { step in
                    StepPage(step: step) { step.isLast ? finish() : go(to: step.number + 1) }
                        .containerRelativeFrame(.horizontal)
                        .id(step.number)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        // Let Welcome's dark background reach under the status bar, without the system's
        // scroll edge dimming on top of it.
        .scrollClipDisabled()
        .modifier(NoScrollEdgeEffect())
        .background(DS.Palette.paper)
        // Skip stays put while the steps slide under it. Welcome has no Skip in Figma.
        .overlay(alignment: .topTrailing) {
            if current > 0 {
                SkipButton(action: finish)
                    .padding(.top, DS.Spacing.sPlus)
                    .padding(.horizontal, DS.Spacing.screen)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: current > 0)
        // Welcome is dark, so its status bar is light.
        .preferredColorScheme(current == 0 ? .dark : .light)
    }

    private func go(to next: Int) {
        withAnimation(.smooth(duration: 0.35)) { page = next }
    }

    private func finish() {
        withAnimation(.smooth(duration: 0.35)) { isDone = true }
    }
}

private struct NoScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .all)
        } else {
            content
        }
    }
}

private struct SkipButton: View {
    let action: () -> Void

    var body: some View {
        Button("Skip", action: action)
            .font(DS.Typography.cardTitle)
            .foregroundStyle(DS.Palette.mute)
    }
}

// MARK: - Content

struct OnboardingStep: Identifiable {
    let number: Int
    let title: String
    let detail: String
    let image: String
    var id: Int { number }
    var isLast: Bool { number == OnboardingStep.all.count }

    static let all = [
        OnboardingStep(number: 1, title: "Find a shot you love",
                       detail: "Paste a link and we break the video into shots.",
                       image: "onboarding-step-1"),
        OnboardingStep(number: 2, title: "Get the recipe",
                       detail: "A 3D plan of the set, lights and camera move, fitted to your gear.",
                       image: "onboarding-step-2"),
        OnboardingStep(number: 3, title: "Follow the glow",
                       detail: "The edge of the screen lights up where the camera should go.",
                       image: "onboarding-step-3"),
        OnboardingStep(number: 4, title: "Make it yours",
                       detail: "Your takes, cut to the original’s timing and look, polished by AI.",
                       image: "onboarding-step-4"),
    ]
}

// MARK: - Welcome (125:1037)

private struct WelcomePage: View {
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image("onboarding-app-icon")
                .resizable()
                .frame(width: DS.Size.welcomeIcon, height: DS.Size.welcomeIcon)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.appIcon, style: .continuous))
                .accessibilityHidden(true)
                .padding(.top, DS.Spacing.welcomeTop)
                .padding(.bottom, DS.Spacing.welcomeIconGap)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                (Text("mi").foregroundColor(DS.Palette.paper)
                 + Text("mi").foregroundColor(DS.Palette.paperFaded)
                 + Text("cam").foregroundColor(DS.Palette.signal))
                    .font(DS.Typography.wordmarkLarge)
                    .tracking(DS.Tracking.wordmarkLarge)
                    .accessibilityLabel("mimicam")
                    .accessibilityAddTraits(.isHeader)
                Text("See it. Mimic it.")
                    .font(DS.Typography.tagline)
                    .foregroundStyle(DS.Palette.paperMuted)
                    .padding(.leading, DS.Spacing.taglineInset)
            }
            Spacer()
            Button("Get started", action: onStart)
                .buttonStyle(MimicamButtonStyle(kind: .signal))
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.screen)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { proxy in
                ZStack {
                    DS.Palette.ink
                    EllipticalGradient(colors: [DS.Palette.signalGlow, DS.Palette.signal.opacity(0)],
                                       startRadiusFraction: 0, endRadiusFraction: 0.5)
                        .frame(width: DS.Size.welcomeGlow.width, height: DS.Size.welcomeGlow.height)
                        .position(x: proxy.size.width / 2,
                                  y: proxy.size.height * DS.Size.welcomeGlowCenterY)
                }
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Steps 1 to 4 (125:1068, 125:1113, 125:1173, 125:1214)

private struct StepPage: View {
    let step: OnboardingStep
    let onNext: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the Skip button, which OnboardingView keeps fixed above the pages.
            HStack {
                Spacer()
                SkipButton {}.hidden()
            }
            .padding(.top, DS.Spacing.sPlus)
            .accessibilityHidden(true)

            Image(step.image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: DS.Size.onboardingVisualHeight)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.hero))
                .accessibilityHidden(true)
                .padding(.top, DS.Spacing.m + DS.Spacing.xs)

            PageDots(count: OnboardingStep.all.count, current: step.number)
                .padding(.top, DS.Spacing.onboardingGap)

            Text(step.title)
                .font(DS.Typography.onboardingTitle)
                .tracking(DS.Tracking.sora * 28)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, DS.Spacing.onboardingTitleGap)
            Text(step.detail)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.graphite)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, DS.Spacing.onboardingBodyGap)

            Spacer(minLength: DS.Spacing.m)

            Button(step.isLast ? "Mimic my first shot" : "Next", action: onNext)
                .buttonStyle(MimicamButtonStyle(kind: step.isLast ? .signal : .primary))
                .padding(.bottom, DS.Spacing.screen)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Palette.paper)
    }
}

/// Four dots; the current one is a 20 pt ink pill, the others 6 pt Grabber gray.
private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: DS.Spacing.xsPlus) {
            ForEach(1...count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? DS.Palette.ink : DS.Palette.grabber)
                    .frame(width: index == current ? DS.Size.dotActive : DS.Size.dot,
                           height: DS.Size.dot)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current) of \(count)")
    }
}

#Preview("Onboarding") {
    OnboardingView()
        .environment(\.services, .mock)
}
