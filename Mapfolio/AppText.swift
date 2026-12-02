import Foundation

enum AppText {
    static let libraryLabel = String(localized: "Map Collection")

    static let libraryHint = String(localized: "Manage historical map layers, visibility, and opacity")

    static let locateLabel = String(localized: "Current Location")

    static let locateHint = String(localized: "Show and center your current location on the map")

    static let searchLabel = String(localized: "Search Places")

    static let searchHint = String(localized: "Search for a city, street, or landmark on the map")

    static let closeSearchLabel = String(localized: "Close Search")

    static let searchPlaceholder = String(localized: "Search city, street, or landmark...")

    static let searchNoResults = String(localized: "No matching places found")

    static let firstLaunchPeekHint = String(localized: "Hold anywhere on the map to peek at modern streets")

    static let firstLaunchPeekHintDismissLabel = String(localized: "Dismiss peek hint")

    static let doneLabel = String(localized: "Done")

    static let locationAlertTitle = String(localized: "Location Access Needed")

    static let locationAlertOpenSettings = String(localized: "Open Settings")

    static let locationAlertOK = String(localized: "OK")

    static let locationAlertMessage = String(localized: "Allow Mapfolio to access your location while using the app in Settings so your current position can be shown on the historical and modern maps.")

    static func activeLayersCount(enabled: Int, total: Int) -> String {
        String(localized: "\(enabled) / \(total) Active")
    }

    static func overviewLayoutToggleLabel(layout: MapLibraryOverviewLayout) -> String {
        switch layout {
        case .grid: String(localized: "Switch to List View")
        case .list: String(localized: "Switch to Grid View")
        }
    }

    static let tiltStageHint = String(localized: "Drag to inspect in 3D")

    static let modernBasemapOnlyNotice = String(localized: "Showing modern basemap only")

    static let enableAllTitle = String(localized: "Enable All")

    static let enableAllAccessibilityLabel = String(localized: "Enable all available layers")

    static let emptyLibraryTitle = String(localized: "No Maps in Collection")

    static let emptyLibraryMessage = String(localized: "Your map collection is empty. Restore the built-in historical maps to overlay and compare historical streets against the modern basemap.")

    static let restoreBuiltInMapsTitle = String(localized: "Restore Built-in Maps")

    static func missingLocalArchiveWarning(yearLabel: String) -> String {
        String(localized: "Local map archive for \(yearLabel) not found")
    }

    static let archiveSourceTitle = String(localized: "Archive Source")

    static func archiveSourceAccessibilityLabel(displayTitle: String) -> String {
        String(localized: "View archive source for \(displayTitle)")
    }

    static let viewMapSheetTitle = String(localized: "View Map Sheet")

    static func viewMapSheetAccessibilityLabel(displayTitle: String) -> String {
        String(localized: "View \(displayTitle) map sheet")
    }

    static func viewMapSheetAccessibilityHint(regionLabel: String) -> String {
        String(localized: "Return to the map and move the camera to \(regionLabel)")
    }

    static func previewAccessibilityLabel(displayTitle: String, modeTitle: String) -> String {
        String(localized: "\(displayTitle) preview sheet, currently \(modeTitle)")
    }

    static func gridCardAccessibilityLabel(displayTitle: String, modeTitle: String) -> String {
        String(localized: "\(displayTitle), \(modeTitle)")
    }

    static func triStateAccessibilityLabel(displayTitle: String, modeTitle: String) -> String {
        String(localized: "\(displayTitle), \(modeTitle)")
    }

    static let importMapLabel = String(localized: "Import Map from Photos")

    static let importFromPhotosTitle = String(localized: "Import from Photos")

    static let importFromFilesTitle = String(localized: "Import from Files or PDF")

    static let importFileFailedTitle = String(localized: "Could Not Open File")

    static let importFileFailedMessage = String(localized: "Please choose a valid image or PDF document.")

    static let userMapDefaultTag = String(localized: "CUSTOM")

    static let userMapDefaultTitle = String(localized: "Imported Map")

    static let userMapDefaultRegion = String(localized: "Photos")

    static func userMapAttribution(pinCount: Int) -> String {
        if pinCount == 0 {
            return String(localized: "Imported from Photos · Rough alignment")
        } else if pinCount == 1 {
            return String(localized: "Imported from Photos · 1 alignment pin")
        } else {
            return String(localized: "Imported from Photos · \(pinCount) alignment pins")
        }
    }

    static let editInfoTitle = String(localized: "Edit Info")

    static let editInfoSheetTitle = String(localized: "Edit Map Details")

    static let editInfoSaveFailedTitle = String(localized: "Could Not Update Map")

    static let layerOrderLabel = String(localized: "Layer Order")

    static let layerOrderMoveUpLabel = String(localized: "Move Layer Up")

    static let layerOrderMoveDownLabel = String(localized: "Move Layer Down")

