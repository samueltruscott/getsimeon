//! The Desk's files, kept in the plan's own folder too (Desk.swift), so a browser that loses its IndexedDB doesn't
//! lose them. Each file is kept twice: the PDF the Desk shows (`<file>.pdf`, the page's own id) and the file as it was
//! added, under its own name, in `originals/`; `desk.json` says which is which. Documents are made PDFs here first, by
//! Simeon's Python (local/course_context/deskpdf.py): no Office needed. Only the student's own page reaches any of it.

use crate::lang::tr;
use crate::{engine, plans, store};
use base64::Engine as _;
use serde_json::{json, Map, Value};
use std::path::{Path, PathBuf};
use std::time::Duration;

/// What deskpdf.py reads. An old binary .doc needs Word itself, so it isn't one: the page is told to save it as .docx.
pub const DOCUMENTS: [&str; 5] = ["docx", "md", "odt", "rtf", "txt"];

fn unreadable() -> String {
    tr(
        "That document couldn't be read. Save it again as .docx, or as a PDF, and add that.",
        "Dokumentet kunde inte läsas. Spara det igen som .docx, eller som PDF, och lägg till det.",
        "Dat document kon niet worden gelezen. Sla het opnieuw op als .docx, of als pdf, en voeg dat toe.",
    )
}

