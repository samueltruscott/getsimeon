import Foundation

/// Names out, always (no setting since November 2026): the Canvas export writes replies as "The lecturer" and
/// "Student A…", and the engine replaces the names it knows, emails and "Dr X" before any AI reads the course
/// (course_context/names.py). Every job is told to name no one (`line`). The engine's --keep-names is a developer's
/// escape hatch only; an older copy's `keepNames` default is no longer read.
enum Names {
    static let outLine = "Name no one: in everything you write, a member of staff is \"the lecturer\" and anyone else \"a student\". The course's text has had the names it could find taken out; keep it that way."
    static var line: String { outLine }
}