    static let layerOrderBringToFrontLabel = String(localized: "Bring Layer to Front")

    static let layerOrderMoveUpHint = String(localized: "Draws this map above the next layer")

    static let layerOrderMoveDownHint = String(localized: "Draws this map below the previous layer")

    static func layerOrderRank(fromTop: Int, total: Int) -> String {
        String(localized: "#\(fromTop) of \(total)")
    }

    static let recalibrateTitle = String(localized: "Recalibrate")

    static let deleteMapTitle = String(localized: "Delete")

    static let deleteMapAlertTitle = String(localized: "Delete Imported Map?")

    static func deleteMapAlertMessage(title: String) -> String {
        String(localized: "“\(title)” and its local tiles will be permanently removed.")
    }

    static let cancelLabel = String(localized: "Cancel")

    static let saveLabel = String(localized: "Save")

    static let backLabel = String(localized: "Back")

    static let calibrationStagePlaceTitle = String(localized: "1. Place")

    static func calibrationStagePinsTitle(count: Int) -> String {
        count > 0 ? String(localized: "2. Pins (\(count))") : String(localized: "2. Pins")
    }

    static let calibrationSearchPlaceholder = String(localized: "Search city or landmark...")

    static let calibrationAdjustSheetMode = String(localized: "Adjust Map")

    static let calibrationMoveBasemapMode = String(localized: "Move Basemap")

    static let calibrationCenterSheetHere = String(localized: "Bring Map Here")

    static let calibrationRotate90Label = String(localized: "Rotate 90°")

    static let calibrationPeekHoldLabel = String(localized: "Hold to peek modern map")

    static let calibrationPinsLockNotice = String(localized: "Controlled by pins · Clear pins to drag freely")

    static let calibrationResetPinsTitle = String(localized: "Clear Pins")

    static let calibrationAddPinTitle = String(localized: "Add Alignment Pin")

    static let calibrationAddAnotherPinTitle = String(localized: "Add Pin")

    static let calibrationNextPinsTitle = String(localized: "Next: Add Pins")

    static func calibrationContinueToPinsTitle(count: Int) -> String {
        String(localized: "Continue to Pins (\(count))")
    }

    static let calibrationFinishAndSaveTitle = String(localized: "Done & Save")

    static let calibrationStage1Hint = String(localized: "Drag, pinch & twist on the map to adjust it, or outside to move the basemap.")

    static func calibrationRecommendedPinsHint(currentCount: Int, minimumRecommended: Int) -> String {
        switch currentCount {
        case 0:
            return String(localized: "0/\(minimumRecommended) pins · Add at least \(minimumRecommended) pins for accurate alignment")
        case 1:
            return String(localized: "1/\(minimumRecommended) pins · Add 2 more to lock scale & rotation")
        case 2:
            return String(localized: "2/\(minimumRecommended) pins · Add 1 more for full alignment")
        default:
            return String(localized: "\(currentCount) pins · Ready to save, or add more to refine")
        }
    }

    static let calibrationFewPinsAlertTitle = String(localized: "At Least 3 Pins Recommended")

    static func calibrationFewPinsAlertMessage(pinCount: Int, minimumRecommended: Int) -> String {
        switch pinCount {
        case 0:
            return String(localized: "For accurate map alignment, add at least \(minimumRecommended) landmark pins first. Saving now will only keep your rough placement.")
        case 1:
            return String(localized: "You currently have 1 pin. At least \(minimumRecommended) pins are recommended so Mapfolio can align scale, rotation, and stretch accurately.")
        default:
            return String(localized: "You currently have \(pinCount) pins. Adding at least \(minimumRecommended) pins is recommended for full alignment accuracy.")
        }
    }

    static func calibrationFewPinsContinueTitle(pinCount: Int) -> String {
        pinCount == 0 ? String(localized: "Add Pins") : String(localized: "Add More Pins")
    }

    static let calibrationFewPinsSaveAnywayTitle = String(localized: "Save Anyway")

    static let calibrationPickSourceBanner = String(localized: "Step 1/2 · Aim crosshair at a landmark on your map")

    static let calibrationPickSourceOutsideHint = String(localized: "Move the crosshair onto your uploaded map")

    static let calibrationLockMapPointTitle = String(localized: "Lock Map Point")

    static let calibrationPickTargetBanner = String(localized: "Step 2/2 · Aim at the same spot on the modern map")

    static let calibrationMatchHereTitle = String(localized: "Match Here")

    static func calibrationFitSummary(mode: CalibrationFitMode, pinCount: Int, meanErrorMeters: Double) -> String {
        switch mode {
        case .rough:
            return String(localized: "Rough alignment · Add pins for higher accuracy")
        case .translation:
            return String(localized: "1 pin · Position locked")
        case .similarity:
            return String(localized: "\(pinCount) pins · Scale & rotation locked")
        case .affine:
            if pinCount >= 4 && meanErrorMeters >= 1 {
                return String(localized: "\(pinCount) pins · Affine fit (±\(Int(meanErrorMeters.rounded())) m avg)")
            }
            return String(localized: "\(pinCount) pins · Affine fit")
        }
    }

