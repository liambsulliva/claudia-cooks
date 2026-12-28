//
//  RecipeLibraryDirectoryWatcher.swift
//  claudia-cooks-ios
//

import Foundation
import UIKit

//* reports recipes added, changed or deleted in the Files app, with the same calls as the Mac's watcher
final class RecipeLibraryDirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var observer: NSObjectProtocol?

    init(libraryURL: URL, onChange: @escaping () -> Void) {
        try? FileManager.default.createDirectory(at: libraryURL, withIntermediateDirectories: true)
        let folder = open(libraryURL.path, O_EVTONLY)
        if folder >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: .main)
            source.setEventHandler { onChange() }
            source.setCancelHandler { close(folder) }
            source.resume()
            self.source = source
        }
        // an edit inside a file doesn't touch the folder, so everything is read again on return
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in onChange() }
    }

    deinit {
        source?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}
