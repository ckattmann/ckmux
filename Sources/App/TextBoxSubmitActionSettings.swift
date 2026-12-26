import Foundation

extension TerminalTextBoxInputSettings {
    static func submitActions(defaults: UserDefaults = .standard) -> [TextBoxSubmitAction] {
        if let data = defaults.data(forKey: submitActionsKey),
           let decoded = try? JSONDecoder().decode([TextBoxSubmitAction].self, from: data) {
            return TextBoxSubmitAction.normalizedCatalog(decoded)
        }
        return submitActions(configuredJSON: defaults.string(forKey: submitActionsKey))
    }

    static func submitActions(configuredJSON raw: String?) -> [TextBoxSubmitAction] {
        guard let raw,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([TextBoxSubmitAction].self, from: data) else {
            return TextBoxSubmitAction.selectableActions
        }
        return TextBoxSubmitAction.normalizedCatalog(decoded)
    }

    static func rememberedSubmitActionIDValue(defaults: UserDefaults = .standard) -> String? {
        guard let remembered = defaults.string(forKey: lastSelectedSubmitActionKey),
              !remembered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        guard defaults.string(forKey: lastSelectedSubmitActionDefaultKey) == defaultSubmitActionConfigurationSnapshot(defaults: defaults),
              submitActions(defaults: defaults).contains(where: { $0.id == remembered }) else {
            defaults.removeObject(forKey: lastSelectedSubmitActionKey)
            defaults.removeObject(forKey: lastSelectedSubmitActionDefaultKey)
            return nil
        }
        return remembered
    }

    static func rememberSubmitActionID(_ id: String, defaults: UserDefaults = .standard) -> Bool {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              submitActions(defaults: defaults).contains(where: { $0.id == id }) else {
            return false
        }
        defaults.set(id, forKey: lastSelectedSubmitActionKey)
        defaults.set(defaultSubmitActionConfigurationSnapshot(defaults: defaults), forKey: lastSelectedSubmitActionDefaultKey)
        return true
    }

    private static func defaultSubmitActionConfigurationSnapshot(defaults: UserDefaults) -> String {
        guard defaults.object(forKey: defaultSubmitActionKey) != nil else { return "unset" }
        return "set:\(defaults.string(forKey: defaultSubmitActionKey) ?? "")"
    }
}
