import SwiftUI
import DeetsCore

/// Settings › Sharing: the people who can see your Deets, and inviting someone new.
struct SharingView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sharing = Sharing.shared
    @State private var name = Sharing.shared.myName
    @State private var inviting = false
    @State private var open: SharePartner?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "Sharing") { dismiss() }

                Text("Let someone you trust see your Deets, to keep you on track. They see it read-only, with all your history. Each person gets their own copy, sealed so only their iPhone can open it.")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                ShareGroup("Your name") {
                    ShareRow("Shown to them as") {
                        TextField("Your name", text: $name)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Theme.muted)
                            .submitLabel(.done)
                            .onSubmit { sharing.myName = name.trimmingCharacters(in: .whitespaces) }
                            .accessibilityIdentifier("ShareMyName")
                    }
                }

                ShareGroup("People") {
                    ForEach(sharing.partners) { (p: SharePartner) in
                        Button { open = p } label: {
                            ShareRow(p.name) {
                                HStack(spacing: 10) {
                                    Text(Self.status(p)).foregroundStyle(p.ended ? Theme.accent : Theme.muted)
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    Button { saveName(); inviting = true } label: {
                        HStack(spacing: 12) {
                            PlusMark(size: 28)
                            Text("Invite someone").font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink)
                            Spacer()
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("InviteSomeone")
                }

                Text("Updates go out when you open JoshDeets, when you log a drink, and when Apple Health gets something new (sleep, a workout, a weigh-in), the next time your iPhone is unlocked. You don’t need to open JoshDeets for them to see the latest.")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
        .onDisappear(perform: saveName)
        .task { await sharing.refreshStatus() }
        .sheet(isPresented: $inviting) { InviteSheet() }
        .sheet(item: $open) { (p: SharePartner) in PartnerSheet(id: p.id) }
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed != sharing.myName { sharing.myName = trimmed }
    }

    /// "Invite not opened", "Following · updated 2 h ago", "Stopped following".
    static func status(_ p: SharePartner) -> String {
        if p.ended { return "Stopped following" }
        guard p.joinedAt != nil else { return "Invite not opened" }
        if let sent = p.sentAt { return "Updated \(ShareSnapshot.ageText(sent, now: .now))" }
        return "Following"
    }
}

/// Invite someone: their name, what they can see, then the link to send them.
private struct InviteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sharing = Sharing.shared
    @State private var theirName = ""
    @State private var myName = Sharing.shared.myName
    @State private var sections = Set(ShareSection.allCases)
    @State private var creating = false
    @State private var invite: ShareInvite?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "Invite someone", done: invite == nil ? "Cancel" : "Done") { dismiss() }

                if let invite, let host = ShareAPI.host {
                    sent(invite.webURL(host: host))
                } else {
                    form
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShareGroup("Who") {
                ShareRow("Their name") {
                    TextField("Sabrina", text: $theirName)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("InviteTheirName")
                }
                ShareRow("Your name") {
                    TextField("As they’ll see it", text: $myName)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("InviteMyName")
                }
            }

            ShareGroup("What they can see") {
                ForEach(ShareSection.allCases, id: \.self) { (s: ShareSection) in
                    SectionSwitch(section: s, on: Binding(
                        get: { sections.contains(s) },
                        set: { (on: Bool) in if on { sections.insert(s) } else { sections.remove(s) } }))
                }
            }
            Text("They see each one read-only: all your history, every entry and your plans. Sleep, Activity, Weight and Meditate come from Apple Health and stay on your iPhone unless you share them; shared, they leave it sealed with a key only their iPhone has. You can change this or stop sharing any time.")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            if let problem {
                Text(problem)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 14)
            }

            Button(action: create) {
                Text(creating ? "Making the invite…" : "Make an invite link")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .disabled(!ready || creating)
            .opacity(ready ? 1 : 0.35)
            .padding(.top, 24)
            .accessibilityIdentifier("MakeInvite")
        }
    }

    private var ready: Bool {
        !theirName.trimmingCharacters(in: .whitespaces).isEmpty
            && !myName.trimmingCharacters(in: .whitespaces).isEmpty && !sections.isEmpty
    }

    private func sent(_ url: URL) -> some View {
        let them = theirName.trimmingCharacters(in: .whitespaces)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Send \(them) the link")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .padding(.top, 16)
            Text("They open it on their iPhone and JoshDeets shows them your stats. It works once: after they’ve opened it, it’s theirs.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            ShareLink(item: url, subject: Text("My Deets"),
                      message: Text("I’m sharing my Deets with you so you can keep me on track. Open this on your iPhone (you’ll need the JoshDeets app):")) {
                Text("Send the invite")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.paper)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
            }
            .padding(.top, 24)
            .accessibilityIdentifier("SendInvite")
            Text("If someone else opens it first, \(them) will be told it’s been used: stop sharing with them and send a new invite.")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    private func create() {
        let them = theirName.trimmingCharacters(in: .whitespaces)
        sharing.myName = myName.trimmingCharacters(in: .whitespaces)
        creating = true
        problem = nil
        Task {
            do {
                invite = try await sharing.invite(name: them, sections: sections)
            } catch {
                problem = "Couldn’t make the invite. Check you’re online and try again."
            }
            creating = false
        }
    }
}