    static let calibrationSaveSheetTitle = String(localized: "Save to Collection")

    static let calibrationTitleFieldLabel = String(localized: "Map Title")

    static let calibrationYearFieldLabel = String(localized: "Year (Optional)")

    static let calibrationRegionFieldLabel = String(localized: "Place / Area (Optional)")

    static let calibrationBakingProgressLabel = String(localized: "Generating local map tiles...")

    static let calibrationImportFailedTitle = String(localized: "Could Not Open Photo")

    static let calibrationImportFailedMessage = String(localized: "Please choose a standard image from your Photos library.")

    static let calibrationSaveFailedTitle = String(localized: "Could Not Save Map")

    static let calibrationGhostToggleLabel = String(localized: "Toggle overlay ghost")

    static let calibrationCropLabel = String(localized: "Crop")

    static let calibrationCropTitle = String(localized: "Crop Map Sheet")

    static let calibrationCropHint = String(localized: "Drag the edges or corners to trim borders and legends.")

    static let calibrationCropResetLabel = String(localized: "Reset")

    static let calibrationCropApplyLabel = String(localized: "Apply Crop")

    static let calibrationUndoPinLabel = String(localized: "Undo Pin")

    static func calibrationRepickTargetBanner(index: Int) -> String {
        String(localized: "Reposition Pin #\(index) · Aim at the matching spot on the modern map")
    }

    static func calibrationRetargetPinAccessibilityLabel(index: Int) -> String {
        String(localized: "Reposition alignment pin \(index)")
    }

    static let calibrationDiscardAlertTitle = String(localized: "Discard Alignment Changes?")

    static let calibrationDiscardAlertMessage = String(localized: "Your current placement and alignment pins have not been saved.")

    static let calibrationDiscardKeepEditingTitle = String(localized: "Keep Editing")

    static let calibrationDiscardConfirmTitle = String(localized: "Discard")

    // MARK: - About Sheet

    static let aboutLabel = String(localized: "About Mapfolio")

    static let aboutAppTitle = String(localized: "Mapfolio")

    static let aboutSubtitle = String(localized: "Historical Map Overlays & Archival Georeferencing")

    static let aboutTipsSectionTitle = String(localized: "GESTURES & WORKFLOW")

    static let aboutTipPeekTitle = String(localized: "Hold to Peek")

    static let aboutTipPeekDetail = String(localized: "Press and hold anywhere on the main map to temporarily reveal the modern basemap underneath.")

    static let aboutTipSearchTitle = String(localized: "Search Landmarks")

    static let aboutTipSearchDetail = String(localized: "Tap the search button on the map to jump directly to modern streets, districts, and landmarks.")

    static let aboutTipImportTitle = String(localized: "Import Photos & PDFs")

    static let aboutTipImportDetail = String(localized: "Use the + button in Map Collection to import historical scans from your Photos library or Files and PDF documents.")

    static let aboutTipAlignTitle = String(localized: "2-Stage Alignment")

    static let aboutTipAlignDetail = String(localized: "Roughly position and twist your map first, then place 3 or more landmark pins for an accurate affine fit.")

    static let aboutDisclaimerSectionTitle = String(localized: "HISTORICAL ACCURACY")

    static let aboutDisclaimerBody = String(localized: "Historical maps are digitized archival prints whose projections, coastlines, and surveys naturally differ from modern cartography. Mapfolio is designed for historical exploration and study, not for navigation or safety-critical positioning.")

    static let aboutCreditsSectionTitle = String(localized: "BUILT-IN ARCHIVE SOURCES")

    static let aboutCreditStanfordTitle = String(localized: "Stanford University Libraries")

    static let aboutCreditStanfordDetail = String(localized: "Virtual Shanghai · 1946 Detailed Street Map of Shanghai")

    static let aboutCreditLOCTitle = String(localized: "Library of Congress")

    static let aboutCreditLOCDetail = String(localized: "1930 Complete Detailed Map of Beiping")

    static let aboutCreditBPLTitle = String(localized: "Leventhal Map & Education Center, BPL")

    static let aboutCreditBPLDetail = String(localized: "1811 Paris & c. 1765 London Historical Plans")

    static let aboutCreditAllmapsTitle = String(localized: "Allmaps")

    static let aboutCreditAllmapsDetail = String(localized: "Open IIIF georeferencing specifications & tooling")

    static let aboutFeedbackSectionTitle = String(localized: "FEEDBACK")

    static let aboutSendFeedbackTitle = String(localized: "Send Feedback")

    static let aboutFeedbackDetail = String(localized: "Share bug reports, map requests, or alignment notes.")

    static func aboutVersionLabel(version: String) -> String {
        String(localized: "Version \(version)")
    }
}
