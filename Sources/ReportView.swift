// Copyright (C) 2027 chayanutTh
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct ReportView: View {
    @ObservedObject var draft: ReportDraft
    let close: () -> Void
    @Environment(\.language) private var language
    @Environment(\.colorScheme) private var scheme
    @State private var copied = false
    private var words: Strings { language.strings }
    private var p: Palette { scheme == .dark ? .dark : .light }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if draft.phase == .sent { thanks } else { form }
        }
        .foregroundStyle(p.ink.ui)
        .padding(.horizontal, 30).padding(.top, 14).padding(.bottom, 24)
        .frame(width: 500, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(LinearGradient(colors: [p.boardTop.ui, p.boardBottom.ui], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .onChange(of: draft.report) { _ in copied = false }
    }

    private var thanks: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label {
                VStack(alignment: .leading, spacing: 6) {
                    Text(words.sent).uiFont(15, .semibold)
                    Text(words.sentNote).uiFont(12).foregroundStyle(p.inkSoft.ui).fixedSize(horizontal: false, vertical: true)
                }
            } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(p.glaze.ui) }
            HStack { Spacer(); Button(words.done, action: close).keyboardShortcut(.defaultAction) }
        }
        .uiFont(13)
    }

    @ViewBuilder private var form: some View {
        let busy = draft.phase == .sending
        VStack(alignment: .leading, spacing: 6) {
            Text(words.whatHappened).uiFont(14, .semibold)
            TextEditor(text: $draft.text)
                .uiFont(13).scrollContentBackground(.hidden).padding(6).frame(height: 130)
                .background(field)
                .accessibilityLabel(words.whatHappened)
            if draft.report.textLength > Report.maxText {
                warning(words.tooLong(Fmt.whole(Double(draft.report.textLength), language), Fmt.whole(Double(Report.maxText), language)))
            }
        }
        .disabled(busy)
        // Nobody to reply to a copied report, and its text may well end up in public.
        if draft.address != nil { VStack(alignment: .leading, spacing: 6) {
            Text(words.contact).uiFont(13, .semibold)
            TextField("", text: $draft.contact, prompt: Text(words.contactHint))
                .textFieldStyle(.plain).uiFont(13).padding(.horizontal, 10).padding(.vertical, 7)
                .background(field)
                .accessibilityLabel(words.contact)
            if draft.contact.unicodeScalars.count > Report.maxContact { warning(words.contactTooLong) }
            Text(words.contactPrivate).uiFont(12).foregroundStyle(p.inkSoft.ui).fixedSize(horizontal: false, vertical: true)
        }
        .disabled(busy) }
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $draft.includeDiagnostics) { Text(words.attach).uiFont(13, .semibold) }.toggleStyle(.switch).controlSize(.small).disabled(busy)
            details.opacity(draft.includeDiagnostics ? 1 : 0.4).accessibilityHidden(!draft.includeDiagnostics)
        }
        if draft.address != nil {
            Label { Text(words.reportPrivacy).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "globe").foregroundStyle(p.copper.ui) }
                .uiFont(13, .semibold)
        } else { Text(words.reportNoAddress).uiFont(12, .semibold).fixedSize(horizontal: false, vertical: true) }
        if case .failed(let why) = draft.phase { warning(message(why)) }
        HStack(spacing: 10) {
            if busy { ProgressView().controlSize(.small); Text(words.sending).uiFont(13) }
            Spacer()
            Button(copied ? words.copied : words.copyReport) {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(draft.report.plain, forType: .string)
            }
            .disabled(draft.report.trimmed.isEmpty)
            if draft.address != nil {
                Button(failed ? words.tryAgain : words.send) { draft.send() }.keyboardShortcut(.return, modifiers: .command).disabled(!draft.ready)
            }
        }
        .uiFont(13)
    }
    private var failed: Bool { if case .failed = draft.phase { true } else { false } }
    private var field: some View {
        RoundedRectangle(cornerRadius: 8).fill(p.well.ui.opacity(scheme == .dark ? 0.8 : 0.45)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.wellEdge.ui))
    }
    private func warning(_ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.copper.ui) }
            .uiFont(12, .semibold)
    }
    /// Exactly what is attached, value for value.
    private var details: some View {
        let d = draft.diagnostics, name = Language(rawValue: d.language)?.name ?? d.language
        let rows = [(words.appVersion, d.app), (words.model, d.model), (words.chip, d.chip), ("macOS", d.macOS), (words.language, name),
                    (words.unavailableSensors, d.unavailable.isEmpty ? words.none : d.unavailable.map(words.sensor).joined(separator: ", "))]
        return Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 4) {
            ForEach(rows, id: \.0) { r in
                GridRow {
                    Text(r.0).foregroundStyle(p.inkSoft.ui)
                    Text(r.1).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .uiFont(12)
    }
    private func message(_ f: Delivery.Failure) -> String {
        switch f {
        case .offline: words.failOffline
        case .timedOut: words.failTimeout
        case .tooMany: words.failTooMany
        case .refused: words.failRefused
        case .server: words.failServer
        }
    }
}