/// One person: what they can see, the invite again while they haven't opened it, and stop sharing.
private struct PartnerSheet: View {
    let id: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sharing = Sharing.shared
    @State private var confirmStop = false

    var body: some View {
        ScrollView {
            if let p = sharing.partners.first(where: { (x: SharePartner) -> Bool in x.id == id }) {
                VStack(alignment: .leading, spacing: 0) {
                    SheetHeader(title: p.name) { dismiss() }
                    Text(detail(p))
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(p.ended ? Theme.accent : Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)

                    if !p.ended {
                        ShareGroup("What they can see") {
                            ForEach(ShareSection.allCases, id: \.self) { (s: ShareSection) in
                                SectionSwitch(section: s, on: shows(s, to: p))
                            }
                        }
                        Text("Turning one off takes it out of their copy the next time it updates, in a moment if you’re online.")
                            .font(.system(size: 12, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)

                        if p.joinedAt == nil, let invite = sharing.invite(for: p.id), let host = ShareAPI.host {
                            ShareLink(item: invite.webURL(host: host), subject: Text("My Deets"),
                                      message: Text("I’m sharing my Deets with you. Open this on your iPhone (you’ll need the JoshDeets app):")) {
                                ShareRow("Send the invite again") {
                                    Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                                }
                            }
                            .padding(.top, 22)
                        }
                    }

                    Button { confirmStop = true } label: {
                        Text(p.ended ? "Remove" : "Stop sharing with \(p.name)")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 30)
                    .confirmationDialog("Stop sharing with \(p.name)?", isPresented: $confirmStop, titleVisibility: .visible) {
                        Button(p.ended ? "Remove" : "Stop sharing", role: .destructive) {
                            Task { await sharing.stop(p.id); dismiss() }
                        }
                    } message: {
                        Text("Their copy is deleted and their Deets says you’ve stopped sharing. You can invite them again later.")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
    }

    /// Whether this person sees a section, switched on or off from here.
    private func shows(_ s: ShareSection, to p: SharePartner) -> Binding<Bool> {
        Binding<Bool>(
            get: { p.sections.contains(s) },
            set: { (on: Bool) in
                var now = Set(p.sections)
                if on { now.insert(s) } else { now.remove(s) }
                sharing.setSections(now, for: p.id)
            })
    }

    private func detail(_ p: SharePartner) -> String {
        if p.ended { return "\(p.name) stopped following. Nothing more is sent." }
        guard let joined = p.joinedAt else {
            return "Invited \(p.createdAt.formatted(date: .abbreviated, time: .omitted)). They haven’t opened the link yet."
        }
        var s = "Following since \(joined.formatted(date: .abbreviated, time: .omitted))."
        if let sent = p.sentAt { s += " Last update sent \(ShareSnapshot.ageText(sent, now: .now))." }
        if let read = p.readAt { s += " They last looked \(ShareSnapshot.ageText(read, now: .now))." }
        return s
    }
}

// MARK: - Pieces shared by the sharing screens

struct SheetHeader: View {
    let title: String
    var done = "Done"
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            Spacer()
            Button(done, action: action)
                .font(.system(size: 17))
                .frame(minHeight: 44)
        }
        .foregroundStyle(Theme.ink)
    }
}

struct ShareGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(title).padding(.bottom, 6)
            Hairline()
            content()
        }
        .padding(.top, 22)
    }
}

struct ShareRow<Trailing: View>: View {
    let label: String
    @ViewBuilder let trailing: () -> Trailing

    init(_ label: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.label = label
        self.trailing = trailing
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 12)
                trailing().font(.system(size: 15, weight: .light))
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            Hairline()
        }
    }
}

/// A section's switch, in its color, with what it includes underneath.
private struct SectionSwitch: View {
    let section: ShareSection
    @Binding var on: Bool

    var body: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink)
                    Text(section.detail).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                }
            }
            .tint(section.color)
            .frame(minHeight: 56)
            .accessibilityIdentifier("Share-\(section.rawValue)")
            Hairline()
        }
    }
}

extension ShareSection {
    var color: Color {
        switch self {
        case .drinks: return Theme.accent
        case .meditation: return Theme.meditate
        case .sleep: return Theme.sleep
        case .activity: return Theme.move
        case .weight: return Theme.weight
        }
    }

    var appSection: AppSection {
        switch self {
        case .drinks: return .drinks
        case .meditation: return .meditate
        case .sleep: return .sleep
        case .activity: return .activity
        case .weight: return .weight
        }
    }
}
