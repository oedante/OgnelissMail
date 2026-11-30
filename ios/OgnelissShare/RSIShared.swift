// Ogneliss: копия файла ReceiveSharingIntentPlugin.swift (только константы, SharedMediaFile и SharedMediaType; часть приложения с Flutter не нужна расширению) из пакета receive_sharing_intent 1.9.0
// (https://pub.dev/packages/receive_sharing_intent, Apache License 2.0 —
// текст лицензии в приложении: «Настройки → О приложении → Тексты лицензий»).
// Без изменений. Зачем копия (30.11.2026): с 1.9.0 пакет — только Swift
// Package Manager; подключённый к цели OgnelissShare отдельным пакетом, он
// дублировал пакет, который Flutter подключает приложению («multiple similar
// targets 'receive_sharing_intent'», «Conflicting identity for
// flutterframework»). Расширению нужен только этот код (UIKit, без Flutter),
// поэтому он здесь, а версия пакета закреплена в pubspec.yaml — формат
// передачи (ключи и JSON в группе group.com.ogneliss.mail) должен совпадать с
// частью пакета в приложении. Обновляя пакет, обновите и эти файлы.

import Foundation
import UniformTypeIdentifiers

public let kSchemePrefix = "ShareMedia"
public let kUserDefaultsKey = "ShareKey"
public let kUserDefaultsMessageKey = "ShareMessageKey"
public let kAppGroupIdKey = "AppGroupId"


public class SharedMediaFile: Codable {
    var path: String
    var mimeType: String?
    var thumbnail: String? // video thumbnail
    var duration: Double? // video duration in milliseconds
    var message: String? // post message
    var type: SharedMediaType
    
    
    public init(
        path: String,
        mimeType: String? = nil,
        thumbnail: String? = nil,
        duration: Double? = nil,
        message: String?=nil,
        type: SharedMediaType) {
            self.path = path
            self.mimeType = mimeType
            self.thumbnail = thumbnail
            self.duration = duration
            self.message = message
            self.type = type
        }
}

public enum SharedMediaType: String, Codable, CaseIterable {
    case image
    case video
    case text
//     case audio
    case file
    case url

    public var toUTTypeIdentifier: String {
        if #available(iOS 14.0, *) {
            switch self {
            case .image:
                return UTType.image.identifier
            case .video:
                return UTType.movie.identifier
            case .text:
                return UTType.text.identifier
    //         case .audio:
    //             return UTType.audio.identifier
            case .file:
                return UTType.fileURL.identifier
            case .url:
                return UTType.url.identifier
            }
        }
        switch self {
        case .image:
            return "public.image"
        case .video:
            return "public.movie"
        case .text:
            return "public.text"
//         case .audio:
//             return "public.audio"
        case .file:
            return "public.file-url"
        case .url:
            return "public.url"
        }
    }
}
