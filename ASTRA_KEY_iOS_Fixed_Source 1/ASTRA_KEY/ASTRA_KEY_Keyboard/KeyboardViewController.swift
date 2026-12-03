import SwiftUI
import UIKit

/// Genuine Apple Custom Keyboard Extension entry point.
/// Respects all iOS keyboard extension constraints: no AccessibilityService,
/// strict secure-field blocking, graceful handling of unavailable document context or Open Access.
public final class KeyboardViewController: UIInputViewController {
    private var viewModel: KeyboardViewModel?
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var proxyAdapter: DocumentProxyAdapter?

    public override func viewDidLoad() {
        super.viewDidLoad()

        // Weak capture: if a late AI callback touches the proxy after the keyboard was dismissed,
        // calls become no-ops instead of crashing the extension.
        let adapter = DocumentProxyAdapter { [weak self] in
            self?.textDocumentProxy
        }
        self.proxyAdapter = adapter

        let vm = KeyboardViewModel(
            proxy: adapter,
            hasFullAccess: self.hasFullAccess,
            needsInputModeSwitchKey: self.needsInputModeSwitchKey
        )
        vm.onAdvanceInputMode = { [weak self] in
            self?.advanceToNextInputMode()
        }
        self.viewModel = vm

        let rootView = KeyboardRootView(viewModel: vm)
        let hosting = UIHostingController(rootView: rootView)
        // Let the keyboard height follow the SwiftUI content (AI preview bar, emoji panel, …);
        // otherwise rows are squeezed or clipped when the content grows.
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear

        addChild(hosting)
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hosting.didMove(toParent: self)
        self.hostingController = hosting
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel?.reloadSettings()
        viewModel?.hasFullAccess = self.hasFullAccess
        viewModel?.needsInputModeSwitchKey = self.needsInputModeSwitchKey
        viewModel?.refreshContext()
        viewModel?.prepareHaptics()
    }

    public override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        if let viewModel {
            // Assign only on change: @Published re-renders the whole keyboard on every assignment.
            if viewModel.hasFullAccess != hasFullAccess { viewModel.hasFullAccess = hasFullAccess }
            if viewModel.needsInputModeSwitchKey != needsInputModeSwitchKey {
                viewModel.needsInputModeSwitchKey = needsInputModeSwitchKey
            }
        }
        viewModel?.refreshContext()
    }

    public override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        viewModel?.refreshContext()
    }
}
