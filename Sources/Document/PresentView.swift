import Foundation

/// How you, your guest and the monitor share the video while you present. Each is one of the layouts there already are.
package enum PresentView: String, CaseIterable, Identifiable {
    /// The faces in circles over the monitor.
    case over
    /// The monitor big, the faces in a column beside it.
    case beside
    /// The faces in a row above the monitor.
    case above
    /// Only the people.
    case people
    /// Only the monitor.
    case screen
    package var id: String { rawValue }
    /// `guest`: somebody is there with you.
    package func label(guest: Bool) -> String {
        switch self {
        case .over: guest ? "Faces Over the Screen" : "Face Over the Screen"
        case .beside: guest ? "Faces Beside the Screen" : "Face Beside the Screen"
        case .above: guest ? "Faces Above the Screen" : "Face Above the Screen"
        case .people: guest ? "Just Us" : "Just Me"
        case .screen: "Only the Screen"
        }
    }
    package var icon: String {
        switch self {
        case .over: "rectangle.inset.bottomright.filled"
        case .beside: "rectangle.righthalf.inset.filled"
        case .above: "rectangle.tophalf.inset.filled"
        case .people: "person.2.fill"
        case .screen: "display"
        }
    }
}
