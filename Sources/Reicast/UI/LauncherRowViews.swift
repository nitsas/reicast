import AppKit
import ReicastCore

public enum DisplayRow: Equatable {
    case calculator(CalculatorResult)
    case item(ScoredCatalogItem)
}

/// Custom table row view that renders a rounded Raycast-style highlight pill without macOS's default blue selection bar.
public final class LauncherTableRowView: NSTableRowView {
    override public var isEmphasized: Bool {
        get { true }
        set {}
    }

    override public func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let pillRect = bounds.insetBy(dx: 8, dy: 2)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 9, yRadius: 9)
        NSColor.white.withAlphaComponent(0.12).setFill()
        path.fill()

        let strokePath = NSBezierPath(roundedRect: pillRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 8.5, yRadius: 8.5)
        NSColor.white.withAlphaComponent(0.14).setStroke()
        strokePath.lineWidth = 1.0
        strokePath.stroke()
    }
}

/// Row cell rendering a catalog item (App, System Setting, or System Command) with running status dot, alias pills, and shortcut badge.
public final class CatalogItemCellView: NSTableCellView {
    public static let identifier = NSUserInterfaceItemIdentifier("CatalogItemCellView")

    private let iconView = NSImageView()
    private let runningDot = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let aliasStack = NSStackView()
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "")

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown

        runningDot.translatesAutoresizingMaskIntoConstraints = false
        runningDot.wantsLayer = true
        runningDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        runningDot.layer?.cornerRadius = 3.5
        runningDot.layer?.borderWidth = 1.0
        runningDot.layer?.borderColor = NSColor.black.withAlphaComponent(0.65).cgColor

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.95)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        aliasStack.translatesAutoresizingMaskIntoConstraints = false
        aliasStack.orientation = .horizontal
        aliasStack.spacing = 4
        aliasStack.alignment = .centerY

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = NSColor.white.withAlphaComponent(0.42)
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.setContentCompressionResistancePriority(.init(200), for: .horizontal)

        kindLabel.translatesAutoresizingMaskIntoConstraints = false
        kindLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        kindLabel.textColor = NSColor.white.withAlphaComponent(0.45)
        kindLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutLabel.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        shortcutLabel.textColor = NSColor.white.withAlphaComponent(0.32)
        shortcutLabel.alignment = .right
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(runningDot)
        addSubview(titleLabel)
        addSubview(aliasStack)
        addSubview(subtitleLabel)
        addSubview(kindLabel)
        addSubview(shortcutLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),

            runningDot.widthAnchor.constraint(equalToConstant: 7),
            runningDot.heightAnchor.constraint(equalToConstant: 7),
            runningDot.trailingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 1),
            runningDot.bottomAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 1),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            aliasStack.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 8),
            aliasStack.centerYAnchor.constraint(equalTo: centerYAnchor),

            subtitleLabel.leadingAnchor.constraint(equalTo: aliasStack.trailingAnchor, constant: 8),
            subtitleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: kindLabel.leadingAnchor, constant: -12),

            kindLabel.trailingAnchor.constraint(equalTo: shortcutLabel.leadingAnchor, constant: -10),
            kindLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.widthAnchor.constraint(equalToConstant: 26)
        ])
    }

    @MainActor
    public func configure(with scored: ScoredCatalogItem, shortcutIndex: Int?) {
        let item = scored.item
        iconView.image = IconCache.shared.icon(for: item)
        runningDot.isHidden = !item.isRunning
        titleLabel.stringValue = item.title

        if item.kind == .application {
            subtitleLabel.stringValue = item.isRunning ? "Running" : ""
            subtitleLabel.textColor = item.isRunning
                ? NSColor.systemGreen.withAlphaComponent(0.85)
                : NSColor.white.withAlphaComponent(0.42)
        } else {
            subtitleLabel.stringValue = item.subtitle != item.kind.displayBadge ? item.subtitle : ""
            subtitleLabel.textColor = NSColor.white.withAlphaComponent(0.42)
        }

        kindLabel.stringValue = item.kind.displayBadge

        if let idx = shortcutIndex, (1...9).contains(idx) {
            shortcutLabel.stringValue = "⌘\(idx)"
        } else {
            shortcutLabel.stringValue = ""
        }

        // Rebuild alias badges
        aliasStack.arrangedSubviews.forEach {
            aliasStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let highlightedAlias: String? = {
            switch scored.reason {
            case .exactAlias(let a), .prefixAlias(let a): return a
            default: return nil
            }
        }()

        for alias in scored.aliases.prefix(3) {
            let isMatched = (alias == highlightedAlias)
            aliasStack.addArrangedSubview(Self.makeAliasPill(alias, highlighted: isMatched))
        }
    }

    private static func makeAliasPill(_ text: String, highlighted: Bool) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.wantsLayer = true
        container.layer?.cornerRadius = 5
        container.layer?.backgroundColor = highlighted
            ? NSColor(calibratedRed: 0.92, green: 0.34, blue: 0.38, alpha: 0.30).cgColor
            : NSColor.white.withAlphaComponent(0.10).cgColor
        container.layer?.borderWidth = 1
        container.layer?.borderColor = highlighted
            ? NSColor(calibratedRed: 0.95, green: 0.44, blue: 0.48, alpha: 0.65).cgColor
            : NSColor.white.withAlphaComponent(0.16).cgColor

        let label = NSTextField(labelWithString: text)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        label.textColor = highlighted
            ? NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.78, alpha: 1.0)
            : NSColor.white.withAlphaComponent(0.72)

        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -1.5)
        ])
        return container
    }
}

