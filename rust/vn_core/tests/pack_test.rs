use std::fs;
use std::io::{Cursor, Read};
use std::path::Path;

use vn_core::shell::{unwrap_payload, SHELL_ENTRY, SHELL_PASSWORD};
use vn_core::{extract_package, inspect_package, pack_dir, CoreError};

const PASSWORD: &str = "pack-test-password";

fn make_content(dir: &Path) -> Vec<(&'static str, Vec<u8>)> {
    let files: Vec<(&'static str, Vec<u8>)> = vec![
        ("game.txt", b"title=demo\n".to_vec()),
        ("scn/chunk001.txt", b"hello scenario".to_vec()),
        ("bg/school.img", vec![7u8; 4096]),
    ];
    for (rel, data) in &files {
        let p = dir.join(rel);
        fs::create_dir_all(p.parent().unwrap()).unwrap();
        fs::write(&p, data).unwrap();
    }
    files
}

#[test]
fn pack_then_inspect_and_extract_roundtrip() {
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("content");
    let files = make_content(&src);
    let pkg = tmp.path().join("demo.vpkg");

    let report = pack_dir(&src, "demo-game", "示例", 3, "k01", PASSWORD, &pkg).unwrap();
    assert_eq!(report.game_id, "demo-game");
    assert_eq!(report.schema, 2);
    assert_eq!(report.file_count, 3);
    assert!(report.size > 0);
    assert_eq!(report.blake3.len(), 64);
    let total: u64 = files.iter().map(|(_, d)| d.len() as u64).sum();
    assert_eq!(report.total_size, total);

    let info = inspect_package(pkg.to_str().unwrap()).unwrap();
    assert_eq!(info.manifest.schema, 2);
    assert_eq!(info.manifest.title, "示例");
    assert_eq!(info.manifest.version_code, 3);
    assert_eq!(info.entry_count, 3);
    assert_eq!(info.manifest.file_list.len(), 3);
    // 清单按路径排序
    let paths: Vec<&str> = info
        .manifest
        .file_list
        .iter()
        .map(|e| e.path.as_str())
        .collect();
    assert_eq!(paths, vec!["bg/school.img", "game.txt", "scn/chunk001.txt"]);

    let out = tmp.path().join("out");
    let extracted = extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), PASSWORD, false)
        .unwrap();
    assert_eq!(extracted.files_written, 3);
    assert_eq!(extracted.files_skipped, 0);
    for (rel, data) in &files {
        assert_eq!(&fs::read(out.join(rel)).unwrap(), data, "文件内容不一致: {rel}");
    }
}

#[test]
fn outer_shell_hides_manifest_and_inner_body_is_encrypted() {
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("content");
    make_content(&src);
    let pkg = tmp.path().join("demo.zip");
    pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &pkg).unwrap();

    let file = fs::File::open(&pkg).unwrap();
    let mut outer = zip::ZipArchive::new(file).unwrap();
    assert_eq!(outer.len(), 1, "外层只允许一个条目");
    {
        let e = outer.by_index_raw(0).unwrap();
        assert_eq!(e.name().unwrap(), SHELL_ENTRY);
        assert!(e.encrypted(), "外层壳条目必须加密");
    }
    assert!(outer.by_name("manifest.json").is_err(), "外层不得暴露清单");
    let mut payload = Vec::new();
    outer
        .by_index_decrypt(0, SHELL_PASSWORD.as_bytes())
        .unwrap()
        .read_to_end(&mut payload)
        .unwrap();
    let inner = unwrap_payload(&payload).unwrap();
    let mut zip = zip::ZipArchive::new(Cursor::new(inner)).unwrap();
    assert!(!zip.by_name("manifest.json").unwrap().encrypted());
    assert!(!zip.by_name("manifest.json.b3").unwrap().encrypted());
    assert!(zip.by_index_raw(2).unwrap().encrypted());
}

#[test]
fn random_padding_changes_package_size() {
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("content");
    make_content(&src);
    let a = tmp.path().join("a.zip");
    let b = tmp.path().join("b.zip");
    let ra = pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &a).unwrap();
    let rb = pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &b).unwrap();
    assert_ne!(ra.size, rb.size, "随机填充应打散包体积指纹");
    assert!(ra.size.abs_diff(rb.size) > 1024, "体积差应显著");
}

#[test]
fn wrong_password_fails_extract() {
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("content");
    make_content(&src);
    let pkg = tmp.path().join("demo.vpkg");
    pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &pkg).unwrap();

    let out = tmp.path().join("out");
    let err = extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), "wrong", false);
    assert!(err.is_err(), "错口令必须失败");
}

#[test]
fn empty_or_missing_source_is_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    let empty = tmp.path().join("empty");
    fs::create_dir_all(&empty).unwrap();
    let pkg = tmp.path().join("x.vpkg");

    let err = pack_dir(&empty, "demo", "t", 1, "k01", PASSWORD, &pkg).unwrap_err();
    assert!(matches!(err, CoreError::InvalidManifest(_)));

    let missing = tmp.path().join("nope");
    assert!(pack_dir(&missing, "demo", "t", 1, "k01", PASSWORD, &pkg).is_err());
    assert!(!pkg.exists(), "失败时不应留下包文件");
}

#[test]
fn manifest_is_deterministic_but_package_blake3_differs() {
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("content");
    make_content(&src);
    let a = tmp.path().join("a.vpkg");
    let b = tmp.path().join("b.vpkg");
    let ra = pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &a).unwrap();
    let rb = pack_dir(&src, "demo-game", "示例", 1, "k01", PASSWORD, &b).unwrap();

    let ia = inspect_package(a.to_str().unwrap()).unwrap();
    let ib = inspect_package(b.to_str().unwrap()).unwrap();
    assert_eq!(ia.manifest_blake3, ib.manifest_blake3, "同内容清单应完全一致");
    // AES 随机 salt → 两次打包字节不同（预期行为，发布按包 blake3 登记）
    assert_ne!(ra.blake3, rb.blake3);
}
