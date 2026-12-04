import Foundation
import UIKit
import UniformTypeIdentifiers
import TelegramCore

/// EblanGramm: list of local JavaScript plugins (add .js files, turn them on or off, read the log).
final class EblanPluginsViewController: UITableViewController, UIDocumentPickerDelegate {
    private var names: [String] = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.title = "Плагины"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(self.addPressed))
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        EblanPlugins.installExampleIfNeeded()
        self.reload()
    }
    
    private func reload() {
        self.names = EblanPlugins.pluginFileNames()
        self.tableView.reloadData()
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return max(1, self.names.count)
        case 1:
            return 3
        default:
            return 0
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Файлы .js"
        case 1:
            return "Действия"
        default:
            return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 2 {
            return "Плагин — это файл .js. Он может объявить onOutgoingMessage(text) и вернуть новый текст исходящего сообщения, onIncomingMessage(text, peerId) — только читать входящие, и писать в журнал через console.log. У плагинов нет доступа к сети, файлам и экрану. Если плагин думает дольше 0,5 с, сообщение уйдёт без изменений. Пример example-eblan.js выключен по умолчанию. Свайп влево — удалить."
        }
        return nil
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.textLabel?.textColor = UIColor.label
        cell.selectionStyle = .default
        if indexPath.section == 0 {
            if self.names.isEmpty {
                cell.textLabel?.text = "Плагинов пока нет — нажми «+»"
                cell.textLabel?.textColor = UIColor.secondaryLabel
                cell.selectionStyle = .none
            } else {
                let name = self.names[indexPath.row]
                cell.textLabel?.text = name
                cell.selectionStyle = .none
                let toggle = UISwitch()
                toggle.isOn = EblanPlugins.isEnabled(name: name)
                toggle.tag = indexPath.row
                toggle.addTarget(self, action: #selector(self.toggleChanged(_:)), for: .valueChanged)
                cell.accessoryView = toggle
            }
        } else {
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "Добавить файл .js"
            case 1:
                cell.textLabel?.text = "Журнал (console.log)"
            default:
                cell.textLabel?.text = "Очистить журнал"
            }
            cell.textLabel?.textColor = UIColor.systemBlue
        }
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else {
            return
        }
        switch indexPath.row {
        case 0:
            self.addPressed()
        case 1:
            self.showLog()
        default:
            EblanPlugins.clearLog()
        }
    }
    
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 0 && !self.names.isEmpty
    }
    
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, indexPath.section == 0, indexPath.row < self.names.count else {
            return
        }
        EblanPlugins.removePlugin(name: self.names[indexPath.row])
        self.reload()
    }
    
    @objc private func toggleChanged(_ sender: UISwitch) {
        guard sender.tag >= 0, sender.tag < self.names.count else {
            return
        }
        EblanPlugins.setEnabled(name: self.names[sender.tag], sender.isOn)
    }
    
    @objc private func addPressed() {
        var types: [UTType] = [UTType.javaScript, UTType.plainText]
        if let jsType = UTType(filenameExtension: "js") {
            types.append(jsType)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = true
        self.present(picker, animated: true, completion: nil)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var added = 0
        for url in urls {
            if EblanPlugins.importPlugin(from: url) {
                added += 1
            }
        }
        self.reload()
        let alert = UIAlertController(title: "Плагины", message: added > 0 ? "Добавлено: \(added). Плагин сразу включён." : "Не удалось добавить файл (нужен текстовый .js до 1 МБ).", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
        self.present(alert, animated: true, completion: nil)
    }
    
    private func showLog() {
        let controller = UIViewController()
        controller.title = "Журнал"
        let textView = UITextView()
        textView.isEditable = false
        textView.font = UIFont.monospacedSystemFont(ofSize: 12.0, weight: .regular)
        let log = EblanPlugins.log()
        textView.text = log.isEmpty ? "Пусто. Журнал хранится до перезапуска приложения." : log
        controller.view = textView
        self.navigationController?.pushViewController(controller, animated: true)
    }
}
