import AppKit

/// Mattoni comuni a Impostazioni e finestra di benvenuto: gruppi arrotondati con righe titolo, sottotitolo e controllo.
extension NSWindowController {
    static func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 20, weight: .bold)
        return label
    }

    static func subtitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11.5)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    static func roundedBox(_ inner: NSView) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = .zero
        inner.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(inner)
        if let container = box.contentView {
            NSLayoutConstraint.activate([
                inner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                inner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                inner.topAnchor.constraint(equalTo: container.topAnchor),
                inner.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
        return box
    }

    func group(_ header: String?, _ rows: [NSView]) -> NSView {
        var views: [NSView] = []
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = NSBox()
                line.boxType = .separator
                views.append(line)
            }
            views.append(row)
        }
        let list = NSStackView(views: views)
        list.orientation = .vertical
        list.spacing = 0
        for view in views {
            view.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        let box = Self.roundedBox(list)
        guard let header else { return box }
        let label = NSTextField(labelWithString: header)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [label, box])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        box.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    func row(_ title: String, _ subtitle: String?, _ control: NSView) -> NSView {
        row(title, label: subtitle.map { Self.subtitle($0) }, control)
    }

    func row(_ title: String, label subtitleLabel: NSTextField?, _ control: NSView) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13)
        let texts = NSStackView(views: [titleLabel] + (subtitleLabel.map { [$0] } ?? []))
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [texts, spacer, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return row
    }
}
