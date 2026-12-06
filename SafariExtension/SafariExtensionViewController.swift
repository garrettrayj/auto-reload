//
//  SafariExtensionViewController.swift
//  SafariExtension
//
//  SPDX-License-Identifier: MIT
//

import AppKit
import AutoReloadCore
import SafariServices
import SwiftUI

/// Hosts the SwiftUI `PopoverView` inside Safari's extension popover with proper Auto Layout.
@MainActor
final class SafariExtensionViewController: SFSafariExtensionViewController {
    static let shared = SafariExtensionViewController()

    private lazy var hostingController = NSHostingController(
        rootView: PopoverView(model: ExtensionCoordinator.shared.popoverModel)
    )

    override func loadView() {
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        self.view = containerView

        addChild(hostingController)
        let hostedView = hostingController.view
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(hostedView)

        NSLayoutConstraint.activate([
            hostedView.topAnchor.constraint(equalTo: containerView.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            hostedView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor)
        ])

        updatePreferredContentSize()
    }

    func updatePreferredContentSize() {
        guard isViewLoaded else { return }
        hostingController.view.layoutSubtreeIfNeeded()
        let fittingSize = hostingController.view.fittingSize
        if fittingSize.width > 0 && fittingSize.height > 0 {
            preferredContentSize = fittingSize
        }
    }
}
