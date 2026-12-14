import SwiftUI

/// Pin, snooze, rename, archive and restore on a thread in the list (PRD F-16): swipe right to
/// pin, left to archive, or press and hold for all of them. Only the thread's creator can, and
/// only while the server is reachable; otherwise there is nothing to offer.
struct ThreadActions: ViewModifier {
    let session: SessionSummary
    let model: ThreadListViewModel
    /// Asks for the new name; the list owns the alert.
    let onRename: (SessionSummary) -> Void

    func body(content: Content) -> some View {
        if model.canChange(session) {
            content
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        pin()
                    } label: {
                        pinLabel
                    }
                    .tint(Color.aven.info)
                    .accessibilityIdentifier("pin.\(session.id)")
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if session.isShelved {
                        Button {
                            change(.state(.open))
                        } label: {
                            Label("Restore", systemImage: "tray.and.arrow.up")
                        }
                        .tint(Color.aven.info)
                        .accessibilityIdentifier("restore.\(session.id)")
                    } else {
                        Button(role: .destructive) {
                            change(.state(.archived))
                        } label: {
                            Label("Archive", systemImage: "archivebox")
                        }
                        .accessibilityIdentifier("archive.\(session.id)")
                    }
                }
                .contextMenu { menu }
                .accessibilityActions { menu }
        } else {
            content
        }
    }

    @ViewBuilder
    private var menu: some View {
        if !session.isShelved {
            Button {
                pin()
            } label: {
                pinLabel
            }
        }
        Button {
            onRename(session)
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        if session.isShelved {
            Button {
                change(.state(.open))
            } label: {
                Label("Restore", systemImage: "tray.and.arrow.up")
            }
        } else {
            Button {
                change(.state(.snoozed))
            } label: {
                Label("Snooze", systemImage: "moon.zzz")
            }
            Button(role: .destructive) {
                change(.state(.archived))
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
        }
    }

    private var pinLabel: some View {
        session.isPinned ? Label("Unpin", systemImage: "pin.slash") : Label("Pin", systemImage: "pin")
    }

    private func pin() {
        Task { await model.togglePin(session) }
    }

    private func change(_ change: ThreadChange) {
        Task { await model.apply(change, to: session) }
    }
}

extension View {
    func threadActions(_ session: SessionSummary, model: ThreadListViewModel, onRename: @escaping (SessionSummary) -> Void)
        -> some View
    {
        modifier(ThreadActions(session: session, model: model, onRename: onRename))
    }
}
