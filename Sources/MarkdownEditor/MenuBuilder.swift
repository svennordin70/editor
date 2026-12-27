// Vidar Editor

import AppKit

@MainActor
final class MenuBuilder {
  private weak var appDelegate: AppDelegate?

  init(appDelegate: AppDelegate) {
    self.appDelegate = appDelegate
  }

  func buildMainMenu() -> NSMenu {
    let mainMenu = NSMenu()
    mainMenu.addItem(appMenuItem())
    mainMenu.addItem(fileMenuItem())
    mainMenu.addItem(editMenuItem())
    mainMenu.addItem(outlineMenuItem())
    mainMenu.addItem(viewMenuItem())
    mainMenu.addItem(windowMenuItem())
    mainMenu.addItem(helpMenuItem())
    return mainMenu
  }

  private func appMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: AppConstants.applicationName)

    menu.addItem(
      item(
        "About \(AppConstants.applicationName)", action: #selector(AppDelegate.showAbout(_:)),
        target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Settings…", action: #selector(AppDelegate.showPreferences(_:)), key: ",",
        modifiers: [.command], target: appDelegate))
    menu.addItem(.separator())

    let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
    let servicesMenu = NSMenu(title: "Services")
    servicesItem.submenu = servicesMenu
    NSApp.servicesMenu = servicesMenu
    menu.addItem(servicesItem)

    menu.addItem(.separator())
    menu.addItem(
      item(
        "Hide \(AppConstants.applicationName)", action: #selector(NSApplication.hide(_:)), key: "h",
        modifiers: [.command], target: NSApp))
    menu.addItem(
      item(
        "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), key: "h",
        modifiers: [.command, .option], target: NSApp))
    menu.addItem(
      item("Show All", action: #selector(NSApplication.unhideAllApplications(_:)), target: NSApp))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Quit \(AppConstants.applicationName)", action: #selector(NSApplication.terminate(_:)),
        key: "q", modifiers: [.command], target: NSApp))

    root.submenu = menu
    return root
  }

  private func fileMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "File")

    menu.addItem(
      item(
        "New", action: #selector(AppDelegate.newDocument(_:)), key: "n", modifiers: [.command],
        target: appDelegate))
    menu.addItem(
      item(
        "New Tab", action: #selector(AppDelegate.newTab(_:)), key: "t", modifiers: [.command],
        target: appDelegate))
    menu.addItem(
      item(
        "New Window", action: #selector(AppDelegate.newWindow(_:)), key: "n",
        modifiers: [.command, .shift], target: appDelegate))
    menu.addItem(
      item(
        "Open…", action: #selector(AppDelegate.openDocument(_:)), key: "o", modifiers: [.command],
        target: appDelegate))

    let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
    recentItem.submenu = appDelegate?.recentDocumentsMenu
    menu.addItem(recentItem)
    menu.addItem(.separator())
    menu.addItem(item("New Project…", action: #selector(AppDelegate.newProject(_:)), target: appDelegate))
    menu.addItem(
      item(
        "Open Project Folder…", action: #selector(AppDelegate.openProjectFolder(_:)), key: "o",
        modifiers: [.command, .shift], target: appDelegate))
    let projects = NSMenuItem(title: "Open Recent Project", action: nil, keyEquivalent: "")
    projects.submenu = appDelegate?.recentProjectsMenu
    menu.addItem(projects)

    menu.addItem(.separator())
    menu.addItem(
      item(
        "Close", action: #selector(NSWindow.performClose(_:)), key: "w", modifiers: [.command],
        target: nil))
    menu.addItem(
      item(
        "Close Window", action: #selector(AppDelegate.closeWindow(_:)), key: "w",
        modifiers: [.command, .shift], target: appDelegate))
    menu.addItem(
      item(
        "Save", action: #selector(NSDocument.save(_:)), key: "s", modifiers: [.command], target: nil
      ))
    menu.addItem(
      item(
        "Save As…", action: #selector(NSDocument.saveAs(_:)), key: "s",
        modifiers: [.command, .shift], target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Print…", action: #selector(AppDelegate.printCurrentDocument(_:)), key: "p",
        modifiers: [.command], target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Rename…", action: #selector(AppDelegate.renameCurrentDocument(_:)),
        target: appDelegate))

    root.submenu = menu
    return root
  }

  private func editMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "Edit")

    menu.addItem(
      item("Undo", action: Selector(("undo:")), key: "z", modifiers: [.command], target: nil))
    menu.addItem(
      item(
        "Redo", action: Selector(("redo:")), key: "z", modifiers: [.command, .shift], target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item("Cut", action: #selector(NSText.cut(_:)), key: "x", modifiers: [.command], target: nil))
    menu.addItem(
      item("Copy", action: #selector(NSText.copy(_:)), key: "c", modifiers: [.command], target: nil)
    )
    menu.addItem(
      item(
        "Paste", action: #selector(NSText.paste(_:)), key: "v", modifiers: [.command], target: nil))
    menu.addItem(
      item(
        "Select All", action: #selector(NSText.selectAll(_:)), key: "a", modifiers: [.command],
        target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Insert Link…", action: #selector(EditorTextView.insertMarkdownLink(_:)), key: "k",
        modifiers: [.command], target: nil))
    menu.addItem(.separator())

    let findItem = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
    let findMenu = NSMenu(title: "Find")
    findMenu.addItem(
      finderItem("Find…", action: .showFindInterface, key: "f", modifiers: [.command]))
    findMenu.addItem(
      finderItem(
        "Find and Replace…", action: .showReplaceInterface, key: "f",
        modifiers: [.command, .option]))
    findMenu.addItem(finderItem("Find Next", action: .nextMatch, key: "g", modifiers: [.command]))
    findMenu.addItem(
      finderItem("Find Previous", action: .previousMatch, key: "g", modifiers: [.command, .shift]))
    findMenu.addItem(
      finderItem(
        "Use Selection for Find", action: .setSearchString, key: "e", modifiers: [.command]))
    findItem.submenu = findMenu
    menu.addItem(findItem)

    root.submenu = menu
    return root
  }

  private func outlineMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "Outline")

    menu.addItem(
      item(
        "Start Outline Mode", action: #selector(AppDelegate.toggleOutlineMode(_:)), key: "l",
        modifiers: [.command], target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Indent Outline", action: #selector(AppDelegate.indentOutline(_:)), key: "i",
        modifiers: [.command], target: appDelegate))
    menu.addItem(
      item(
        "Outdent Outline", action: #selector(AppDelegate.outdentOutline(_:)), key: "u",
        modifiers: [.command], target: appDelegate))

    root.submenu = menu
    return root
  }

  private func viewMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "View")
    menu.addItem(item("Show Tab Bar", action: #selector(NSWindow.toggleTabBar(_:)), target: nil))
    menu.addItem(
      item(
        "Show All Tabs", action: #selector(NSWindow.toggleTabOverview(_:)), key: "\\",
        modifiers: [.command, .shift], target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Customize Toolbar…", action: #selector(NSWindow.runToolbarCustomizationPalette(_:)),
        target: nil))
    menu.addItem(
      item(
        "Show Toolbar", action: #selector(NSWindow.toggleToolbarShown(_:)), key: "t",
        modifiers: [.command, .option], target: nil))
    menu.addItem(
      item(
        "Show Open Files Sidebar", action: #selector(AppDelegate.toggleOpenFilesSidebar(_:)),
        key: "s", modifiers: [.command, .option], target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Zoom In", action: #selector(AppDelegate.zoomIn(_:)), key: "+", modifiers: [.command],
        target: appDelegate))
    menu.addItem(
      item(
        "Zoom Out", action: #selector(AppDelegate.zoomOut(_:)), key: "-", modifiers: [.command],
        target: appDelegate))
    menu.addItem(
      item(
        "Actual Size", action: #selector(AppDelegate.actualSize(_:)), key: "0",
        modifiers: [.command],
        target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Center Current Line", action: #selector(AppDelegate.centerCurrentLine(_:)),
        target: appDelegate))
    menu.addItem(
      item(
        "Show Line Numbers", action: #selector(AppDelegate.toggleLineNumbers(_:)),
        target: appDelegate))
    menu.addItem(
      item(
        "Enable Vim Mode", action: #selector(AppDelegate.toggleVimMode(_:)), key: "v",
        modifiers: [.command, .shift], target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), key: "f",
        modifiers: [.command, .control], target: nil))
    root.submenu = menu
    return root
  }

  private func windowMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "Window")
    menu.addItem(
      item("Name Window…", action: #selector(AppDelegate.nameWindow(_:)), target: appDelegate))
    menu.addItem(.separator())
    menu.addItem(
      item(
        "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m",
        modifiers: [.command], target: nil))
    menu.addItem(item("Zoom", action: #selector(NSWindow.performZoom(_:)), target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item("Merge All Windows", action: #selector(NSWindow.mergeAllWindows(_:)), target: nil))
    menu.addItem(
      item(
        "Select Next Tab", action: #selector(NSWindow.selectNextTab(_:)), key: "]",
        modifiers: [.command, .shift], target: nil))
    menu.addItem(
      item(
        "Select Previous Tab", action: #selector(NSWindow.selectPreviousTab(_:)), key: "[",
        modifiers: [.command, .shift], target: nil))
    menu.addItem(
      item(
        "Move Tab to New Window", action: #selector(NSWindow.moveTabToNewWindow(_:)), target: nil))
    menu.addItem(.separator())
    menu.addItem(
      item("Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), target: NSApp)
    )

    NSApp.windowsMenu = menu
    root.submenu = menu
    return root
  }

  private func helpMenuItem() -> NSMenuItem {
    let root = NSMenuItem()
    let menu = NSMenu(title: "Help")
    menu.addItem(
      item(
        "\(AppConstants.applicationName) Help", action: #selector(AppDelegate.showHelp(_:)),
        target: appDelegate)
    )
    menu.addItem(.separator())
    menu.addItem(
      item("Outline Mode", action: #selector(AppDelegate.showOutlineHelp(_:)), target: appDelegate)
    )
    menu.addItem(
      item("Vim Keys", action: #selector(AppDelegate.showVimHelp(_:)), target: appDelegate)
    )
    menu.addItem(
      item(
        "App & Keyboard Shortcuts", action: #selector(AppDelegate.showAppHelp(_:)),
        target: appDelegate)
    )
    NSApp.helpMenu = menu
    root.submenu = menu
    return root
  }

  private func finderItem(
    _ title: String,
    action: NSTextFinder.Action,
    key: String,
    modifiers: NSEvent.ModifierFlags
  ) -> NSMenuItem {
    let menuItem = item(
      title,
      action: #selector(NSTextView.performTextFinderAction(_:)),
      key: key,
      modifiers: modifiers,
      target: nil
    )
    menuItem.tag = action.rawValue
    return menuItem
  }

  private func item(
    _ title: String,
    action: Selector?,
    key: String = "",
    modifiers: NSEvent.ModifierFlags = [],
    target: AnyObject?
  ) -> NSMenuItem {
    let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
    menuItem.keyEquivalentModifierMask = modifiers
    menuItem.target = target
    return menuItem
  }
}
