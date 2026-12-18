import Foundation

enum ImageZoomAction: Equatable {
    case fit
    case actualSize
}

enum ImagePreviewAction: Equatable {
    case save
}

enum TextPreviewAction: Equatable {
    case copyAll
    case scrollTop
    case scrollBottom
    case beginEdit
    case endEdit
    case save
    case revert
}

enum PreviewTextDisplayMode: Equatable {
    case viewing
    case editing
}

enum MediaControlAction: Equatable {
    case togglePlayPause
    case toggleMute
}

enum ArchivePreviewAction: Equatable {
    case copyList
    case extractHere
    case extractTo
    case extractSelectedHere
    case extractSelectedTo
}

enum PDFNavigationAction: Equatable {
    case previous
    case next
    case zoomIn
    case zoomOut
    case fitWidth
    case fitPage
    case goToPage(Int)
}

enum MarkdownDisplayMode: Equatable {
    case preview
    case source
}

enum HtmlDisplayMode: Equatable {
    case preview
    case source
}

enum SpreadsheetDisplayMode: Equatable {
    case text
    case quickLook
}

enum WordDocumentDisplayMode: Equatable {
    case text
    case formatted
}