/// Raycast-style split Calculator card cell rendered at the top of the results list when an expression is evaluated.
public final class CalculatorCellView: NSTableCellView {
    public static let identifier = NSUserInterfaceItemIdentifier("CalculatorCellView")

    private let cardContainer = NSView()
    private let exprValueLabel = NSTextField(labelWithString: "")
    private let exprCaptionLabel = NSTextField(labelWithString: "Expression")
    private let arrowLabel = NSTextField(labelWithString: "→")
    private let answerValueLabel = NSTextField(labelWithString: "")
    private let answerCaptionLabel = NSTextField(labelWithString: "Result")

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.wantsLayer = true
        cardContainer.layer?.cornerRadius = 10
        cardContainer.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.045).cgColor
        cardContainer.layer?.borderWidth = 1
        cardContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor

        exprValueLabel.translatesAutoresizingMaskIntoConstraints = false
        exprValueLabel.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
        exprValueLabel.textColor = NSColor.white.withAlphaComponent(0.82)
        exprValueLabel.alignment = .center
        exprValueLabel.lineBreakMode = .byTruncatingMiddle

        exprCaptionLabel.translatesAutoresizingMaskIntoConstraints = false
        exprCaptionLabel.font = .systemFont(ofSize: 11, weight: .medium)
        exprCaptionLabel.textColor = NSColor.white.withAlphaComponent(0.40)
        exprCaptionLabel.alignment = .center

        arrowLabel.translatesAutoresizingMaskIntoConstraints = false
        arrowLabel.font = .systemFont(ofSize: 18, weight: .regular)
        arrowLabel.textColor = NSColor.white.withAlphaComponent(0.32)
        arrowLabel.alignment = .center

        answerValueLabel.translatesAutoresizingMaskIntoConstraints = false
        answerValueLabel.font = .monospacedSystemFont(ofSize: 22, weight: .bold)
        answerValueLabel.textColor = NSColor(calibratedRed: 0.45, green: 0.86, blue: 1.0, alpha: 1.0)
        answerValueLabel.alignment = .center
        answerValueLabel.lineBreakMode = .byTruncatingTail

        answerCaptionLabel.translatesAutoresizingMaskIntoConstraints = false
        answerCaptionLabel.font = .systemFont(ofSize: 11, weight: .medium)
        answerCaptionLabel.textColor = NSColor.white.withAlphaComponent(0.45)
        answerCaptionLabel.alignment = .center

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor

        addSubview(cardContainer)
        cardContainer.addSubview(exprValueLabel)
        cardContainer.addSubview(exprCaptionLabel)
        cardContainer.addSubview(divider)
        cardContainer.addSubview(arrowLabel)
        cardContainer.addSubview(answerValueLabel)
        cardContainer.addSubview(answerCaptionLabel)

        NSLayoutConstraint.activate([
            cardContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            cardContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            cardContainer.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            cardContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),

            divider.centerXAnchor.constraint(equalTo: cardContainer.centerXAnchor),
            divider.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 10),
            divider.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10),
            divider.widthAnchor.constraint(equalToConstant: 1),

            arrowLabel.centerXAnchor.constraint(equalTo: cardContainer.centerXAnchor),
            arrowLabel.centerYAnchor.constraint(equalTo: cardContainer.centerYAnchor),

            exprValueLabel.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 16),
            exprValueLabel.trailingAnchor.constraint(equalTo: arrowLabel.leadingAnchor, constant: -14),
            exprValueLabel.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 14),

            exprCaptionLabel.centerXAnchor.constraint(equalTo: exprValueLabel.centerXAnchor),
            exprCaptionLabel.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10),

            answerValueLabel.leadingAnchor.constraint(equalTo: arrowLabel.trailingAnchor, constant: 14),
            answerValueLabel.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -16),
            answerValueLabel.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 12),

            answerCaptionLabel.centerXAnchor.constraint(equalTo: answerValueLabel.centerXAnchor),
            answerCaptionLabel.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10)
        ])
    }

    public func configure(with result: CalculatorResult) {
        exprValueLabel.stringValue = result.expressionSummary
        answerValueLabel.stringValue = result.formattedAnswer
        answerCaptionLabel.stringValue = "\(result.subtitle)  •  ↵ Use Answer"
    }
}
