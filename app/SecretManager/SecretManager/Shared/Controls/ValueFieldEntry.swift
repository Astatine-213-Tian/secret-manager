/// How the readable value field takes the keyboard as it appears.
enum ValueFieldEntry {
    /// With the whole value selected, for a paste to replace.
    case selectingAll
    /// With the caret after the value, to go on typing.
    case atEnd
}