/// What a Desk file may be called on disk: the page's ids are short and plain.
pub fn valid_file(id: &str) -> bool {
    (1..=40).contains(&id.len()) && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

fn valid_plan(id: &str) -> bool {
    (1..=60).contains(&id.len()) && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

fn folder(root: &Path, plan: &str) -> Option<PathBuf> {
    if !valid_plan(plan) {
        return None;
    }
    plans::folder(root, plan).map(|d| d.join("desk"))
}

/// A name that is safe as a file's, on Windows too: no folders, nothing hidden, none of the names Windows keeps.
pub fn safe_name(name: &str) -> String {
    let mut s: String = name.chars().map(|c| if "/\\:*?\"<>|".contains(c) || c.is_control() { '-' } else { c }).collect();
    s = s.trim().trim_start_matches('.').trim_end_matches(['.', ' ']).to_string();
    let stem = s.split('.').next().unwrap_or("").to_uppercase();
    let kept = ["CON", "PRN", "AUX", "NUL"].contains(&stem.as_str()) || ((stem.starts_with("COM") || stem.starts_with("LPT")) && stem.len() == 4 && stem.ends_with(|c: char| c.is_ascii_digit()));
    if s.is_empty() {
        s = "file".into();
    } else if kept {
        s = format!("file-{s}");
    }
    s.chars().take(120).collect()
}

fn index(dir: &Path) -> Map<String, Value> {
    std::fs::read(dir.join("desk.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
}

/// Written whole or not at all, for this student alone.
fn write(data: &[u8], to: &Path) -> std::io::Result<()> {
    let tmp = to.with_extension(format!("tmp-{}", store::uid()));
    std::fs::write(&tmp, data)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o600))?;
    }
    std::fs::rename(&tmp, to).inspect_err(|_| drop(std::fs::remove_file(&tmp)))
}

fn private_dir(dir: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(dir)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

fn write_index(dir: &Path, all: &Map<String, Value>) -> std::io::Result<()> {
    write(&serde_json::to_vec_pretty(all).unwrap_or_default(), &dir.join("desk.json"))
}

/// Keeps a Desk file: its PDF, and the original when it was something else. Nothing another file uses is overwritten.
pub fn keep(root: &Path, plan: &str, file: &str, name: &str, pdf: &[u8], original: Option<(&[u8], &str)>) -> Result<(), String> {
    let dir = folder(root, plan).filter(|_| valid_file(file)).ok_or_else(|| tr("No such plan.", "Den planen finns inte.", "Dat plan bestaat niet."))?;
    let originals = dir.join("originals");
    let keep = || -> std::io::Result<()> {
        private_dir(&dir)?;
        private_dir(&originals)?;
        write(pdf, &dir.join(format!("{file}.pdf")))?;
        let at = chrono::Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
        let mut entry = json!({"name": name.chars().take(200).collect::<String>(), "at": at});
        if let Some((bytes, original_name)) = original {
            // under its own name: "Lecture 3.docx", or "Lecture 3 (2).docx" when that's taken
            let base = safe_name(original_name);
            let as_path = Path::new(&base);
            let stem = as_path.file_stem().map(|s| s.to_string_lossy().to_string()).unwrap_or_else(|| base.clone());
            let ext = as_path.extension().map(|e| e.to_string_lossy().to_string());
            let mut out = originals.join(&base);
            let mut n = 2;
            while out.exists() {
                out = originals.join(match &ext {
                    Some(e) => format!("{stem} ({n}).{e}"),
                    None => format!("{stem} ({n})"),
                });
                n += 1;
            }
            write(bytes, &out)?;
            entry["original"] = json!(out.file_name().map(|f| f.to_string_lossy().to_string()));
        }
        let mut all = index(&dir);
        all.insert(file.to_string(), entry);
        write_index(&dir, &all)
    };
    keep().map_err(|e| tr(&format!("That file couldn't be kept ({e})."), &format!("Filen kunde inte sparas ({e})."), &format!("Dat bestand kon niet worden bewaard ({e}).")))
}

/// A kept Desk file's PDF, for a page that has lost its own copy.
pub fn file(root: &Path, plan: &str, file: &str) -> Option<Vec<u8>> {
    let dir = folder(root, plan).filter(|_| valid_file(file))?;
    std::fs::read(dir.join(format!("{file}.pdf"))).ok()
}

/// Off the board: its PDF goes, and its original with it.
pub fn drop_file(root: &Path, plan: &str, file: &str) {
    let Some(dir) = folder(root, plan).filter(|_| valid_file(file)) else { return };
    let _ = std::fs::remove_file(dir.join(format!("{file}.pdf")));
    let mut all = index(&dir);
    if let Some(o) = all.get(file).and_then(|e| e.get("original")).and_then(|o| o.as_str()) {
        if !o.contains(['/', '\\']) && o != ".." {
            let _ = std::fs::remove_file(dir.join("originals").join(o));
        }
    }
    if all.remove(file).is_some() {
        let _ = write_index(&dir, &all);
    }
}

/// A document as an A4 PDF.
pub fn convert(root: &Path, data: &[u8], ext: &str) -> Result<Vec<u8>, String> {
    let ext = ext.to_lowercase();
    if !DOCUMENTS.contains(&ext.as_str()) {
        return Err(if ext == "doc" {
            tr(
                "Simeon can't read the old .doc format here. Save it as .docx, or as a PDF, and add that.",
                "Simeon kan inte läsa det gamla .doc-formatet här. Spara det som .docx, eller som PDF, och lägg till det.",
                "Simeon kan het oude .doc-formaat hier niet lezen. Sla het op als .docx, of als pdf, en voeg dat toe.",
            )
        } else {
            tr(&format!("Simeon can't read .{ext} files."), &format!("Simeon kan inte läsa .{ext}-filer."), &format!("Simeon kan geen .{ext}-bestanden lezen."))
        });
    }
    let dir = std::env::temp_dir();
    let id = store::uid();
    let (source, out) = (dir.join(format!("simeon-desk-{id}.{ext}")), dir.join(format!("simeon-desk-{id}.pdf")));
    std::fs::write(&source, data).map_err(|_| unreadable())?;
    let ran = engine::run(root, "local/course_context/deskpdf.py", &[&source.to_string_lossy(), &out.to_string_lossy()], Duration::from_secs(120));
    let pdf = std::fs::read(&out).ok().filter(|p| ran.ok && !p.is_empty());
    let _ = std::fs::remove_file(&source);
    let _ = std::fs::remove_file(&out);
    pdf.ok_or_else(|| if ran.out.trim() == "empty" { tr("That document is empty.", "Dokumentet är tomt.", "Dat document is leeg.") } else { unreadable() })
}

/// One of the request's base64 fields.
pub fn bytes(body: &Value, key: &str) -> Option<Vec<u8>> {
    base64::engine::general_purpose::STANDARD.decode(body.get(key)?.as_str()?).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan() -> (PathBuf, PathBuf) {
        let root = std::env::temp_dir().join(format!("simeon-desk-test-{}", store::uid()));
        let dir = root.join("src").join("subjects").join("be601");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("subject.json"), "{}").unwrap();
        (root, dir)
    }

    #[test]
    fn only_plain_ids() {
        assert!(valid_file("canvas-r_12"));
        for bad in ["", "../x", "a/b", "a\\b", "a.pdf", &"x".repeat(41)] {
            assert!(!valid_file(bad), "{bad}");
        }
    }

    #[test]
    fn names_windows_will_take() {
        assert_eq!(safe_name("a/b\\c:d*e?.docx"), "a-b-c-d-e-.docx");
        assert_eq!(safe_name("..hidden.txt"), "hidden.txt");
        assert_eq!(safe_name("trailing. "), "trailing");
        assert_eq!(safe_name("   "), "file");
        assert_eq!(safe_name("CON.txt"), "file-CON.txt");
        assert_eq!(safe_name("com1"), "file-com1");
        assert_eq!(safe_name("Lecture CON 3.docx"), "Lecture CON 3.docx");
        assert_eq!(safe_name(&"y".repeat(300)).chars().count(), 120);
    }

    #[test]
    fn keeps_gives_back_and_drops() {
        let (root, dir) = plan();
        keep(&root, "be601", "one", "Lecture 3", b"%PDF-one", Some((b"word", "Lecture 3.docx"))).unwrap();
        keep(&root, "be601", "two", "Lecture 3 again", b"%PDF-two", Some((b"word2", "Lecture 3.docx"))).unwrap();
        assert_eq!(file(&root, "be601", "one").unwrap(), b"%PDF-one");
        let originals = dir.join("desk").join("originals");
        assert_eq!(std::fs::read(originals.join("Lecture 3.docx")).unwrap(), b"word");
        assert_eq!(std::fs::read(originals.join("Lecture 3 (2).docx")).unwrap(), b"word2", "never over another's");
        drop_file(&root, "be601", "one");
        assert!(file(&root, "be601", "one").is_none());
        assert!(!originals.join("Lecture 3.docx").exists());
        assert!(originals.join("Lecture 3 (2).docx").exists(), "the other stays");
        assert!(index(&dir.join("desk")).get("one").is_none());
        let _ = std::fs::remove_dir_all(root);
    }

    #[test]
    fn nothing_outside_the_plan() {
        let (root, _) = plan();
        assert!(keep(&root, "../..", "one", "x", b"p", None).is_err());
        assert!(keep(&root, "be601", "../one", "x", b"p", None).is_err());
        assert!(file(&root, "be601", "../../secret").is_none());
        assert!(keep(&root, "nosuchplan", "one", "x", b"p", None).is_err());
        let _ = std::fs::remove_dir_all(root);
    }

    #[test]
    fn an_old_doc_says_what_to_do() {
        let (root, _) = plan();
        assert!(convert(&root, b"x", "doc").unwrap_err().contains(".docx"));
        assert!(convert(&root, b"x", "exe").is_err());
        let _ = std::fs::remove_dir_all(root);
    }
}
