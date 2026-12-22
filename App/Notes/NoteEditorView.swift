import Combine
import SwiftUI
import UIKit
import VoiceNotesCore
import VoiceNotesSync

struct NoteEditorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: NoteEditorModel
    @State private var confirmTrash = false
    @State private var deletedElsewhere = false
    /// The voice command being recorded or processed for this note.
    @State private var voice: VoiceCommandModel?
    @State private var showVoiceReview = false
    @FocusState private var isFocused: Bool
    /// Focus of the calculator editor, which is a UIKit view outside `@FocusState`.
    @State private var isCalculatorFocused = false

    init(note: Note?, engine: SyncEngine) {
        _model = State(initialValue: NoteEditorModel(note: note, engine: engine))
    }

    var body: some View {
        editor
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if model.note != nil {
                            Button {
                                model.togglePinned()
                            } label: {
                                Label(
                                    model.isPinned ? L10n.notesUnpin : L10n.notesPin,
                                    systemImage: model.isPinned ? "pin.slash" : "pin"
                                )
                            }
                            Button(role: .destructive) {
                                confirmTrash = true
                            } label: {
                                Label(L10n.notesTrash, systemImage: "trash")
                            }
                            Divider()
                        }
                        Toggle(isOn: Binding(get: { model.isCalculatorEnabled }, set: setCalculatorEnabled)) {
                            Label(L10n.editorCalculator, systemImage: "plus.forwardslash.minus")
                        }
                        Divider()
                        Button {
                            copyNote(includingTitle: true)
                        } label: {
                            Label(L10n.editorCopyWithTitle, systemImage: "doc.on.doc")
                        }
                        .disabled(NoteText.clipboardText(of: model.text, includingTitle: true).isEmpty)
                        Button {
                            copyNote(includingTitle: false)
                        } label: {
                            Label(L10n.editorCopyBody, systemImage: "text.alignleft")
                        }
                        .disabled(NoteText.clipboardText(of: model.text, includingTitle: false).isEmpty)
                    } label: {
                        Image(systemName: "line.3.horizontal")
                    }
                    .accessibilityLabel(L10n.editorMenu)
                }
            }
            .safeAreaBar(edge: .bottom) {
                if model.note != nil {
                    NoteVoiceBar(
                        voice: voice,
                        onStart: startVoice,
                        onCancel: cancelVoice,
                        onTogglePause: toggleVoicePause,
                        onSend: { voice?.stopRecording() }
                    )
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }
            }
            .onChange(of: voice?.phase) { _, phase in
                // Processing finished: show the review (or the question or error) full screen.
                switch phase {
                case .some(.review), .some(.clarification), .some(.failed):
                    showVoiceReview = true
                default:
                    break
                }
            }
            .fullScreenCover(isPresented: $showVoiceReview, onDismiss: finishVoice) {
                if let voice {
                    VoiceCommandView(model: voice)
                }
            }
            .onChange(of: model.text) {
                model.textDidChange()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    model.save()
                }
            }
            .onAppear {
                if model.note == nil {
                    isFocused = true
                }
            }
            .onDisappear {
                if !showVoiceReview {
                    // Leaving the note stops a recording in progress.
                    voice?.cancel()
                    voice = nil
                }
                model.save()
            }
            .onReceive(NotificationCenter.default.publisher(for: .notesWillChangeRemotely)) { notification in
                model.remoteChangesWillApply(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: .noteDidChangeRemotely)) { notification in
                if model.remoteChangeDidApply(notification) {
                    deletedElsewhere = true
                }
            }
            .confirmationDialog(L10n.editorTrashConfirm, isPresented: $confirmTrash, titleVisibility: .visible) {
                Button(L10n.editorMoveToTrash, role: .destructive) {
                    model.moveToTrash()
                    dismiss()
                }
            }
            .alert(L10n.editorDeletedElsewhere, isPresented: $deletedElsewhere) {
                Button(L10n.ok) {
                    dismiss()
                }
            }
    }

    /// The plain editor, or in calculator mode a monospaced editor with live line results.
    @ViewBuilder
    private var editor: some View {
        if model.isCalculatorEnabled {
            CalculatorTextEditor(text: $model.text, isFocused: $isCalculatorFocused)
        } else {
            TextEditor(text: $model.text)
                .font(.body)
                .focused($isFocused)
                .padding(.horizontal, 12)
                .scrollDismissesKeyboard(.interactively)
        }
    }

    /// Switches the editor and keeps the keyboard up when it was.
    private func setCalculatorEnabled(_ enabled: Bool) {
        let wasEditing = isFocused || isCalculatorFocused
        isFocused = false
        isCalculatorFocused = false
        model.setCalculatorEnabled(enabled)
        guard wasEditing else {
            return
        }
        Task { @MainActor in
            if enabled {
                isCalculatorFocused = true
            } else {
                isFocused = true
            }
        }
    }

    // MARK: - Copy

    /// Copies the text on screen, including unsaved edits, without the whitespace at either end.
    private func copyNote(includingTitle: Bool) {
        UIPasteboard.general.string = NoteText.clipboardText(of: model.text, includingTitle: includingTitle)
    }

    // MARK: - Voice commands

    /// Starts recording a command that only changes this note.
    private func startVoice() {
        guard voice == nil, let target = model.voiceCommandTarget() else {
            return
        }
        isFocused = false
        isCalculatorFocused = false
        let command = VoiceCommandModel(app: app, focusedNote: target)
        withAnimation(.bouncy) {
            voice = command
        }
        Task {
            await command.startRecording()
        }
    }

    private func toggleVoicePause() {
        guard let voice else {
            return
        }
        if voice.isPaused {
            voice.resumeRecording()
        } else {
            voice.pauseRecording()
        }
    }

    private func cancelVoice() {
        voice?.cancel()
        withAnimation(.bouncy) {
            voice = nil
        }
    }

    /// The review was closed (cancelled or saved): back to the note with the saved text.
    private func finishVoice() {
        voice?.cancel()
        voice = nil
        model.reloadSavedContent()
    }
}
